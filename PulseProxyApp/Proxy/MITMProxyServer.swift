import Foundation
import Network
import Security

/// Thread-safe retainer ensuring active proxy handlers & transaction bridges stay alive
/// until their connections complete or fail (preventing premature ARC deallocation).
private final class ActiveObjectRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var objects: [ObjectIdentifier: AnyObject] = [:]

    func retain(_ object: AnyObject) {
        lock.lock()
        objects[ObjectIdentifier(object)] = object
        lock.unlock()
    }

    func release(_ object: AnyObject) {
        lock.lock()
        objects.removeValue(forKey: ObjectIdentifier(object))
        lock.unlock()
    }

    func releaseAll() {
        lock.lock()
        objects.removeAll()
        lock.unlock()
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return objects.count
    }

    func countByType() -> [String: Int] {
        lock.lock()
        defer { lock.unlock() }
        var out: [String: Int] = [:]
        for obj in objects.values { out[String(describing: type(of: obj)), default: 0] += 1 }
        return out
    }
}

/// Local HTTP/HTTPS MITM proxy server built purely on Apple's `Network.framework`.
///
/// Architecture:
/// - Plain HTTP requests are parsed, rewritten to origin-form, forwarded upstream, and recorded.
/// - HTTPS `CONNECT` tunnels check `ProxySettings.shouldBypassMITM(host:)`:
///   - If bypassed: raw TCP tunnel (`CONNECT` metadata recorded).
///   - If MITM enabled: spawns an ephemeral loopback TLS `NWListener` configured with a dynamically
///     signed `SecIdentity` for `host` (ALPN `http/1.1`), pipes client TLS bytes into it, and parses
///     decrypted HTTP/1.1 requests & responses bidirectionally with upstream TLS.
final class MITMProxyServer: @unchecked Sendable {
    private let preferredPort: UInt16
    let recorder: FlowRecorder
    private let listenerQueue = DispatchQueue(label: "cn.nicemoe.hound.proxy.listener")
    private let registry = ActiveObjectRegistry()
    private var listener: NWListener?

    init(preferredPort: UInt16 = AppConfig.proxyPort, recorder: FlowRecorder) {
        self.preferredPort = preferredPort
        self.recorder = recorder
    }

    private enum BindMode {
        case loopbackPreferred(UInt16)
        case loopbackEphemeral
        case anyEphemeral
    }

    /// Starts the local proxy listener and invokes `completion` once `NWListener` reaches `.ready`.
    /// Handles `.waiting` (e.g. `EADDRINUSE` on 9090), `.failed`, and a hard 2.5s timeout so
    /// `start()` is mathematically guaranteed to never hang.
    func start(completion: @escaping (Result<UInt16, Error>) -> Void) {
        startListening(mode: .loopbackPreferred(preferredPort), completion: completion)
    }

    private func startListening(
        mode: BindMode,
        completion: @escaping (Result<UInt16, Error>) -> Void
    ) {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true

        let newListener: NWListener
        do {
            switch mode {
            case .loopbackPreferred(let portNum):
                let nwPort = NWEndpoint.Port(rawValue: portNum) ?? .any
                params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)
                newListener = try NWListener(using: params)
            case .loopbackEphemeral:
                params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
                newListener = try NWListener(using: params)
            case .anyEphemeral:
                newListener = try NWListener(using: params, on: .any)
            }
        } catch {
            retryNextMode(after: mode, error: error, completion: completion)
            return
        }

        var settled = false
        let settle: (Result<UInt16, Error>) -> Void = { result in
            guard !settled else { return }
            settled = true
            completion(result)
        }

        newListener.newConnectionHandler = { [weak self] connection in
            self?.handleClientConnection(connection)
        }
        newListener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                let bound = newListener.port?.rawValue ?? self.preferredPort
                self.recorder.setProxyListening(true, port: bound)
                settle(.success(bound))
            case .waiting(let err):
                // On iOS, EADDRINUSE enters `.waiting` rather than `.failed`!
                // Immediately cancel and try the next fallback mode instead of hanging.
                if !settled {
                    settled = true
                    newListener.cancel()
                    self.retryNextMode(after: mode, error: err, completion: completion)
                } else {
                    self.recorder.setProxyListening(false, error: "代理等待中: \(err.localizedDescription)")
                }
            case .failed(let err):
                newListener.cancel()
                if !settled {
                    settled = true
                    self.retryNextMode(after: mode, error: err, completion: completion)
                } else {
                    self.recorder.setProxyListening(false, error: "代理监听失败: \(err.localizedDescription)")
                }
            case .cancelled:
                if settled {
                    self.recorder.setProxyListening(false)
                }
            default:
                break
            }
        }

        self.listener = newListener
        newListener.start(queue: listenerQueue)

        // Hard 2.5s watchdog timeout so start() can never hang indefinitely
        listenerQueue.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, !settled else { return }
            settled = true
            newListener.cancel()
            let timeoutErr = NSError(
                domain: "MITMProxyServer",
                code: -2,
                userInfo: [NSLocalizedDescriptionKey: "本地代理监听启动超时"]
            )
            self.retryNextMode(after: mode, error: timeoutErr, completion: completion)
        }
    }

    private func retryNextMode(
        after mode: BindMode,
        error: Error,
        completion: @escaping (Result<UInt16, Error>) -> Void
    ) {
        switch mode {
        case .loopbackPreferred:
            startListening(mode: .loopbackEphemeral, completion: completion)
        case .loopbackEphemeral:
            startListening(mode: .anyEphemeral, completion: completion)
        case .anyEphemeral:
            recorder.setProxyListening(false, error: "代理启动失败: \(error.localizedDescription)")
            completion(.failure(error))
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        recorder.setProxyListening(false)
        registry.releaseAll()
    }

    /// Debug/CI: live handler/bridge objects and open TCP pipes.
    var debugLiveObjects: String {
        "registry=\(registry.countByType()) pipes=\(TCPPipe.liveCount)"
    }

    private func handleClientConnection(_ client: NWConnection) {
        // Dedicated serial queue per connection eliminates all data races between client & upstream callbacks
        let connQueue = DispatchQueue(label: "cn.nicemoe.hound.proxy.conn")
        let handler = ProxyConnectionHandler(
            client: client,
            recorder: recorder,
            queue: connQueue,
            registry: registry
        )
        registry.retain(handler)
        handler.start()
    }
}

// MARK: - Direct (proxy-bypassing) outbound parameters

/// CRITICAL: the proxy runs inside the main app, which is itself subject to the system HTTP/HTTPS
/// proxy (127.0.0.1:<port>) installed by the PacketTunnel. Network.framework honors system proxies
/// by default, so without `preferNoProxies` every upstream connection the proxy makes would be
/// routed straight back into the proxy itself -> infinite loop -> timeouts / no network.
enum DirectParams {
    static func tcp() -> NWParameters {
        let p = NWParameters.tcp
        p.preferNoProxies = true
        return p
    }

    static func tls(_ tls: NWProtocolTLS.Options) -> NWParameters {
        let p = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        p.preferNoProxies = true
        return p
    }
}

// MARK: - Per-Connection Handler

private final class ProxyConnectionHandler: @unchecked Sendable {
    private let client: NWConnection
    private let recorder: FlowRecorder
    private let queue: DispatchQueue
    private let registry: ActiveObjectRegistry
    private var initialBuffer = Data()
    private var finished = false
    /// Per-CONNECT TLS terminator. Held here (not captured by its own handlers) so that
    /// cancelling it actually releases its sockets — a self-retaining NWListener leaked 2 fds per request.
    private var tlsListener: NWListener?

    private func stopTLSListener() {
        guard let l = tlsListener else { return }
        tlsListener = nil
        l.newConnectionHandler = nil
        l.stateUpdateHandler = nil
        l.cancel()
    }

    init(client: NWConnection, recorder: FlowRecorder, queue: DispatchQueue, registry: ActiveObjectRegistry) {
        self.client = client
        self.recorder = recorder
        self.queue = queue
        self.registry = registry
    }

    func start() {
        client.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.readInitialRequestHead()
            case .failed, .cancelled:
                self.finish(cancelClient: true)
            default:
                break
            }
        }
        client.start(queue: queue)
    }

    private func finish(cancelClient: Bool) {
        guard !finished else { return }
        finished = true
        stopTLSListener()
        if cancelClient {
            client.cancel()
        }
        registry.release(self)
    }

    private func readInitialRequestHead() {
        guard !finished else { return }
        client.receive(minimumIncompleteLength: 1, maximumLength: 32_768) { [weak self] data, _, isComplete, error in
            guard let self, !self.finished else { return }
            if let data, !data.isEmpty {
                self.initialBuffer.append(data)
                if let reqHead = HTTPParser.parseRequestHead(from: self.initialBuffer) {
                    if reqHead.target.hasPrefix("/__pulse__/") {
                        self.handleInternalControlRequest(head: reqHead)
                    } else if reqHead.method == "CONNECT" {
                        self.recorder.incrementAcceptedConnections()
                        self.handleConnect(reqHead)
                    } else {
                        self.recorder.incrementAcceptedConnections()
                        self.handlePlainHTTP(firstHead: reqHead, initialBuffer: self.initialBuffer)
                    }
                    return
                }
                if self.initialBuffer.count > 65_536 {
                    self.finish(cancelClient: true)
                    return
                }
            }
            if isComplete || error != nil {
                self.finish(cancelClient: true)
                return
            }
            self.readInitialRequestHead()
        }
    }

    // MARK: - Internal Local Control Endpoint (Main App <-> Extension Sync over 127.0.0.1)

    private func handleInternalControlRequest(head: HTTPRequestHead) {
        if head.target.hasPrefix("/__pulse__/sync") {
            var sinceSeq: Int64 = 0
            if let comps = URLComponents(string: "http://127.0.0.1\(head.target)"),
               let val = comps.queryItems?.first(where: { $0.name == "since" })?.value,
               let parsed = Int64(val) {
                sinceSeq = parsed
            }
            let syncPayload = recorder.buildSyncResponse(sinceSeq: sinceSeq)
            let body = (try? JSONEncoder().encode(syncPayload)) ?? Data("{}".utf8)
            sendJSONResponse(status: "200 OK", body: body)
            return
        }

        if head.target.hasPrefix("/__pulse__/settings") && head.method == "POST" {
            let expectedLength = head.contentLength ?? 0
            let bodyStart = head.headerEndIndex
            let currentBody = initialBuffer.count > bodyStart
                ? initialBuffer.subdata(in: bodyStart..<initialBuffer.count)
                : Data()
            readControlBody(expected: expectedLength, collected: currentBody) { [weak self] data in
                guard let self else { return }
                if let decoded = try? JSONDecoder().decode(ProxySettings.self, from: data) {
                    self.recorder.updateSettings(decoded)
                }
                self.sendJSONResponse(status: "200 OK", body: Data("{\"ok\":true}".utf8))
            }
            return
        }

        sendJSONResponse(status: "404 Not Found", body: Data("{\"error\":\"not_found\"}".utf8))
    }

    private func readControlBody(expected: Int, collected: Data, completion: @escaping (Data) -> Void) {
        if collected.count >= expected || expected <= 0 {
            completion(collected.prefix(max(0, expected)))
            return
        }
        client.receive(minimumIncompleteLength: 1, maximumLength: min(32_768, expected - collected.count)) { [weak self] data, _, isComplete, error in
            guard let self, !self.finished else { return }
            var next = collected
            if let data, !data.isEmpty { next.append(data) }
            if next.count >= expected || isComplete || error != nil {
                completion(next)
                return
            }
            self.readControlBody(expected: expected, collected: next, completion: completion)
        }
    }

    private func sendJSONResponse(status: String, body: Data) {
        let header = [
            "HTTP/1.1 \(status)",
            "Content-Type: application/json",
            "Content-Length: \(body.count)",
            "Connection: close",
            "",
            ""
        ].joined(separator: "\r\n")
        var payload = Data(header.utf8)
        payload.append(body)
        client.send(content: payload, completion: .contentProcessed { [weak self] _ in
            self?.finish(cancelClient: true)
        })
    }

    // MARK: - Plain HTTP Proxy

    private func handlePlainHTTP(firstHead: HTTPRequestHead, initialBuffer: Data) {
        let targetInfo = resolvePlainHTTPTarget(head: firstHead)
        guard let host = targetInfo.host, !host.isEmpty else {
            sendErrorResponse(status: "400 Bad Request", on: client)
            return
        }

        let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: targetInfo.port)) ?? .http
        let upstream = NWConnection(
            host: NWEndpoint.Host(host),
            port: nwPort,
            using: DirectParams.tcp()
        )

        let bridge = HTTPTransactionBridge(
            client: client,
            upstream: upstream,
            host: host,
            port: targetInfo.port,
            scheme: "http",
            isHTTPS: false,
            isDecrypted: false,
            recorder: recorder,
            queue: queue,
            registry: registry,
            initialClientData: initialBuffer
        )
        registry.retain(bridge)
        bridge.start()
        // Ownership of `client` has been handed over to `bridge`
        finish(cancelClient: false)
    }

    private func resolvePlainHTTPTarget(head: HTTPRequestHead) -> (host: String?, port: Int) {
        if head.target.lowercased().hasPrefix("http://"), let url = URL(string: head.target) {
            return (url.host, url.port ?? 80)
        }
        if let hostHeader = head.headerValue(for: "host") {
            let parsed = HTTPParser.parseAuthority(hostHeader, defaultPort: 80)
            return (parsed.host, parsed.port)
        }
        return (nil, 80)
    }

    // MARK: - HTTPS CONNECT (MITM or Passthrough Tunnel)

    private func handleConnect(_ head: HTTPRequestHead) {
        let (host, port) = HTTPParser.parseAuthority(head.target, defaultPort: 443)
        let settings = recorder.activeSettings()

        if settings.shouldBypassMITM(host: host) || recorder.isAutoBypassed(host: host) {
            startPassthroughTunnel(host: host, port: port, reason: nil)
            return
        }

        // Only attempt MITM if the local Root CA is trusted or user explicitly enabled HTTPS decryption
        do {
            let identity = try CertificateAuthority.shared.identity(forHost: host)
            startMITMTunnel(host: host, port: port, identity: identity, settings: settings)
        } catch {
            startPassthroughTunnel(host: host, port: port, reason: "证书签发失败，已降级直通: \(error.localizedDescription)")
        }
    }

    private func startPassthroughTunnel(host: String, port: Int, reason: String?) {
        let startTime = Date()
        let flowId = UUID().uuidString
        let urlString = "https://\(host)\(port == 443 ? "" : ":\(port)")"

        let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) ?? .https
        let upstream = NWConnection(
            host: NWEndpoint.Host(host),
            port: nwPort,
            using: DirectParams.tcp()
        )

        upstream.stateUpdateHandler = { [weak self] state in
            guard let self, !self.finished else { return }
            switch state {
            case .ready:
                let okData = Data("HTTP/1.1 200 Connection Established\r\nProxy-Agent: Hound\r\n\r\n".utf8)
                self.client.send(content: okData, completion: .contentProcessed { sendErr in
                    if sendErr != nil {
                        upstream.cancel()
                        self.finish(cancelClient: true)
                        return
                    }
                    let flow = CapturedFlow(
                        id: flowId,
                        sessionId: self.recorder.sessionId,
                        createdAt: startTime,
                        completedAt: Date(),
                        durationMs: max(1, Int(Date().timeIntervalSince(startTime) * 1000)),
                        method: "CONNECT",
                        scheme: "https",
                        host: host,
                        port: port,
                        path: "/",
                        url: urlString,
                        statusCode: 200,
                        statusText: "Tunnel (未解密)",
                        isHTTPS: true,
                        isDecrypted: false,
                        errorMessage: reason
                    )
                    self.recorder.record(flow)
                    TCPPipe.connect(self.client, upstream)
                    self.finish(cancelClient: false)
                })
            case .failed(let err):
                let flow = CapturedFlow(
                    id: flowId,
                    sessionId: self.recorder.sessionId,
                    createdAt: startTime,
                    completedAt: Date(),
                    durationMs: max(1, Int(Date().timeIntervalSince(startTime) * 1000)),
                    method: "CONNECT",
                    scheme: "https",
                    host: host,
                    port: port,
                    path: "/",
                    url: urlString,
                    isHTTPS: true,
                    isDecrypted: false,
                    errorMessage: "连接上游失败: \(err.localizedDescription)"
                )
                self.recorder.record(flow)
                self.sendErrorResponse(status: "502 Bad Gateway", on: self.client)
                upstream.cancel()
            default:
                break
            }
        }
        upstream.start(queue: queue)
    }

    private func startMITMTunnel(host: String, port: Int, identity: SecIdentity, settings: ProxySettings) {
        guard let secIdentity = sec_identity_create(identity) else {
            startPassthroughTunnel(host: host, port: port, reason: "无法构建 sec_identity")
            return
        }

        let tlsOptions = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tlsOptions.securityProtocolOptions, secIdentity)
        sec_protocol_options_set_min_tls_protocol_version(tlsOptions.securityProtocolOptions, .TLSv12)
        // Negotiate HTTP/1.1 inside the MITM tunnel for lightweight, deterministic parsing
        sec_protocol_options_add_tls_application_protocol(tlsOptions.securityProtocolOptions, "http/1.1")

        let serverParams = NWParameters(tls: tlsOptions, tcp: NWProtocolTCP.Options())
        serverParams.allowLocalEndpointReuse = true
        serverParams.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)

        let ephemeralListener: NWListener
        do {
            ephemeralListener = try NWListener(using: serverParams)
        } catch {
            startPassthroughTunnel(host: host, port: port, reason: "TLS Listener 创建失败: \(error.localizedDescription)")
            return
        }

        let connectStart = Date()
        var accepted = false
        var bridgeHandedOver = false
        var pipeStarted = false

        let finishIfBothReady = { [weak self] in
            guard let self, bridgeHandedOver && pipeStarted else { return }
            self.finish(cancelClient: false)
        }

        ephemeralListener.newConnectionHandler = { [weak self] decryptedClient in
            guard let self else {
                decryptedClient.cancel()
                return
            }
            if accepted {
                decryptedClient.cancel()
                return
            }
            accepted = true
            self.stopTLSListener()

            let upstreamTLS = NWProtocolTLS.Options()
            sec_protocol_options_set_tls_server_name(upstreamTLS.securityProtocolOptions, host)
            sec_protocol_options_add_tls_application_protocol(upstreamTLS.securityProtocolOptions, "http/1.1")
            if settings.allowInsecureUpstreamTLS {
                sec_protocol_options_set_verify_block(
                    upstreamTLS.securityProtocolOptions,
                    { _, _, completion in completion(true) },
                    self.queue
                )
            }

            let upstreamParams = DirectParams.tls(upstreamTLS)
            let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) ?? .https
            let upstream = NWConnection(
                host: NWEndpoint.Host(host),
                port: nwPort,
                using: upstreamParams
            )

            // Use a fresh serial queue for the bridge so decryptedClient/upstream never contend with TCPPipe
            let bridgeQueue = DispatchQueue(label: "cn.nicemoe.hound.proxy.bridge")
            let bridge = HTTPTransactionBridge(
                client: decryptedClient,
                upstream: upstream,
                host: host,
                port: port,
                scheme: "https",
                isHTTPS: true,
                isDecrypted: true,
                recorder: self.recorder,
                queue: bridgeQueue,
                registry: self.registry,
                initialClientData: Data(),
                onHandshakeFailure: { [recorder = self.recorder] tlsError, clientSide in
                    let flow = CapturedFlow(
                        sessionId: recorder.sessionId,
                        createdAt: connectStart,
                        completedAt: Date(),
                        durationMs: max(1, Int(Date().timeIntervalSince(connectStart) * 1000)),
                        method: "CONNECT",
                        scheme: "https",
                        host: host,
                        port: port,
                        path: "/",
                        url: "https://\(host)\(port == 443 ? "" : ":\(port)")",
                        isHTTPS: true,
                        isDecrypted: false,
                        errorMessage: recorder.handshakeFailureMessage(host: host, detail: tlsError, clientSide: clientSide)
                    )
                    recorder.record(flow)
                }
            )
            self.registry.retain(bridge)
            bridge.start()

            // IMPORTANT: Do NOT release `self` until loopbackClient has ALSO sent `200 Connection Established`
            // and started TCPPipe — otherwise `self` gets deallocated before Safari receives `200 OK`!
            bridgeHandedOver = true
            finishIfBothReady()
        }

        ephemeralListener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                guard let boundPort = self.tlsListener?.port else {
                    self.stopTLSListener()
                    self.finish(cancelClient: true)
                    return
                }
                let loopbackClient = NWConnection(host: .ipv4(.loopback), port: boundPort, using: DirectParams.tcp())
                loopbackClient.stateUpdateHandler = { [weak self] loopState in
                    guard let self else { return }
                    switch loopState {
                    case .ready:
                        loopbackClient.stateUpdateHandler = nil
                        let clientConn = self.client
                        let ok = Data("HTTP/1.1 200 Connection Established\r\nProxy-Agent: Hound\r\n\r\n".utf8)
                        clientConn.send(content: ok, completion: .contentProcessed { [weak self] sendErr in
                            if sendErr != nil {
                                loopbackClient.cancel()
                                self?.stopTLSListener()
                                self?.finish(cancelClient: true)
                                return
                            }
                            TCPPipe.connect(clientConn, loopbackClient)
                            pipeStarted = true
                            finishIfBothReady()
                        })
                    case .failed:
                        loopbackClient.stateUpdateHandler = nil
                        loopbackClient.cancel()
                        self.stopTLSListener()
                        self.finish(cancelClient: true)
                    default:
                        break
                    }
                }
                loopbackClient.start(queue: self.queue)
            case .waiting(let err):
                self.stopTLSListener()
                self.startPassthroughTunnel(host: host, port: port, reason: "TLS 监听等待异常: \(err.localizedDescription)")
            case .failed(let err):
                self.stopTLSListener()
                self.startPassthroughTunnel(host: host, port: port, reason: "TLS 监听失败: \(err.localizedDescription)")
            default:
                break
            }
        }

        self.tlsListener = ephemeralListener
        ephemeralListener.start(queue: queue)
    }

    private func sendErrorResponse(status: String, on conn: NWConnection) {
        let raw = "HTTP/1.1 \(status)\r\nConnection: close\r\nContent-Length: 0\r\n\r\n"
        conn.send(content: Data(raw.utf8), completion: .contentProcessed { [weak self] _ in
            self?.finish(cancelClient: true)
        })
    }
}

// MARK: - Bidirectional Raw TCP Pipe

/// Pipes bytes both ways and — critically — CANCELS both connections once both directions
/// have finished (or either errors). The previous version only half-closed on EOF and never
/// cancelled, leaking ~2-5 sockets per HTTPS connection until the process hit EMFILE
/// ("Too many open files", POSIX 24), after which every new connection failed.
private final class TCPPipe: @unchecked Sendable {
    private let a: NWConnection
    private let b: NWConnection
    private let lock = NSLock()
    private var doneDirections = 0
    private var closed = false

    private static let countLock = NSLock()
    private static var _live = 0
    static var liveCount: Int {
        countLock.lock(); defer { countLock.unlock() }
        return _live
    }

    private init(_ a: NWConnection, _ b: NWConnection) {
        self.a = a
        self.b = b
        Self.countLock.lock(); Self._live += 1; Self.countLock.unlock()
    }

    static func connect(_ a: NWConnection, _ b: NWConnection) {
        let pipe = TCPPipe(a, b)
        // The pipe is retained by its own pending receive/send closures until closeBoth().
        pipe.forward(from: a, to: b)
        pipe.forward(from: b, to: a)
    }

    private func directionFinished() {
        lock.lock()
        doneDirections += 1
        let both = doneDirections >= 2
        lock.unlock()
        if both { closeBoth() }
    }

    private func closeBoth() {
        lock.lock()
        if closed { lock.unlock(); return }
        closed = true
        lock.unlock()
        Self.countLock.lock(); Self._live -= 1; Self.countLock.unlock()
        a.cancel()
        b.cancel()
    }

    private func forward(from source: NWConnection, to destination: NWConnection) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
            if let data, !data.isEmpty {
                destination.send(content: data, completion: .contentProcessed { sendError in
                    if sendError != nil {
                        self.closeBoth()
                        return
                    }
                    if isComplete {
                        destination.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .idempotent)
                        self.directionFinished()
                    } else {
                        self.forward(from: source, to: destination)
                    }
                })
            } else if isComplete {
                destination.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .idempotent)
                self.directionFinished()
            } else if error != nil {
                self.closeBoth()
            } else {
                self.forward(from: source, to: destination)
            }
        }
    }
}

// MARK: - HTTP/1.1 Transaction Bridge (Keep-Alive capable, Streaming + Recording)

private final class HTTPTransactionBridge: @unchecked Sendable {
    private let client: NWConnection
    private let upstream: NWConnection
    private let host: String
    private let port: Int
    private let scheme: String
    private let isHTTPS: Bool
    private let isDecrypted: Bool
    private let recorder: FlowRecorder
    private let queue: DispatchQueue
    private let registry: ActiveObjectRegistry
    private let onHandshakeFailure: ((String, Bool) -> Void)?

    private var clientBuffer: Data
    private var upstreamBuffer = Data()
    private var clientReady = false
    private var upstreamReady = false
    private var startedTransactions = false
    private var closed = false
    private var completedAnyRequest = false

    private let maxBodyBytes: Int

    init(
        client: NWConnection,
        upstream: NWConnection,
        host: String,
        port: Int,
        scheme: String,
        isHTTPS: Bool,
        isDecrypted: Bool,
        recorder: FlowRecorder,
        queue: DispatchQueue,
        registry: ActiveObjectRegistry,
        initialClientData: Data,
        onHandshakeFailure: ((String, Bool) -> Void)? = nil
    ) {
        self.client = client
        self.upstream = upstream
        self.host = host
        self.port = port
        self.scheme = scheme
        self.isHTTPS = isHTTPS
        self.isDecrypted = isDecrypted
        self.recorder = recorder
        self.queue = queue
        self.registry = registry
        self.clientBuffer = initialClientData
        self.onHandshakeFailure = onHandshakeFailure
        self.maxBodyBytes = recorder.activeSettings().maxStoredBodyBytes
    }

    func start() {
        client.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.clientReady = true
                self.beginIfReady()
            case .failed(let err):
                if !self.completedAnyRequest {
                    // Client rejected our MITM certificate (SSL pinning / untrusted CA).
                    if self.isDecrypted { self.recorder.noteClientTLSFailure(host: self.host) }
                    self.onHandshakeFailure?(err.localizedDescription, true)
                }
                self.teardown()
            case .cancelled:
                self.teardown()
            default:
                break
            }
        }

        upstream.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.upstreamReady = true
                self.beginIfReady()
            case .waiting(let err):
                if !self.completedAnyRequest {
                    self.onHandshakeFailure?("上游连接不可达: \(err.localizedDescription)", false)
                }
                self.teardown()
            case .failed(let err):
                if !self.completedAnyRequest {
                    self.onHandshakeFailure?("上游连接失败: \(err.localizedDescription)", false)
                }
                self.teardown()
            case .cancelled:
                self.teardown()
            default:
                break
            }
        }

        if isHTTPS {
            client.start(queue: queue)
        } else {
            clientReady = true
        }
        upstream.start(queue: queue)
    }

    private func beginIfReady() {
        guard clientReady, upstreamReady, !startedTransactions, !closed else { return }
        startedTransactions = true
        readNextRequest()
    }

    // MARK: - Read & Forward One HTTP Request

    private func readNextRequest() {
        guard !closed else { return }
        if let head = HTTPParser.parseRequestHead(from: clientBuffer) {
            processRequest(head: head)
            return
        }
        client.receive(minimumIncompleteLength: 1, maximumLength: 32_768) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed else { return }
            if let data, !data.isEmpty {
                self.clientBuffer.append(data)
                if let head = HTTPParser.parseRequestHead(from: self.clientBuffer) {
                    self.processRequest(head: head)
                    return
                }
            }
            if isComplete || error != nil {
                self.teardown()
                return
            }
            self.readNextRequest()
        }
    }

    private func processRequest(head: HTTPRequestHead) {
        let requestStartedAt = Date()
        let flowId = UUID().uuidString

        let (resolvedHost, resolvedPort, originTarget, pathOnly, queryOnly, fullURL) = normalizeTarget(head: head)
        clientBuffer.removeSubrange(0..<head.headerEndIndex)

        let rewrittenHeader = HTTPParser.serializeOriginRequestHead(
            method: head.method,
            originTarget: originTarget,
            version: head.version,
            headers: head.headers
        )

        readRequestBody(head: head, collectedRaw: Data()) { [weak self] rawBody, decodedBody, totalSize in
            guard let self, !self.closed else { return }

            var payloadToSend = rewrittenHeader
            if !rawBody.isEmpty {
                payloadToSend.append(rawBody)
            }

            let reqContentEncoding = head.headerValue(for: "content-encoding")
            let storedReqBody = CompressionHelper.decompressIfNeeded(decodedBody, contentEncoding: reqContentEncoding)

            let initialFlow = CapturedFlow(
                id: flowId,
                sessionId: self.recorder.sessionId,
                createdAt: requestStartedAt,
                method: head.method,
                scheme: self.scheme,
                host: resolvedHost,
                port: resolvedPort,
                path: pathOnly,
                query: queryOnly,
                url: fullURL,
                protocolVersion: head.version,
                requestHeaders: head.headers,
                requestBody: storedReqBody.isEmpty ? nil : storedReqBody,
                requestBodySize: totalSize,
                requestContentType: head.headerValue(for: "content-type"),
                isHTTPS: self.isHTTPS,
                isDecrypted: self.isDecrypted
            )

            self.upstream.send(content: payloadToSend, completion: .contentProcessed { sendErr in
                if let sendErr {
                    var failedFlow = initialFlow
                    failedFlow.completedAt = Date()
                    failedFlow.durationMs = max(1, Int(Date().timeIntervalSince(requestStartedAt) * 1000))
                    failedFlow.errorMessage = "发送请求失败: \(sendErr.localizedDescription)"
                    self.recorder.record(failedFlow)
                    self.teardown()
                    return
                }
                self.readAndForwardResponse(for: initialFlow, requestHead: head, startedAt: requestStartedAt)
            })
        }
    }

    private func readRequestBody(
        head: HTTPRequestHead,
        collectedRaw: Data,
        completion: @escaping (Data, Data, Int) -> Void
    ) {
        if head.isChunked {
            var raw = collectedRaw
            if !clientBuffer.isEmpty {
                raw.append(clientBuffer)
                clientBuffer.removeAll(keepingCapacity: true)
            }
            let parsed = HTTPParser.parseChunkedBody(raw, maxCaptureBytes: maxBodyBytes)
            if parsed.isComplete {
                let exactRaw = raw.subdata(in: 0..<parsed.consumed)
                if parsed.consumed < raw.count {
                    clientBuffer = raw.subdata(in: parsed.consumed..<raw.count)
                }
                completion(exactRaw, parsed.decoded, parsed.decoded.count)
                return
            }
            client.receive(minimumIncompleteLength: 1, maximumLength: 32_768) { [weak self] data, _, isComplete, error in
                guard let self, !self.closed else { return }
                var nextRaw = raw
                if let data, !data.isEmpty { nextRaw.append(data) }
                if isComplete || error != nil {
                    let finalParsed = HTTPParser.parseChunkedBody(nextRaw, maxCaptureBytes: self.maxBodyBytes)
                    completion(nextRaw, finalParsed.decoded, finalParsed.decoded.count)
                    return
                }
                self.readRequestBody(head: head, collectedRaw: nextRaw, completion: completion)
            }
            return
        }

        let expectedLength = head.contentLength ?? 0
        if expectedLength <= 0 {
            completion(Data(), Data(), 0)
            return
        }

        var raw = collectedRaw
        if !clientBuffer.isEmpty {
            let needed = expectedLength - raw.count
            let take = min(needed, clientBuffer.count)
            raw.append(clientBuffer.subdata(in: 0..<take))
            clientBuffer.removeSubrange(0..<take)
        }

        if raw.count >= expectedLength {
            let capped = raw.count > maxBodyBytes ? raw.subdata(in: 0..<maxBodyBytes) : raw
            completion(raw, capped, raw.count)
            return
        }

        client.receive(minimumIncompleteLength: 1, maximumLength: min(65_536, expectedLength - raw.count)) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed else { return }
            var nextRaw = raw
            if let data, !data.isEmpty { nextRaw.append(data) }
            if nextRaw.count >= expectedLength || isComplete || error != nil {
                let capped = nextRaw.count > self.maxBodyBytes ? nextRaw.subdata(in: 0..<self.maxBodyBytes) : nextRaw
                completion(nextRaw, capped, nextRaw.count)
                return
            }
            self.readRequestBody(head: head, collectedRaw: nextRaw, completion: completion)
        }
    }

    // MARK: - Read & Forward One HTTP Response

    private func readAndForwardResponse(for flow: CapturedFlow, requestHead: HTTPRequestHead, startedAt: Date) {
        guard !closed else { return }
        if let resHead = HTTPParser.parseResponseHead(from: upstreamBuffer) {
            forwardResponse(flow: flow, requestHead: requestHead, resHead: resHead, startedAt: startedAt)
            return
        }
        upstream.receive(minimumIncompleteLength: 1, maximumLength: 32_768) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed else { return }
            if let data, !data.isEmpty {
                self.upstreamBuffer.append(data)
                if let resHead = HTTPParser.parseResponseHead(from: self.upstreamBuffer) {
                    self.forwardResponse(flow: flow, requestHead: requestHead, resHead: resHead, startedAt: startedAt)
                    return
                }
            }
            if isComplete || error != nil {
                var failedFlow = flow
                failedFlow.completedAt = Date()
                failedFlow.durationMs = max(1, Int(Date().timeIntervalSince(startedAt) * 1000))
                failedFlow.errorMessage = error?.localizedDescription ?? "服务器未返回响应就关闭了连接（常见于被广告拦截 / DNS 屏蔽的域名）"
                self.recorder.record(failedFlow)
                self.teardown()
                return
            }
            self.readAndForwardResponse(for: flow, requestHead: requestHead, startedAt: startedAt)
        }
    }

    private func forwardResponse(
        flow: CapturedFlow,
        requestHead: HTTPRequestHead,
        resHead: HTTPResponseHead,
        startedAt: Date
    ) {
        let headerBytes = upstreamBuffer.subdata(in: 0..<resHead.headerEndIndex)
        upstreamBuffer.removeSubrange(0..<resHead.headerEndIndex)

        client.send(content: headerBytes, completion: .contentProcessed { [weak self] sendErr in
            guard let self else { return }
            if sendErr != nil {
                self.teardown()
                return
            }

            if resHead.hasNoBody(forRequestMethod: requestHead.method) {
                self.finishTransaction(
                    flow: flow,
                    requestHead: requestHead,
                    resHead: resHead,
                    capturedBody: Data(),
                    totalBodySize: 0,
                    startedAt: startedAt,
                    connectionClosedByUpstream: false
                )
                return
            }

            if resHead.isChunked {
                self.streamChunkedResponseBody(
                    flow: flow,
                    requestHead: requestHead,
                    resHead: resHead,
                    startedAt: startedAt,
                    tracker: ChunkedStreamTracker(maxCaptureBytes: self.maxBodyBytes)
                )
            } else if let contentLength = resHead.contentLength {
                self.streamFixedLengthResponseBody(
                    flow: flow,
                    requestHead: requestHead,
                    resHead: resHead,
                    startedAt: startedAt,
                    expectedLength: contentLength,
                    receivedSoFar: 0,
                    capturedBody: Data()
                )
            } else {
                self.streamUntilEOFResponseBody(
                    flow: flow,
                    requestHead: requestHead,
                    resHead: resHead,
                    startedAt: startedAt,
                    totalBytes: 0,
                    capturedBody: Data()
                )
            }
        })
    }

    private func streamFixedLengthResponseBody(
        flow: CapturedFlow,
        requestHead: HTTPRequestHead,
        resHead: HTTPResponseHead,
        startedAt: Date,
        expectedLength: Int,
        receivedSoFar: Int,
        capturedBody: Data
    ) {
        var total = receivedSoFar
        var captured = capturedBody

        if !upstreamBuffer.isEmpty && total < expectedLength {
            let needed = expectedLength - total
            let take = min(needed, upstreamBuffer.count)
            let chunk = upstreamBuffer.subdata(in: 0..<take)
            upstreamBuffer.removeSubrange(0..<take)
            total += take
            if captured.count < maxBodyBytes {
                captured.append(chunk.prefix(maxBodyBytes - captured.count))
            }

            client.send(content: chunk, completion: .contentProcessed { [weak self] err in
                guard let self else { return }
                if err != nil { self.teardown(); return }
                if total >= expectedLength {
                    self.finishTransaction(
                        flow: flow,
                        requestHead: requestHead,
                        resHead: resHead,
                        capturedBody: captured,
                        totalBodySize: total,
                        startedAt: startedAt,
                        connectionClosedByUpstream: false
                    )
                } else {
                    self.streamFixedLengthResponseBody(
                        flow: flow,
                        requestHead: requestHead,
                        resHead: resHead,
                        startedAt: startedAt,
                        expectedLength: expectedLength,
                        receivedSoFar: total,
                        capturedBody: captured
                    )
                }
            })
            return
        }

        if total >= expectedLength {
            finishTransaction(
                flow: flow,
                requestHead: requestHead,
                resHead: resHead,
                capturedBody: captured,
                totalBodySize: total,
                startedAt: startedAt,
                connectionClosedByUpstream: false
            )
            return
        }

        upstream.receive(minimumIncompleteLength: 1, maximumLength: min(32_768, expectedLength - total)) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed else { return }
            if let data, !data.isEmpty {
                self.upstreamBuffer.append(data)
                self.streamFixedLengthResponseBody(
                    flow: flow,
                    requestHead: requestHead,
                    resHead: resHead,
                    startedAt: startedAt,
                    expectedLength: expectedLength,
                    receivedSoFar: total,
                    capturedBody: captured
                )
                return
            }
            if isComplete || error != nil {
                self.finishTransaction(
                    flow: flow,
                    requestHead: requestHead,
                    resHead: resHead,
                    capturedBody: captured,
                    totalBodySize: total,
                    startedAt: startedAt,
                    connectionClosedByUpstream: true
                )
            }
        }
    }

    /// O(1)-memory streaming forwarder for HTTP/1.1 chunked responses (safe for large assets in 50 MB extension).
    private func streamChunkedResponseBody(
        flow: CapturedFlow,
        requestHead: HTTPRequestHead,
        resHead: HTTPResponseHead,
        startedAt: Date,
        tracker: ChunkedStreamTracker
    ) {
        if !upstreamBuffer.isEmpty {
            let result = tracker.consume(upstreamBuffer)
            let bytesToSend = upstreamBuffer.subdata(in: 0..<result.consumed)
            if result.consumed < upstreamBuffer.count {
                upstreamBuffer = upstreamBuffer.subdata(in: result.consumed..<upstreamBuffer.count)
            } else {
                upstreamBuffer.removeAll(keepingCapacity: true)
            }

            let nextStep = { [weak self] in
                guard let self else { return }
                if result.isComplete {
                    self.finishTransaction(
                        flow: flow,
                        requestHead: requestHead,
                        resHead: resHead,
                        capturedBody: tracker.capturedDecodedBody,
                        totalBodySize: tracker.totalDecodedBytes,
                        startedAt: startedAt,
                        connectionClosedByUpstream: false
                    )
                } else {
                    self.streamChunkedResponseBody(
                        flow: flow,
                        requestHead: requestHead,
                        resHead: resHead,
                        startedAt: startedAt,
                        tracker: tracker
                    )
                }
            }

            if bytesToSend.isEmpty {
                nextStep()
            } else {
                client.send(content: bytesToSend, completion: .contentProcessed { [weak self] err in
                    if err != nil { self?.teardown(); return }
                    nextStep()
                })
            }
            return
        }

        upstream.receive(minimumIncompleteLength: 1, maximumLength: 32_768) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed else { return }
            if let data, !data.isEmpty {
                self.upstreamBuffer.append(data)
                self.streamChunkedResponseBody(
                    flow: flow,
                    requestHead: requestHead,
                    resHead: resHead,
                    startedAt: startedAt,
                    tracker: tracker
                )
                return
            }
            if isComplete || error != nil {
                self.finishTransaction(
                    flow: flow,
                    requestHead: requestHead,
                    resHead: resHead,
                    capturedBody: tracker.capturedDecodedBody,
                    totalBodySize: tracker.totalDecodedBytes,
                    startedAt: startedAt,
                    connectionClosedByUpstream: true
                )
            }
        }
    }

    private func streamUntilEOFResponseBody(
        flow: CapturedFlow,
        requestHead: HTTPRequestHead,
        resHead: HTTPResponseHead,
        startedAt: Date,
        totalBytes: Int,
        capturedBody: Data
    ) {
        var total = totalBytes
        var captured = capturedBody

        if !upstreamBuffer.isEmpty {
            let chunk = upstreamBuffer
            upstreamBuffer.removeAll(keepingCapacity: true)
            total += chunk.count
            if captured.count < maxBodyBytes {
                captured.append(chunk.prefix(maxBodyBytes - captured.count))
            }
            client.send(content: chunk, completion: .contentProcessed { [weak self] err in
                guard let self else { return }
                if err != nil { self.teardown(); return }
                self.streamUntilEOFResponseBody(
                    flow: flow,
                    requestHead: requestHead,
                    resHead: resHead,
                    startedAt: startedAt,
                    totalBytes: total,
                    capturedBody: captured
                )
            })
            return
        }

        upstream.receive(minimumIncompleteLength: 1, maximumLength: 32_768) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed else { return }
            if let data, !data.isEmpty {
                self.upstreamBuffer.append(data)
                self.streamUntilEOFResponseBody(
                    flow: flow,
                    requestHead: requestHead,
                    resHead: resHead,
                    startedAt: startedAt,
                    totalBytes: total,
                    capturedBody: captured
                )
                return
            }
            if isComplete || error != nil {
                self.finishTransaction(
                    flow: flow,
                    requestHead: requestHead,
                    resHead: resHead,
                    capturedBody: captured,
                    totalBodySize: total,
                    startedAt: startedAt,
                    connectionClosedByUpstream: true
                )
            }
        }
    }

    private func finishTransaction(
        flow: CapturedFlow,
        requestHead: HTTPRequestHead,
        resHead: HTTPResponseHead,
        capturedBody: Data,
        totalBodySize: Int,
        startedAt: Date,
        connectionClosedByUpstream: Bool
    ) {
        completedAnyRequest = true
        let contentEncoding = resHead.headerValue(for: "content-encoding")
        let displayBody = CompressionHelper.decompressIfNeeded(capturedBody, contentEncoding: contentEncoding)
        let cappedDisplay = displayBody.count > maxBodyBytes ? displayBody.subdata(in: 0..<maxBodyBytes) : displayBody

        var completed = flow
        completed.completedAt = Date()
        completed.durationMs = max(1, Int(Date().timeIntervalSince(startedAt) * 1000))
        completed.statusCode = resHead.statusCode
        completed.statusText = resHead.statusText
        completed.responseHeaders = resHead.headers
        completed.responseBody = cappedDisplay.isEmpty ? nil : cappedDisplay
        completed.responseBodySize = max(totalBodySize, cappedDisplay.count)
        completed.responseContentType = resHead.headerValue(for: "content-type")
        recorder.record(completed)

        if !connectionClosedByUpstream && requestHead.shouldKeepAlive && resHead.shouldKeepAlive {
            readNextRequest()
        } else {
            teardown()
        }
    }

    // MARK: - Helpers

    private func normalizeTarget(head: HTTPRequestHead) -> (host: String, port: Int, originTarget: String, path: String, query: String?, fullURL: String) {
        if !isHTTPS, head.target.lowercased().hasPrefix("http://"), let url = URL(string: head.target) {
            let h = url.host ?? host
            let p = url.port ?? 80
            let path = url.path.isEmpty ? "/" : url.path
            let query = url.query
            let origin = query.map { "\(path)?\($0)" } ?? path
            return (h, p, origin, path, query, head.target)
        }

        let originTarget = head.target.isEmpty ? "/" : head.target
        let parts = originTarget.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let pathOnly = parts.first.map(String.init) ?? "/"
        let queryOnly = parts.count > 1 ? String(parts[1]) : nil

        let defaultPort = isHTTPS ? 443 : 80
        let portSuffix = port == defaultPort ? "" : ":\(port)"
        let fullURL = "\(scheme)://\(host)\(portSuffix)\(originTarget)"
        return (host, port, originTarget, pathOnly, queryOnly, fullURL)
    }

    private func teardown() {
        guard !closed else { return }
        closed = true
        client.cancel()
        upstream.cancel()
        registry.release(self)
    }
}

// MARK: - Streaming Chunked Transfer-Encoding State Machine

private final class ChunkedStreamTracker {
    private enum State {
        case readingSizeLine
        case readingChunkData(remaining: Int)
        case readingChunkCRLF(remaining: Int)
        case readingTrailers
        case done
    }

    private var state: State = .readingSizeLine
    private var lineBuffer = Data()
    private let maxCaptureBytes: Int
    private(set) var capturedDecodedBody = Data()
    private(set) var totalDecodedBytes: Int = 0

    init(maxCaptureBytes: Int) {
        self.maxCaptureBytes = maxCaptureBytes
    }

    func consume(_ chunk: Data) -> (consumed: Int, isComplete: Bool) {
        let bytes = [UInt8](chunk)
        var i = 0

        while i < bytes.count {
            switch state {
            case .readingSizeLine:
                let b = bytes[i]
                i += 1
                lineBuffer.append(b)
                if lineBuffer.count >= 2 && lineBuffer[lineBuffer.count - 2] == 0x0D && lineBuffer[lineBuffer.count - 1] == 0x0A {
                    let lineData = lineBuffer.dropLast(2)
                    lineBuffer.removeAll(keepingCapacity: true)
                    let lineStr = String(data: Data(lineData), encoding: .ascii) ?? ""
                    let hexPart = lineStr.split(separator: ";").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
                    guard let size = Int(hexPart, radix: 16) else {
                        state = .done
                        return (i, true)
                    }
                    if size == 0 {
                        state = .readingTrailers
                    } else {
                        state = .readingChunkData(remaining: size)
                    }
                }

            case .readingChunkData(let remaining):
                let available = bytes.count - i
                let take = min(remaining, available)
                if capturedDecodedBody.count < maxCaptureBytes {
                    let captureLen = min(take, maxCaptureBytes - capturedDecodedBody.count)
                    capturedDecodedBody.append(contentsOf: bytes[i..<(i + captureLen)])
                }
                totalDecodedBytes += take
                i += take
                let left = remaining - take
                if left == 0 {
                    state = .readingChunkCRLF(remaining: 2)
                } else {
                    state = .readingChunkData(remaining: left)
                }

            case .readingChunkCRLF(let remaining):
                let take = min(remaining, bytes.count - i)
                i += take
                let left = remaining - take
                state = left == 0 ? .readingSizeLine : .readingChunkCRLF(remaining: left)

            case .readingTrailers:
                let b = bytes[i]
                i += 1
                lineBuffer.append(b)
                if lineBuffer.count >= 2 && lineBuffer[lineBuffer.count - 2] == 0x0D && lineBuffer[lineBuffer.count - 1] == 0x0A {
                    if lineBuffer.count == 2 {
                        lineBuffer.removeAll(keepingCapacity: true)
                        state = .done
                        return (i, true)
                    } else {
                        // Consume non-empty trailer header line and wait for final blank CRLF
                        lineBuffer.removeAll(keepingCapacity: true)
                    }
                }

            case .done:
                return (i, true)
            }
        }

        if case .done = state {
            return (i, true)
        }
        return (i, false)
    }
}

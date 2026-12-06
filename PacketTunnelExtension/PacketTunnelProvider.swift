import Foundation
import Network
import NetworkExtension

/// HTTP/HTTPS proxy-only `NEPacketTunnelProvider` (same configuration as wanghongenpin/proxypin).
///
/// The MITM proxy runs in the main app on `127.0.0.1:<port>`. If the main app is suspended or killed,
/// leaving `NEProxySettings` in place would send every request to a dead proxy and the whole device
/// would appear offline. A watchdog therefore probes the proxy every few seconds:
///   - 2 consecutive failures  -> remove the proxy from the tunnel settings (device goes direct)
///   - proxy answers again     -> re-apply the proxy settings (capture resumes automatically)
/// The watchdog only acts after the proxy has answered at least once, so a probe that can never
/// reach the app cannot disable capture.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let watchdogQueue = DispatchQueue(label: "cn.nicemoe.hound.tunnel.watchdog")
    private var watchdogTimer: DispatchSourceTimer?
    private var proxyPort = Int(AppConfig.proxyPort)
    private var proxyApplied = true
    private var everReachable = false
    private var consecutiveFailures = 0
    private var probeInFlight = false

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        if let proto = protocolConfiguration as? NETunnelProviderProtocol,
           let config = proto.providerConfiguration,
           let configuredPort = config["proxyPort"] as? Int,
           configuredPort > 0 && configuredPort <= Int(UInt16.max) {
            proxyPort = configuredPort
        }

        setTunnelNetworkSettings(makeSettings(withProxy: true)) { [weak self] error in
            if error == nil {
                self?.startWatchdog()
            }
            completionHandler(error)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        watchdogTimer?.cancel()
        watchdogTimer = nil
        completionHandler()
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        completionHandler?(messageData)
    }

    // MARK: - Settings

    private func makeSettings(withProxy: Bool) -> NEPacketTunnelNetworkSettings {
        let networkSettings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        networkSettings.mtu = 1500

        // /32 host mask, NO includedRoutes / excludedRoutes: loopback and non-HTTP traffic untouched.
        networkSettings.ipv4Settings = NEIPv4Settings(addresses: ["10.0.0.2"], subnetMasks: ["255.255.255.255"])

        guard withProxy else { return networkSettings }

        let proxySettings = NEProxySettings()
        let localProxy = NEProxyServer(address: "127.0.0.1", port: proxyPort)
        proxySettings.autoProxyConfigurationEnabled = false
        proxySettings.httpEnabled = true
        proxySettings.httpServer = localProxy
        proxySettings.httpsEnabled = true
        proxySettings.httpsServer = localProxy
        proxySettings.excludeSimpleHostnames = false
        proxySettings.matchDomains = [""]
        proxySettings.exceptionList = ["127.0.0.1", "localhost", "::1"]
        networkSettings.proxySettings = proxySettings
        return networkSettings
    }

    // MARK: - Watchdog

    private func startWatchdog() {
        let timer = DispatchSource.makeTimerSource(queue: watchdogQueue)
        timer.schedule(deadline: .now() + 3, repeating: 3)
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        watchdogTimer = timer
    }

    private func tick() {
        guard !probeInFlight else { return }
        probeInFlight = true
        probeProxy { [weak self] ok in
            guard let self else { return }
            self.watchdogQueue.async {
                self.probeInFlight = false
                self.handleProbe(ok: ok)
            }
        }
    }

    private func handleProbe(ok: Bool) {
        if ok {
            everReachable = true
            consecutiveFailures = 0
            if !proxyApplied {
                apply(withProxy: true)
            }
        } else {
            guard everReachable else { return }
            consecutiveFailures += 1
            if consecutiveFailures >= 2 && proxyApplied {
                apply(withProxy: false)
            }
        }
    }

    private func apply(withProxy: Bool) {
        proxyApplied = withProxy
        setTunnelNetworkSettings(makeSettings(withProxy: withProxy)) { [weak self] error in
            if error != nil {
                // Retry on the next tick.
                self?.watchdogQueue.async { self?.proxyApplied = !withProxy }
            }
        }
    }

    /// Sends `GET /__pulse__/sync` straight to the in-app proxy (bypassing any proxy) and
    /// succeeds only if an HTTP response arrives within 2 seconds. A suspended app still has its
    /// listening socket open (TCP connect succeeds), so a real HTTP answer is required.
    private func probeProxy(completion: @escaping (Bool) -> Void) {
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: proxyPort)) else {
            completion(false)
            return
        }
        let params = NWParameters.tcp
        params.preferNoProxies = true
        let conn = NWConnection(host: .ipv4(.loopback), port: port, using: params)

        var finished = false
        let finish: (Bool) -> Void = { ok in
            guard !finished else { return }
            finished = true
            conn.cancel()
            completion(ok)
        }

        conn.stateUpdateHandler = { state in
            switch state {
            case .ready:
                let req = "GET /__pulse__/sync HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n"
                conn.send(content: Data(req.utf8), completion: .contentProcessed { error in
                    if error != nil { finish(false); return }
                    conn.receive(minimumIncompleteLength: 1, maximumLength: 64) { data, _, _, _ in
                        let head = data.flatMap { String(data: $0, encoding: .ascii) } ?? ""
                        finish(head.hasPrefix("HTTP/1."))
                    }
                })
            case .failed, .cancelled:
                finish(false)
            default:
                break
            }
        }
        conn.start(queue: watchdogQueue)
        watchdogQueue.asyncAfter(deadline: .now() + 2) { finish(false) }
    }
}

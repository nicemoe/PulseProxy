import Foundation

extension Notification.Name {
    static let pulseFlowDidUpdate = Notification.Name("cn.nicemoe.hound.local.flowDidUpdate")
    static let pulseDiagnosticsDidUpdate = Notification.Name("cn.nicemoe.hound.local.diagnosticsDidUpdate")
}

/// In-process flow recorder running directly inside the Main App alongside `MITMProxyServer`.
/// Writes every captured flow immediately to `CaptureDatabase.shared` and notifies SwiftUI
/// on the main thread with zero IPC/XPC/App-Group overhead.
final class FlowRecorder: @unchecked Sendable {
    let sessionId: String
    private let database: CaptureDatabase
    private let lock = NSLock()
    private let notifyQueue = DispatchQueue(label: "cn.nicemoe.hound.recorder.notify")

    private var lastNotifyTime: CFAbsoluteTime = 0
    private var pendingNotify = false

    private var currentSettings: ProxySettings
    private var proxyListening = false
    private var activeProxyPort: UInt16 = AppConfig.proxyPort
    private var acceptedConnections = 0
    private var recordedFlows = 0
    private var decryptedHTTPSCount = 0
    private var lastError: String?

    /// Hosts whose clients rejected our MITM certificate (SSL pinning). After 2 failures we stop
    /// decrypting them for this session and tunnel them straight through, so those apps keep working.
    private var clientTLSFailures: [String: Int] = [:]
    private var autoBypassHosts: Set<String> = []

    func noteClientTLSFailure(host: String) {
        let key = host.lowercased()
        lock.lock()
        clientTLSFailures[key, default: 0] += 1
        if clientTLSFailures[key, default: 0] >= 2 {
            autoBypassHosts.insert(key)
        }
        lock.unlock()
    }

    func isAutoBypassed(host: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return autoBypassHosts.contains(host.lowercased())
    }

    /// Whether the Pulse root CA is installed and fully trusted (evaluated once per capture session).
    private lazy var caTrusted: Bool = CertificateAuthority.shared.evaluateSystemTrust().isTrusted

    /// Human-readable reason for a failed HTTPS interception, distinguishing:
    ///  - the app rejecting our certificate although the CA is trusted  -> SSL Pinning
    ///  - the CA itself not being trusted yet                             -> trust settings
    ///  - the real server being unreachable                               -> upstream problem
    /// The first line is the summary shown in lists; the raw system error follows after a newline.
    func handshakeFailureMessage(host: String, detail: String, clientSide: Bool) -> String {
        let summary: String
        if !clientSide {
            summary = "无法连接到目标服务器"
        } else {
            lock.lock()
            let trusted = caTrusted
            lock.unlock()
            if trusted {
                summary = isAutoBypassed(host: host)
                    ? "该 App 只信任自己的证书（SSL Pinning），已自动直通，后续请求不再解密"
                    : "该 App 只信任自己的证书（SSL Pinning），拒绝了 \(AppConfig.appName) 的证书"
            } else {
                summary = "\(AppConfig.appName) 根证书尚未被信任：请到 设置 → 通用 → 关于本机 → 证书信任设置 中开启"
            }
        }
        return "\(summary)\n技术细节：\(detail)"
    }

    init(sessionId: String, initialSettings: ProxySettings = ProxySettings.load(), database: CaptureDatabase = .shared) {
        self.sessionId = sessionId
        self.currentSettings = initialSettings
        self.database = database
    }

    func activeSettings() -> ProxySettings {
        lock.lock()
        let s = currentSettings
        lock.unlock()
        return s
    }

    func updateSettings(_ settings: ProxySettings) {
        lock.lock()
        currentSettings = settings
        lock.unlock()
        settings.save()
    }

    func setProxyListening(_ listening: Bool, port: UInt16? = nil, error: String? = nil) {
        lock.lock()
        proxyListening = listening
        if let port { activeProxyPort = port }
        if let error { lastError = error }
        lock.unlock()
        postDiagnosticsUpdate()
    }

    func recordError(_ error: String) {
        lock.lock()
        lastError = error
        lock.unlock()
        postDiagnosticsUpdate()
    }

    func incrementAcceptedConnections() {
        lock.lock()
        acceptedConnections += 1
        lock.unlock()
        postDiagnosticsUpdate()
    }

    func record(_ flow: CapturedFlow) {
        let settings = activeSettings()
        guard settings.shouldRecord(host: flow.host) else { return }

        database.upsertFlow(flow)

        lock.lock()
        recordedFlows += 1
        if flow.isDecrypted {
            decryptedHTTPSCount += 1
        }
        lock.unlock()

        scheduleFlowUpdate()
        postDiagnosticsUpdate()
    }

    func currentDiagnostics() -> TunnelDiagnostics {
        lock.lock()
        let diag = TunnelDiagnostics(
            sessionId: sessionId,
            proxyListening: proxyListening,
            proxyPort: activeProxyPort,
            acceptedConnections: acceptedConnections,
            recordedFlows: recordedFlows,
            decryptedHTTPSCount: decryptedHTTPSCount,
            appGroupAvailable: true,
            lastError: lastError
        )
        lock.unlock()
        return diag
    }

    func buildSyncResponse(sinceSeq: Int64) -> TunnelIPCResponse {
        TunnelIPCResponse(diagnostics: currentDiagnostics(), latestSeq: 0, flows: [])
    }

    private func scheduleFlowUpdate() {
        notifyQueue.async { [weak self] in
            guard let self else { return }
            let now = CFAbsoluteTimeGetCurrent()
            if now - self.lastNotifyTime >= 0.45 {
                self.lastNotifyTime = now
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .pulseFlowDidUpdate, object: nil)
                }
            } else if !self.pendingNotify {
                self.pendingNotify = true
                self.notifyQueue.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                    guard let self else { return }
                    self.pendingNotify = false
                    self.lastNotifyTime = CFAbsoluteTimeGetCurrent()
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: .pulseFlowDidUpdate, object: nil)
                    }
                }
            }
        }
    }

    private func postDiagnosticsUpdate() {
        notifyQueue.async { [weak self] in
            guard let self else { return }
            let diag = self.currentDiagnostics()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .pulseDiagnosticsDidUpdate, object: diag)
            }
        }
    }
}

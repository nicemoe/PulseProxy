import Foundation

/// Records HTTP/HTTPS proxy transactions into SQLite, maintains a bounded in-memory ring buffer
/// for cross-process XPC sync (`handleAppMessage`), and tracks live proxy diagnostics.
final class FlowRecorder: @unchecked Sendable {
    let sessionId: String
    private let database: CaptureDatabase
    private let lock = NSLock()
    private let notifyQueue = DispatchQueue(label: "com.pulseproxy.recorder.notify")

    private var lastNotifyTime: CFAbsoluteTime = 0
    private var pendingNotify = false

    private var currentSettings: ProxySettings
    private var seqCounter: Int64 = 0
    private var ringBuffer: [(seq: Int64, flow: CapturedFlow)] = []
    private let maxBufferedFlows = 200

    private var proxyListening = false
    private var activeProxyPort: UInt16 = AppConfig.proxyPort
    private var acceptedConnections = 0
    private var recordedFlows = 0
    private var decryptedHTTPSCount = 0
    private var lastError: String?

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
    }

    func recordError(_ error: String) {
        lock.lock()
        lastError = error
        lock.unlock()
    }

    func incrementAcceptedConnections() {
        lock.lock()
        acceptedConnections += 1
        lock.unlock()
    }

    func record(_ flow: CapturedFlow) {
        let settings = activeSettings()
        guard settings.shouldRecord(host: flow.host) else { return }

        database.upsertFlow(flow)

        // Store a lightweight copy in the XPC sync buffer (cap individual body to 256 KB for fast XPC)
        var ipcFlow = flow
        let ipcBodyCap = 262_144
        if let req = ipcFlow.requestBody, req.count > ipcBodyCap {
            ipcFlow.requestBody = req.subdata(in: 0..<ipcBodyCap)
        }
        if let res = ipcFlow.responseBody, res.count > ipcBodyCap {
            ipcFlow.responseBody = res.subdata(in: 0..<ipcBodyCap)
        }

        lock.lock()
        seqCounter += 1
        recordedFlows += 1
        if flow.isDecrypted {
            decryptedHTTPSCount += 1
        }
        ringBuffer.append((seq: seqCounter, flow: ipcFlow))
        if ringBuffer.count > maxBufferedFlows {
            ringBuffer.removeFirst(ringBuffer.count - maxBufferedFlows)
        }
        lock.unlock()

        scheduleNotification()
    }

    func buildSyncResponse(sinceSeq: Int64) -> TunnelIPCResponse {
        let appGroupAvailable = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroupIdentifier) != nil

        lock.lock()
        let latest = seqCounter
        let delta = ringBuffer.filter { $0.seq > sinceSeq }.map(\.flow)
        let diag = TunnelDiagnostics(
            sessionId: sessionId,
            proxyListening: proxyListening,
            proxyPort: activeProxyPort,
            acceptedConnections: acceptedConnections,
            recordedFlows: recordedFlows,
            decryptedHTTPSCount: decryptedHTTPSCount,
            appGroupAvailable: appGroupAvailable,
            lastError: lastError
        )
        lock.unlock()

        return TunnelIPCResponse(diagnostics: diag, latestSeq: latest, flows: delta)
    }

    /// Coalesces rapid Darwin notifications to at most ~8/sec to save CPU & battery in the extension.
    private func scheduleNotification() {
        notifyQueue.async { [weak self] in
            guard let self else { return }
            let now = CFAbsoluteTimeGetCurrent()
            if now - self.lastNotifyTime >= 0.12 {
                self.lastNotifyTime = now
                DarwinNotifier.post(AppConfig.flowDidUpdateNotification)
            } else if !self.pendingNotify {
                self.pendingNotify = true
                self.notifyQueue.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    guard let self else { return }
                    self.pendingNotify = false
                    self.lastNotifyTime = CFAbsoluteTimeGetCurrent()
                    DarwinNotifier.post(AppConfig.flowDidUpdateNotification)
                }
            }
        }
    }
}

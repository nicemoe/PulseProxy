import Foundation

/// Records HTTP/HTTPS proxy transactions into the shared SQLite database and notifies
/// the Main App via Darwin Notifications so the live traffic view updates immediately.
final class FlowRecorder: @unchecked Sendable {
    let sessionId: String
    private let database: CaptureDatabase
    private let notifyQueue = DispatchQueue(label: "com.pulseproxy.recorder.notify")
    private var lastNotifyTime: CFAbsoluteTime = 0
    private var pendingNotify = false

    init(sessionId: String, database: CaptureDatabase = .shared) {
        self.sessionId = sessionId
        self.database = database
    }

    func record(_ flow: CapturedFlow) {
        let settings = ProxySettings.load()
        guard settings.shouldRecord(host: flow.host) else { return }
        database.upsertFlow(flow)
        scheduleNotification()
    }

    /// Coalesces rapid Darwin notifications to at most ~10/sec to save CPU & battery in the extension.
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

import Combine
import Foundation

@MainActor
final class CaptureViewModel: ObservableObject {
    @Published var flows: [CapturedFlow] = []
    @Published var query = FlowSearchQuery(limit: 250)
    @Published var isShowingFilterSheet = false
    @Published var isReplayingFlowId: String?
    @Published var toastMessage: String?
    @Published var caTrustStatus: CATrustStatus = .notGenerated

    private var refreshTask: Task<Void, Never>?
    private var darwinRegistered = false

    init() {
        registerDarwinObserver()
        reload()
        refreshCATrustStatus()
    }

    func refreshCATrustStatus() {
        Task.detached(priority: .utility) {
            let status = CertificateAuthority.shared.evaluateSystemTrust()
            await MainActor.run { [weak self] in
                self?.caTrustStatus = status
            }
        }
    }

    deinit {
        let ptr = Unmanaged.passUnretained(self).toOpaque()
        DarwinNotifier.removeObserver(ptr)
    }

    func reload() {
        var currentQuery = query
        // When VPN is actively capturing, focus on the active session; otherwise show recent flows
        if VPNManager.shared.isRunning, let activeId = ProxySettings.load().activeSessionId {
            currentQuery.sessionId = activeId
        } else {
            currentQuery.sessionId = nil
        }

        refreshTask?.cancel()
        refreshTask = Task.detached(priority: .userInitiated) { [currentQuery] in
            let fetched = CaptureDatabase.shared.searchFlows(currentQuery)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                self?.flows = fetched
            }
        }
    }

    func quickReplay(_ flow: CapturedFlow) {
        isReplayingFlowId = flow.id
        Task {
            do {
                let draft = ReplayRequestDraft(from: flow)
                let replayed = try await ReplayService.shared.execute(draft: draft, saveToHistory: true)
                isReplayingFlowId = nil
                if let code = replayed.statusCode {
                    showToast("重放完成 · HTTP \(code) (\(replayed.formattedDuration))")
                } else {
                    showToast("重放失败：\(replayed.errorMessage ?? "网络错误")")
                }
                reload()
            } catch {
                isReplayingFlowId = nil
                showToast(error.localizedDescription)
            }
        }
    }

    func deleteFlow(_ flow: CapturedFlow) {
        CaptureDatabase.shared.deleteFlow(id: flow.id)
        flows.removeAll { $0.id == flow.id }
    }

    func seedSampleData() {
        _ = SampleTrafficService.seedSampleSession()
        reload()
        showToast("已生成 5 条示例抓包记录")
    }

    func sendLiveTestRequest() {
        Task {
            let draft = ReplayRequestDraft(
                method: "GET",
                url: "https://httpbin.org/get?source=pulse&ts=\(Int(Date().timeIntervalSince1970))",
                headers: [
                    HTTPHeaderField(name: "Accept", value: "application/json"),
                    HTTPHeaderField(name: "X-Pulse-Test", value: "1")
                ]
            )
            let result = try? await ReplayService.shared.execute(draft: draft, saveToHistory: true)
            reload()
            if let code = result?.statusCode {
                showToast("测试请求成功 · HTTP \(code)")
            } else {
                showToast("测试请求失败，请检查网络连接")
            }
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if self.toastMessage == message {
                self.toastMessage = nil
            }
        }
    }

    private func registerDarwinObserver() {
        guard !darwinRegistered else { return }
        darwinRegistered = true
        let ptr = Unmanaged.passUnretained(self).toOpaque()
        let callback: CFNotificationCallback = { _, observer, _, _, _ in
            guard let observer else { return }
            let vm = Unmanaged<CaptureViewModel>.fromOpaque(observer).takeUnretainedValue()
            Task { @MainActor in
                vm.reload()
            }
        }
        DarwinNotifier.observe(AppConfig.flowDidUpdateNotification, observer: ptr, callback: callback)
        DarwinNotifier.observe(AppConfig.tunnelStatusNotification, observer: ptr, callback: callback)
    }
}

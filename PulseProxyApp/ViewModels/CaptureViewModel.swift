import Combine
import Foundation

@MainActor
final class CaptureViewModel: ObservableObject {
    @Published var flows: [CapturedFlow] = []
    @Published var stats: (total: Int, decrypted: Int, errors: Int) = (0, 0, 0)
    @Published var query = FlowSearchQuery(limit: 1000)
    @Published var isShowingFilterSheet = false
    @Published var isReplayingFlowId: String?
    @Published var toastMessage: String?
    @Published var caTrustStatus: CATrustStatus = .notGenerated

    private var refreshTask: Task<Void, Never>?
    private var flowObserver: NSObjectProtocol?

    init() {
        flowObserver = NotificationCenter.default.addObserver(
            forName: .pulseFlowDidUpdate,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reload()
            }
        }
        reload()
        refreshCATrustStatus()
    }

    deinit {
        if let flowObserver {
            NotificationCenter.default.removeObserver(flowObserver)
        }
    }

    func refreshCATrustStatus() {
        Task.detached(priority: .utility) {
            let status = CertificateAuthority.shared.evaluateSystemTrust()
            await MainActor.run { [weak self] in
                self?.caTrustStatus = status
            }
        }
    }

    func reload() {
        var currentQuery = query
        let sessionId = VPNManager.shared.displaySessionId
        currentQuery.sessionId = sessionId

        refreshTask?.cancel()
        refreshTask = Task.detached(priority: .userInitiated) { [currentQuery] in
            let fetched = CaptureDatabase.shared.searchFlows(currentQuery, includePayloads: false)
            let counts = sessionId.map { CaptureDatabase.shared.sessionStats(sessionId: $0) }
                ?? (fetched.count,
                    fetched.filter(\.isDecrypted).count,
                    fetched.filter { ($0.statusCode ?? 0) >= 400 }.count)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                if self.flows != fetched {
                    self.flows = fetched
                }
                if self.stats != counts {
                    self.stats = counts
                }
            }
        }
    }

    func quickReplay(_ flow: CapturedFlow) {
        isReplayingFlowId = flow.id
        Task {
            do {
                let fullFlow = CaptureDatabase.shared.fetchFlow(id: flow.id) ?? flow
                let draft = ReplayRequestDraft(from: fullFlow)
                let replayed = try await ReplayService.shared.execute(
                    draft: draft,
                    saveToHistory: true,
                    targetSessionId: VPNManager.shared.activeSessionId
                )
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
        let sid = SampleTrafficService.seedSampleSession(into: VPNManager.shared.activeSessionId)
        VPNManager.shared.showSession(sid)
        reload()
        showToast("已生成 5 条示例抓包记录")
    }

    /// Fires a real HTTPS request through the system proxy (`URLSessionConfiguration.default`)
    /// so the user can verify end-to-end VPN + local MITM interception with one tap.
    func sendProxySelfTestRequest() {
        Task {
            guard let url = URL(string: "https://httpbin.org/get?hound_probe=\(Int(Date().timeIntervalSince1970))") else { return }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("HoundSelfTest/1.0", forHTTPHeaderField: "User-Agent")

            let config = URLSessionConfiguration.default
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            let session = URLSession(configuration: config)
            defer { session.finishTasksAndInvalidate() }

            do {
                let (_, response) = try await session.data(for: req)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                reload()
                showToast("探测请求返回 HTTP \(code)")
            } catch {
                reload()
                showToast("探测失败：\(error.localizedDescription)")
            }
        }
    }

    func sendLiveTestRequest() {
        Task {
            let draft = ReplayRequestDraft(
                method: "GET",
                url: "https://httpbin.org/get?source=hound&ts=\(Int(Date().timeIntervalSince1970))",
                headers: [
                    HTTPHeaderField(name: "Accept", value: "application/json"),
                    HTTPHeaderField(name: "X-Hound-Test", value: "1")
                ]
            )
            let result = try? await ReplayService.shared.execute(
                draft: draft,
                saveToHistory: true,
                targetSessionId: VPNManager.shared.activeSessionId ?? VPNManager.shared.displaySessionId
            )
            if let result, VPNManager.shared.displaySessionId != result.sessionId {
                VPNManager.shared.showSession(result.sessionId)
            }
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
}

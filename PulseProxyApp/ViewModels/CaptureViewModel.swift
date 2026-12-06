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
    private var syncLoopTask: Task<Void, Never>?
    private var lastSyncedSeq: Int64 = 0
    private var activeTunnelSessionId: String?
    private var darwinRegistered = false

    init() {
        registerDarwinObserver()
        reload()
        refreshCATrustStatus()
        updateSyncLoop(isRunning: VPNManager.shared.isRunning)
    }

    deinit {
        syncLoopTask?.cancel()
        let ptr = Unmanaged.passUnretained(self).toOpaque()
        DarwinNotifier.removeObserver(ptr)
    }

    func updateSyncLoop(isRunning: Bool) {
        if isRunning {
            guard syncLoopTask == nil else { return }
            lastSyncedSeq = 0
            syncLoopTask = Task { [weak self] in
                while !Task.isCancelled {
                    await self?.syncFromTunnelNow()
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                }
            }
        } else {
            syncLoopTask?.cancel()
            syncLoopTask = nil
            activeTunnelSessionId = nil
            lastSyncedSeq = 0
            reload()
        }
    }

    /// Pulls live diagnostics and any newly captured flows from the running PacketTunnelExtension
    /// over XPC (guarantees live capture even if App Group container isn't shared).
    func syncFromTunnelNow() async {
        guard VPNManager.shared.isRunning else { return }
        guard let response = await VPNManager.shared.syncWithTunnel(sinceSeq: lastSyncedSeq) else {
            reload()
            return
        }

        if !response.diagnostics.sessionId.isEmpty {
            if activeTunnelSessionId != response.diagnostics.sessionId {
                activeTunnelSessionId = response.diagnostics.sessionId
                // If session changed, ensure local DB has this session record
                _ = CaptureDatabase.shared.ensureSessionExists(id: response.diagnostics.sessionId)
            }
        }

        if response.latestSeq > lastSyncedSeq {
            lastSyncedSeq = response.latestSeq
        }

        if !response.flows.isEmpty {
            let incoming = response.flows
            await Task.detached(priority: .userInitiated) {
                for flow in incoming {
                    CaptureDatabase.shared.upsertFlow(flow)
                }
            }.value
        }

        reload()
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
        // Focus on the active tunnel session only when we have verified its sessionId
        if VPNManager.shared.isRunning, let sessionId = activeTunnelSessionId {
            currentQuery.sessionId = sessionId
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
                let replayed = try await ReplayService.shared.execute(
                    draft: draft,
                    saveToHistory: true,
                    targetSessionId: activeTunnelSessionId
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
        _ = SampleTrafficService.seedSampleSession()
        reload()
        showToast("已生成 5 条示例抓包记录")
    }

    /// Fires a real HTTP/HTTPS request through the system proxy (`URLSessionConfiguration.default`)
    /// so the user can verify end-to-end VPN tunnel interception with one tap.
    func sendProxySelfTestRequest() {
        Task {
            guard let url = URL(string: "https://httpbin.org/get?pulse_probe=\(Int(Date().timeIntervalSince1970))") else { return }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("PulseSelfTest/1.0", forHTTPHeaderField: "User-Agent")

            let config = URLSessionConfiguration.default
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            let session = URLSession(configuration: config)
            defer { session.finishTasksAndInvalidate() }

            do {
                let (_, response) = try await session.data(for: req)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                await syncFromTunnelNow()
                showToast("探测请求返回 HTTP \(code)")
            } catch {
                await syncFromTunnelNow()
                showToast("探测失败：\(error.localizedDescription)")
            }
        }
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
            let result = try? await ReplayService.shared.execute(
                draft: draft,
                saveToHistory: true,
                targetSessionId: activeTunnelSessionId
            )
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
                await vm.syncFromTunnelNow()
            }
        }
        DarwinNotifier.observe(AppConfig.flowDidUpdateNotification, observer: ptr, callback: callback)
        DarwinNotifier.observe(AppConfig.tunnelStatusNotification, observer: ptr, callback: callback)
    }
}

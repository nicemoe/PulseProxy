import CFNetwork
import Combine
import Foundation
import NetworkExtension

@MainActor
final class VPNManager: ObservableObject {
    static let shared = VPNManager()

    @Published private(set) var status: NEVPNStatus = .disconnected
    @Published private(set) var connectedDate: Date?
    @Published private(set) var diagnostics: TunnelDiagnostics?
    @Published private(set) var systemProxySummary: String = ""
    @Published private(set) var activeProxyPort: UInt16 = AppConfig.proxyPort
    @Published private(set) var lastSyncError: String?
    @Published var lastError: String?

    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?

    var isRunning: Bool {
        status == .connected
    }

    var isTransitioning: Bool {
        status == .connecting || status == .disconnecting || status == .reasserting
    }

    var statusLabel: String {
        switch status {
        case .connected: return "正在抓包"
        case .connecting: return "正在启动…"
        case .disconnecting: return "正在停止…"
        case .reasserting: return "重新连接中…"
        case .invalid: return "未配置 VPN"
        case .disconnected: return "未开启"
        @unknown default: return "未知状态"
        }
    }

    init() {
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let connection = notification.object as? NEVPNConnection else { return }
            Task { @MainActor in
                if let current = self.manager?.connection, current !== connection {
                    return
                }
                self.status = connection.status
                self.connectedDate = connection.connectedDate
                self.refreshSystemProxySummary()
                if self.manager == nil {
                    await self.loadOrCreateManager()
                }
                if connection.status != .connected {
                    self.diagnostics = nil
                    self.lastSyncError = nil
                }
            }
        }
        Task { await loadOrCreateManager() }
    }

    deinit {
        if let statusObserver {
            NotificationCenter.default.removeObserver(statusObserver)
        }
    }

    func loadOrCreateManager() async {
        do {
            let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            if let existing = managers.first {
                self.manager = existing
                self.status = existing.connection.status
                self.connectedDate = existing.connection.connectedDate
                self.refreshSystemProxySummary()
            }
        } catch {
            // Unavailable in Simulator; handled gracefully when user taps Start.
        }
    }

    func toggle() async {
        if isRunning || status == .connecting {
            stop()
        } else {
            await start()
        }
    }

    func start() async {
        lastError = nil
        lastSyncError = nil
        do {
            _ = try CertificateAuthority.shared.ensureRootCA()

            let tunnelManager = try await ensureConfiguredManager()
            if let proto = tunnelManager.protocolConfiguration as? NETunnelProviderProtocol {
                proto.providerBundleIdentifier = AppConfig.tunnelBundleIdentifier
                proto.serverAddress = "127.0.0.1"
                proto.providerConfiguration = buildProviderConfiguration()
                tunnelManager.protocolConfiguration = proto
            }
            tunnelManager.isEnabled = true
            try await tunnelManager.saveToPreferences()
            try await tunnelManager.loadFromPreferences()

            try tunnelManager.connection.startVPNTunnel()
            self.status = tunnelManager.connection.status
            self.connectedDate = tunnelManager.connection.connectedDate
            self.refreshSystemProxySummary()
        } catch {
            #if targetEnvironment(simulator)
            lastError = "iOS 模拟器不支持启动 NetworkExtension 抓包通道，请在真机运行，或使用下方「生成示例流量 / 发送测试请求」体验界面、搜索与重放功能。"
            #else
            lastError = "无法启动抓包隧道：\(error.localizedDescription)"
            #endif
        }
    }

    func stop() {
        lastError = nil
        lastSyncError = nil
        manager?.connection.stopVPNTunnel()
        status = manager?.connection.status ?? .disconnected
        diagnostics = nil
        refreshSystemProxySummary()
    }

    // MARK: - System Proxy Inspection

    func refreshSystemProxySummary() {
        guard let raw = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else {
            systemProxySummary = "系统代理: 未知"
            return
        }
        let httpOn = (raw[kCFNetworkProxiesHTTPEnable as String] as? Int) == 1
        let httpsOn = (raw["HTTPSEnable"] as? Int) == 1
        let host = (raw[kCFNetworkProxiesHTTPProxy as String] as? String)
            ?? (raw["HTTPSProxy"] as? String)
        let port = (raw[kCFNetworkProxiesHTTPPort as String] as? Int)
            ?? (raw["HTTPSPort"] as? Int)

        if (httpOn || httpsOn), let host, let port {
            if host == "127.0.0.1", let u16 = UInt16(exactly: port) {
                activeProxyPort = u16
            }
            systemProxySummary = "系统代理: \(host):\(port)"
        } else if let scoped = raw["__SCOPED__"] as? [String: Any],
                  let utunEntry = scoped.first(where: { $0.key.hasPrefix("utun") })?.value as? [String: Any],
                  let uHost = (utunEntry["HTTPProxy"] as? String) ?? (utunEntry["HTTPSProxy"] as? String),
                  let uPort = (utunEntry["HTTPPort"] as? Int) ?? (utunEntry["HTTPSPort"] as? Int) {
            if uHost == "127.0.0.1", let u16 = UInt16(exactly: uPort) {
                activeProxyPort = u16
            }
            systemProxySummary = "隧道代理: \(uHost):\(uPort)"
        } else {
            systemProxySummary = "系统代理: 未生效"
        }
    }

    // MARK: - Direct Loopback HTTP Sync (Primary) + XPC Fallback

    func syncWithTunnel(sinceSeq: Int64) async -> TunnelIPCResponse? {
        guard isRunning else { return nil }
        refreshSystemProxySummary()

        // 1. Primary: Direct loopback HTTP call to MITMProxyServer (`127.0.0.1:<port>/__pulse__/sync`)
        let syncPort = activeProxyPort
        if let url = URL(string: "http://127.0.0.1:\(syncPort)/__pulse__/sync?since=\(sinceSeq)") {
            let config = URLSessionConfiguration.ephemeral
            config.connectionProxyDictionary = [:]
            config.timeoutIntervalForRequest = 2.5
            config.timeoutIntervalForResource = 3.0
            let session = URLSession(configuration: config)
            defer { session.finishTasksAndInvalidate() }

            do {
                let (data, response) = try await session.data(from: url)
                if let http = response as? HTTPURLResponse, http.statusCode == 200,
                   let decoded = try? JSONDecoder().decode(TunnelIPCResponse.self, from: data) {
                    self.diagnostics = decoded.diagnostics
                    self.lastSyncError = nil
                    return decoded
                } else {
                    let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                    self.lastSyncError = "本地代理响应异常 (HTTP \(code))"
                }
            } catch {
                self.lastSyncError = "无法连接 127.0.0.1:\(syncPort) (\(error.localizedDescription))"
            }
        }

        // 2. Fallback: NETunnelProviderSession XPC message
        if let session = manager?.connection as? NETunnelProviderSession,
           let payload = try? JSONEncoder().encode(TunnelIPCRequest(action: .sync, sinceSeq: sinceSeq)) {
            let responseData: Data? = await withCheckedContinuation { continuation in
                do {
                    try session.sendProviderMessage(payload) { data in
                        continuation.resume(returning: data)
                    }
                } catch {
                    continuation.resume(returning: nil)
                }
            }
            if let responseData,
               let decoded = try? JSONDecoder().decode(TunnelIPCResponse.self, from: responseData) {
                self.diagnostics = decoded.diagnostics
                self.lastSyncError = nil
                return decoded
            }
        }

        return nil
    }

    func pushSettingsToTunnel(_ settings: ProxySettings) {
        guard isRunning else { return }

        // Direct loopback HTTP push
        if let url = URL(string: "http://127.0.0.1:\(activeProxyPort)/__pulse__/settings"),
           let body = try? JSONEncoder().encode(settings) {
            Task.detached {
                let config = URLSessionConfiguration.ephemeral
                config.connectionProxyDictionary = [:]
                config.timeoutIntervalForRequest = 2.0
                let session = URLSession(configuration: config)
                defer { session.finishTasksAndInvalidate() }
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.httpBody = body
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                _ = try? await session.data(for: req)
            }
        }

        // Also send over XPC if available
        if let session = manager?.connection as? NETunnelProviderSession,
           let payload = try? JSONEncoder().encode(TunnelIPCRequest(action: .updateSettings, settings: settings)) {
            try? session.sendProviderMessage(payload, responseHandler: nil)
        }
    }

    private func buildProviderConfiguration() -> [String: Any] {
        var config = CertificateAuthority.shared.exportSharedMaterials()
        if let settingsData = try? JSONEncoder().encode(ProxySettings.load()) {
            config["pulse_proxy_settings"] = settingsData
        }
        return config
    }

    private func ensureConfiguredManager() async throws -> NETunnelProviderManager {
        if let existing = manager {
            return existing
        }
        let managers = try await NETunnelProviderManager.loadAllFromPreferences()
        if let first = managers.first {
            self.manager = first
            return first
        }

        let newManager = NETunnelProviderManager()
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = AppConfig.tunnelBundleIdentifier
        proto.serverAddress = "127.0.0.1"
        proto.disconnectOnSleep = false
        proto.providerConfiguration = buildProviderConfiguration()

        newManager.protocolConfiguration = proto
        newManager.localizedDescription = "\(AppConfig.appName) 本地抓包代理"
        newManager.isEnabled = true

        try await newManager.saveToPreferences()
        try await newManager.loadFromPreferences()
        self.manager = newManager
        return newManager
    }
}

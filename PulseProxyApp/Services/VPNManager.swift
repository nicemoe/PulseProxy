import Combine
import Foundation
import NetworkExtension

@MainActor
final class VPNManager: ObservableObject {
    static let shared = VPNManager()

    @Published private(set) var status: NEVPNStatus = .disconnected
    @Published private(set) var connectedDate: Date?
    @Published private(set) var diagnostics: TunnelDiagnostics?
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
                self.status = connection.status
                self.connectedDate = connection.connectedDate
                if self.manager == nil {
                    await self.loadOrCreateManager()
                }
                if connection.status != .connected {
                    self.diagnostics = nil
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
        do {
            _ = try CertificateAuthority.shared.ensureRootCA()

            let tunnelManager = try await ensureConfiguredManager()
            if let proto = tunnelManager.protocolConfiguration as? NETunnelProviderProtocol {
                proto.providerBundleIdentifier = AppConfig.tunnelBundleIdentifier
                proto.serverAddress = "10.8.0.1"
                proto.providerConfiguration = buildProviderConfiguration()
                tunnelManager.protocolConfiguration = proto
            }
            tunnelManager.isEnabled = true
            try await tunnelManager.saveToPreferences()
            try await tunnelManager.loadFromPreferences()

            try tunnelManager.connection.startVPNTunnel()
            self.status = tunnelManager.connection.status
            self.connectedDate = tunnelManager.connection.connectedDate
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
        manager?.connection.stopVPNTunnel()
        status = manager?.connection.status ?? .disconnected
        diagnostics = nil
    }

    // MARK: - XPC Sync with Running PacketTunnelExtension

    func syncWithTunnel(sinceSeq: Int64) async -> TunnelIPCResponse? {
        guard isRunning,
              let session = manager?.connection as? NETunnelProviderSession else {
            return nil
        }

        let request = TunnelIPCRequest(action: .sync, sinceSeq: sinceSeq)
        guard let payload = try? JSONEncoder().encode(request) else { return nil }

        let responseData: Data? = await withCheckedContinuation { continuation in
            do {
                try session.sendProviderMessage(payload) { data in
                    continuation.resume(returning: data)
                }
            } catch {
                continuation.resume(returning: nil)
            }
        }

        guard let responseData,
              let decoded = try? JSONDecoder().decode(TunnelIPCResponse.self, from: responseData) else {
            return nil
        }

        self.diagnostics = decoded.diagnostics
        return decoded
    }

    func pushSettingsToTunnel(_ settings: ProxySettings) {
        guard isRunning,
              let session = manager?.connection as? NETunnelProviderSession else {
            return
        }
        let request = TunnelIPCRequest(action: .updateSettings, settings: settings)
        guard let payload = try? JSONEncoder().encode(request) else { return }
        try? session.sendProviderMessage(payload, responseHandler: nil)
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
        proto.serverAddress = "10.8.0.1"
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

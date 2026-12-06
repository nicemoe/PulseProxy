import Combine
import Foundation
import NetworkExtension

@MainActor
final class VPNManager: ObservableObject {
    static let shared = VPNManager()

    @Published private(set) var status: NEVPNStatus = .disconnected
    @Published private(set) var connectedDate: Date?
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
            // In iOS Simulator, NetworkExtension preferences are unavailable — fail silently here
            // and only surface a friendly message if the user taps Start.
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
            // Ensure Root CA is generated before starting tunnel
            _ = try CertificateAuthority.shared.ensureRootCA()

            let tunnelManager = try await ensureConfiguredManager()
            // Sync latest CA materials & tunnel bundle identifier before starting
            if let proto = tunnelManager.protocolConfiguration as? NETunnelProviderProtocol {
                proto.providerBundleIdentifier = AppConfig.tunnelBundleIdentifier
                proto.serverAddress = "10.8.0.1"
                proto.providerConfiguration = CertificateAuthority.shared.exportSharedMaterials()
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
        proto.providerConfiguration = CertificateAuthority.shared.exportSharedMaterials()

        newManager.protocolConfiguration = proto
        newManager.localizedDescription = "\(AppConfig.appName) 本地抓包代理"
        newManager.isEnabled = true

        try await newManager.saveToPreferences()
        try await newManager.loadFromPreferences()
        self.manager = newManager
        return newManager
    }
}

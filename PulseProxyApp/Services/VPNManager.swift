import CFNetwork
import Combine
import Foundation
import NetworkExtension
import UIKit

/// Coordinates the Main App's in-process `MITMProxyServer`, `BackgroundKeepAlive`,
/// and the lightweight `PacketTunnelProvider` (`NEProxySettings` redirector) —
/// matching the proven `wanghongenpin/proxypin` iOS architecture.
@MainActor
final class VPNManager: ObservableObject {
    static let shared = VPNManager()

    @Published private(set) var status: NEVPNStatus = .disconnected
    @Published private(set) var isStarting: Bool = false
    @Published private(set) var connectedDate: Date?
    @Published private(set) var diagnostics: TunnelDiagnostics?
    @Published private(set) var systemProxySummary: String = ""
    @Published private(set) var activeProxyPort: UInt16 = AppConfig.proxyPort
    @Published private(set) var activeSessionId: String?
    /// Session shown on the home screen: the running one, or the last one after stopping.
    /// Starting a capture creates a new session, so the home list and counters start empty.
    @Published private(set) var displaySessionId: String?
    @Published private(set) var lastSyncError: String?
    /// Extension was stripped by the signer: proxy runs in-app and the user points
    /// Wi-Fi's manual HTTP proxy at 127.0.0.1:<port> instead of using the VPN.
    @Published private(set) var manualProxyMode = false
    @Published var lastError: String?

    private var manager: NETunnelProviderManager?
    private var proxyServer: MITMProxyServer?
    private var recorder: FlowRecorder?
    private var statusObserver: NSObjectProtocol?
    private var diagObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?
    /// True once our tunnel has actually reached connecting/connected in this run.
    private var tunnelWasActive = false

    var isRunning: Bool {
        status == .connected || manualProxyMode
    }

    var isTransitioning: Bool {
        isStarting || status == .connecting || status == .disconnecting || status == .reasserting
    }

    var statusLabel: String {
        if isStarting { return "正在启动…" }
        if manualProxyMode { return "正在抓包" }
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
                switch connection.status {
                case .connecting, .connected, .reasserting:
                    self.tunnelWasActive = true
                case .disconnected, .invalid:
                    // Ignore transient `.disconnected` events emitted while we are starting
                    // (saveToPreferences / stale tunnel stop), otherwise the freshly started
                    // proxy gets killed and the tunnel then points the system at a dead port.
                    if self.tunnelWasActive && !self.isStarting {
                        self.tunnelWasActive = false
                        self.teardownLocalProxy()
                    }
                default:
                    break
                }
            }
        }

        diagObserver = NotificationCenter.default.addObserver(
            forName: .pulseDiagnosticsDidUpdate,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let diag = notification.object as? TunnelDiagnostics else { return }
            Task { @MainActor in
                // Only publish diagnostics when fields rendered in UI actually change,
                // avoiding dozens of full SwiftUI list re-renders per second during live capture.
                if self?.diagnostics?.lastError != diag.lastError
                    || self?.diagnostics?.proxyListening != diag.proxyListening
                    || self?.diagnostics?.proxyPort != diag.proxyPort {
                    self?.diagnostics = diag
                }
                if self?.lastSyncError != nil {
                    self?.lastSyncError = nil
                }
            }
        }

        Task { await loadOrCreateManager() }

        // If the app is killed, the in-app proxy dies; stop the tunnel so the system
        // is never left pointing at a dead 127.0.0.1 proxy (which looks like "no network").
        terminateObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.manager?.connection.stopVPNTunnel()
            }
        }
    }

    deinit {
        if let statusObserver {
            NotificationCenter.default.removeObserver(statusObserver)
        }
        if let diagObserver {
            NotificationCenter.default.removeObserver(diagObserver)
        }
        if let terminateObserver {
            NotificationCenter.default.removeObserver(terminateObserver)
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
                // App relaunched while a tunnel from a previous process is still up, but our
                // in-app proxy is gone -> every request would hit a dead port. Shut it down.
                let st = existing.connection.status
                if (st == .connected || st == .connecting || st == .reasserting) && self.proxyServer == nil && !self.isStarting {
                    existing.connection.stopVPNTunnel()
                }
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
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }

        lastError = nil
        lastSyncError = nil
        do {
            _ = try CertificateAuthority.shared.ensureRootCA()

            #if !targetEnvironment(simulator)
            if !AppConfig.hasPacketTunnelExtension {
                // Signed without the PacketTunnel extension: run the proxy in-app only.
                let boundPort = try await startLocalProxyIfNeeded()
                self.activeProxyPort = boundPort
                BackgroundKeepAlive.shared.start()
                self.manualProxyMode = true
                self.connectedDate = Date()
                return
            }
            #endif

            // Stop any stale VPN tunnel from a previous build before binding our local proxy
            if let existing = manager, existing.connection.status == .connected, proxyServer == nil {
                existing.connection.stopVPNTunnel()
                try? await Task.sleep(nanoseconds: 300_000_000)
            }

            // 1. Start local MITM proxy server IN-PROCESS on 127.0.0.1
            let boundPort = try await startLocalProxyIfNeeded()
            self.activeProxyPort = boundPort

            // 2. Keep Main App alive in background while user switches to Safari / other apps
            BackgroundKeepAlive.shared.start()

            // 3. Start lightweight PacketTunnelProvider pointing system NEProxySettings to 127.0.0.1:<boundPort>
            let tunnelManager = try await ensureConfiguredManager(proxyPort: boundPort)
            if let proto = tunnelManager.protocolConfiguration as? NETunnelProviderProtocol {
                proto.providerBundleIdentifier = AppConfig.tunnelBundleIdentifier
                proto.serverAddress = "127.0.0.1"
                proto.providerConfiguration = ["proxyPort": Int(boundPort)]
                tunnelManager.protocolConfiguration = proto
            }
            tunnelManager.localizedDescription = "\(AppConfig.appName) 本地抓包代理"
            tunnelManager.isEnabled = true
            try await tunnelManager.saveToPreferences()
            try await tunnelManager.loadFromPreferences()

            try tunnelManager.connection.startVPNTunnel()
            self.status = tunnelManager.connection.status
            self.connectedDate = tunnelManager.connection.connectedDate
            self.refreshSystemProxySummary()
        } catch {
            teardownLocalProxy()
            #if targetEnvironment(simulator)
            lastError = "iOS 模拟器不支持启动 NetworkExtension 抓包通道，请在真机运行，或使用下方「生成示例流量 / 发送测试请求」体验界面、搜索与重放功能。"
            #else
            lastError = "无法启动抓包：\(error.localizedDescription)"
            #endif
        }
    }

    func stop() {
        lastError = nil
        lastSyncError = nil
        if manualProxyMode {
            teardownLocalProxy()
            connectedDate = nil
            return
        }
        manager?.connection.stopVPNTunnel()
        status = manager?.connection.status ?? .disconnected
        teardownLocalProxy()
        refreshSystemProxySummary()
    }

    func pushSettingsToTunnel(_ settings: ProxySettings) {
        recorder?.updateSettings(settings)
    }

    func showSession(_ sessionId: String) {
        displaySessionId = sessionId
    }

    // MARK: - Local In-Process Proxy Lifecycle

    private func startLocalProxyIfNeeded() async throws -> UInt16 {
        if let existing = proxyServer, let diag = recorder?.currentDiagnostics(), diag.proxyListening {
            return diag.proxyPort
        }

        teardownLocalProxy()

        let session = CaptureDatabase.shared.createSession()
        self.activeSessionId = session.id
        self.displaySessionId = session.id

        var settings = ProxySettings.load()
        settings.activeSessionId = session.id
        settings.save()

        let flowRecorder = FlowRecorder(sessionId: session.id, initialSettings: settings)
        let server = MITMProxyServer(preferredPort: AppConfig.proxyPort, recorder: flowRecorder)
        self.recorder = flowRecorder
        self.proxyServer = server

        let boundPort: UInt16 = try await withCheckedThrowingContinuation { continuation in
            server.start { result in
                continuation.resume(with: result)
            }
        }

        self.diagnostics = flowRecorder.currentDiagnostics()
        return boundPort
    }

    private func teardownLocalProxy() {
        manualProxyMode = false
        proxyServer?.stop()
        proxyServer = nil
        recorder = nil
        BackgroundKeepAlive.shared.stop()

        if let sid = activeSessionId {
            CaptureDatabase.shared.endSession(id: sid)
            activeSessionId = nil
        }

        var settings = ProxySettings.load()
        settings.activeSessionId = nil
        settings.save()

        diagnostics = nil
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
            systemProxySummary = "系统代理: \(host):\(port)"
        } else if let scoped = raw["__SCOPED__"] as? [String: Any],
                  let utunEntry = scoped.first(where: { $0.key.hasPrefix("utun") })?.value as? [String: Any],
                  let uHost = (utunEntry["HTTPProxy"] as? String) ?? (utunEntry["HTTPSProxy"] as? String),
                  let uPort = (utunEntry["HTTPPort"] as? Int) ?? (utunEntry["HTTPSPort"] as? Int) {
            systemProxySummary = "隧道代理: \(uHost):\(uPort)"
        } else {
            systemProxySummary = "系统代理: 未生效"
        }
    }

    private func ensureConfiguredManager(proxyPort: UInt16) async throws -> NETunnelProviderManager {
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
        proto.providerConfiguration = ["proxyPort": Int(proxyPort)]

        newManager.protocolConfiguration = proto
        newManager.localizedDescription = "\(AppConfig.appName) 本地抓包代理"
        newManager.isEnabled = true

        try await newManager.saveToPreferences()
        try await newManager.loadFromPreferences()
        self.manager = newManager
        return newManager
    }
}

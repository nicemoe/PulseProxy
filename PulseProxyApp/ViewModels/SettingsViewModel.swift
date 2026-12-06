import Combine
import Foundation

@MainActor
final class SettingsViewModel: ObservableObject {
    @Published var settings: ProxySettings
    @Published var caInfo: RootCAInfo?
    @Published var trustStatus: CATrustStatus = .notGenerated
    @Published var isCheckingTrust: Bool = false
    @Published var sessionCount: Int = 0
    @Published var flowCount: Int = 0
    @Published var dbSizeBytes: Int64 = 0
    @Published var statusAlert: String?

    init() {
        self.settings = ProxySettings.load()
        refresh()
    }

    func refresh() {
        settings = ProxySettings.load()
        caInfo = CertificateAuthority.shared.rootCAInfo()
        checkTrustStatus()
        let stats = CaptureDatabase.shared.fetchStats()
        sessionCount = stats.sessionCount
        flowCount = stats.flowCount
        dbSizeBytes = stats.dbSizeBytes
    }

    func checkTrustStatus() {
        isCheckingTrust = true
        Task.detached(priority: .userInitiated) {
            let result = CertificateAuthority.shared.evaluateSystemTrust()
            await MainActor.run { [weak self] in
                self?.trustStatus = result
                self?.isCheckingTrust = false
            }
        }
    }

    func saveSettings() {
        settings.save()
        VPNManager.shared.pushSettingsToTunnel(settings)
    }

    func ensureRootCA() {
        do {
            _ = try CertificateAuthority.shared.ensureRootCA()
            caInfo = CertificateAuthority.shared.rootCAInfo()
            checkTrustStatus()
        } catch {
            statusAlert = error.localizedDescription
        }
    }

    func regenerateRootCA() {
        do {
            _ = try CertificateAuthority.shared.regenerateRootCA()
            caInfo = CertificateAuthority.shared.rootCAInfo()
            checkTrustStatus()
            statusAlert = "已重新生成本地根证书，请重新安装描述文件并在系统设置中开启完全信任。"
        } catch {
            statusAlert = error.localizedDescription
        }
    }

    func addBypassHost(_ host: String) {
        let cleaned = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty, !settings.bypassHosts.contains(cleaned) else { return }
        settings.bypassHosts.append(cleaned)
        settings.save()
    }

    func removeBypassHosts(at offsets: IndexSet) {
        settings.bypassHosts.remove(atOffsets: offsets)
        settings.save()
    }

    func clearAllHistory() {
        CaptureDatabase.shared.deleteAllData()
        refresh()
        NotificationCenter.default.post(name: .pulseFlowDidUpdate, object: nil)
    }

    var formattedDBSize: String {
        ByteCountFormatter.string(fromByteCount: dbSizeBytes, countStyle: .file)
    }
}

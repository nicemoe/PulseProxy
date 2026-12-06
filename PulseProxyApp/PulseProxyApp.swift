import SwiftUI

@main
struct PulseProxyApp: App {
    @StateObject private var vpnManager = VPNManager.shared

    init() {
        // Ensure Root CA is initialized on first launch so HTTPS setup is instant
        _ = try? CertificateAuthority.shared.ensureRootCA()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vpnManager)
                .tint(PulseTheme.accent)
        }
    }
}

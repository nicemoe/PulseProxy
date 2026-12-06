import Darwin
import SwiftUI

@main
struct PulseProxyApp: App {
    @StateObject private var vpnManager = VPNManager.shared

    init() {
        // iOS apps start with a soft limit of ~256 file descriptors. A busy MITM proxy uses
        // several sockets per HTTPS connection, so raise it to avoid EMFILE ("Too many open files").
        var limit = rlimit()
        if getrlimit(RLIMIT_NOFILE, &limit) == 0 {
            let target = rlim_t(8192)
            limit.rlim_cur = limit.rlim_max == RLIM_INFINITY ? target : min(target, limit.rlim_max)
            _ = setrlimit(RLIMIT_NOFILE, &limit)
        }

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

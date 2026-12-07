import Darwin
import SwiftUI
import UIKit

@main
struct PulseProxyApp: App {
    @StateObject private var vpnManager = VPNManager.shared

    init() {
        // iOS apps start with a soft limit of ~256 file descriptors. A busy MITM proxy uses
        // several sockets per HTTPS connection, so raise it to avoid EMFILE ("Too many open files").
        var limit = rlimit()
        if getrlimit(RLIMIT_NOFILE, &limit) == 0 {
            limit.rlim_cur = min(rlim_t(8192), limit.rlim_max)
            _ = setrlimit(RLIMIT_NOFILE, &limit)
        }

        // Apply softer charcoal ink to navigation titles and Sky Blue tint to bar buttons
        let inkColor = UIColor(PulseTheme.ink)
        let navAppearance = UINavigationBar.appearance()
        navAppearance.largeTitleTextAttributes = [.foregroundColor: inkColor]
        navAppearance.titleTextAttributes = [.foregroundColor: inkColor]
        navAppearance.tintColor = UIColor(PulseTheme.accent)

        // Refine bottom tab bar typography (11.5pt is clearer for Chinese labels than iOS default 10pt)
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithDefaultBackground()
        tabAppearance.shadowColor = UIColor(PulseTheme.hairline)

        let normalAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 11.5, weight: .medium),
            .foregroundColor: UIColor(PulseTheme.inkSecondary)
        ]
        let selectedAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: UIColor(PulseTheme.accent)
        ]

        for itemAppearance in [
            tabAppearance.stackedLayoutAppearance,
            tabAppearance.inlineLayoutAppearance,
            tabAppearance.compactInlineLayoutAppearance
        ] {
            itemAppearance.normal.iconColor = UIColor(PulseTheme.inkSecondary)
            itemAppearance.normal.titleTextAttributes = normalAttrs
            itemAppearance.normal.titlePositionAdjustment = UIOffset(horizontal: 0, vertical: -1)

            itemAppearance.selected.iconColor = UIColor(PulseTheme.accent)
            itemAppearance.selected.titleTextAttributes = selectedAttrs
            itemAppearance.selected.titlePositionAdjustment = UIOffset(horizontal: 0, vertical: -1)
        }

        let tabBar = UITabBar.appearance()
        tabBar.standardAppearance = tabAppearance
        tabBar.scrollEdgeAppearance = tabAppearance

        // Ensure Root CA is initialized on first launch so HTTPS setup is instant
        _ = try? CertificateAuthority.shared.ensureRootCA()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vpnManager)
                .foregroundStyle(PulseTheme.ink)
                .tint(PulseTheme.accent)
        }
    }
}

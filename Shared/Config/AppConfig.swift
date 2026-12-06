import Foundation

/// Central configuration shared between the main app and the PacketTunnel Network Extension.
/// Bundle IDs and App Group ID are derived dynamically from `Bundle.main.bundleIdentifier`
/// so re-signing with a custom Bundle ID works automatically without editing source files.
public enum AppConfig {
    public static let appName = "Pulse"
    private static let tunnelSuffix = ".tunnel"

    public static var appBundleIdentifier: String {
        let current = Bundle.main.bundleIdentifier ?? "com.pulseproxy.app"
        if current.hasSuffix(tunnelSuffix) {
            return String(current.dropLast(tunnelSuffix.count))
        }
        return current
    }

    public static var tunnelBundleIdentifier: String {
        "\(appBundleIdentifier)\(tunnelSuffix)"
    }

    /// App Group used to share SQLite history DB, Root CA, and settings between App and Extension.
    public static var appGroupIdentifier: String {
        let derived = "group.\(appBundleIdentifier)"
        if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: derived) != nil {
            return derived
        }
        return "group.com.pulseproxy.app"
    }

    public static let caCommonName = "Pulse Local Root CA"
    public static let caOrganization = "Pulse Network Debugger"

    /// Local HTTP/HTTPS MITM proxy port inside NEPacketTunnelProvider.
    public static let proxyPort: UInt16 = 9090

    /// Local HTTP server port used by the main app to serve the `.mobileconfig` CA profile to Safari.
    public static let certServerPort: UInt16 = 8899

    /// Darwin notification posted whenever the tunnel records or updates a captured flow.
    public static let flowDidUpdateNotification = "com.pulseproxy.app.flowDidUpdate"
    public static let tunnelStatusNotification = "com.pulseproxy.app.tunnelStatusChanged"

    /// Shared container directory (falls back to Application Support in previews/unconfigured environments).
    public static var sharedContainerURL: URL {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
            return url
        }
        let fallback = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("PulseProxyShared", isDirectory: true)
        try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
    }

    public static var databaseURL: URL {
        sharedContainerURL.appendingPathComponent("pulse_captures.sqlite")
    }

    public static var caDirectoryURL: URL {
        let dir = sharedContainerURL.appendingPathComponent("Certificates", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupIdentifier) ?? .standard
    }
}

/// Lightweight cross-process notification helper between the PacketTunnelExtension and Main App.
public enum DarwinNotifier {
    public static func post(_ name: String) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(
            center,
            CFNotificationName(name as CFString),
            nil,
            nil,
            true
        )
    }

    public static func observe(_ name: String, observer: UnsafeRawPointer, callback: @escaping CFNotificationCallback) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(
            center,
            observer,
            callback,
            name as CFString,
            nil,
            .deliverImmediately
        )
    }

    public static func removeObserver(_ observer: UnsafeRawPointer, name: String? = nil) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        if let name {
            CFNotificationCenterRemoveObserver(center, observer, CFNotificationName(name as CFString), nil)
        } else {
            CFNotificationCenterRemoveEveryObserver(center, observer)
        }
    }
}

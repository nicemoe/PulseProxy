import Foundation

/// Proxy behavior settings persisted in the shared App Group UserDefaults so both
/// the Main App and PacketTunnelExtension observe the same configuration.
public struct ProxySettings: Codable, Equatable, Sendable {
    /// Whether to perform TLS MITM decryption using the user-trusted local Root CA.
    public var enableHTTPSDecryption: Bool

    /// Allow connecting to upstream servers with self-signed or expired TLS certs (useful for dev/staging).
    public var allowInsecureUpstreamTLS: Bool

    /// Maximum request/response body bytes stored in SQLite (proxy still streams full payload to client).
    public var maxStoredBodyBytes: Int

    /// Host patterns (supports leading wildcard `*.example.com`) that bypass HTTPS MITM and tunnel directly.
    /// Useful for system domains or apps enforcing strict SSL certificate pinning.
    public var bypassHosts: [String]

    /// Optional allow-list of domains to record; empty means record all domains.
    public var focusHosts: [String]

    /// Current active capture session ID shared with the extension.
    public var activeSessionId: String?

    public init(
        enableHTTPSDecryption: Bool = true,
        allowInsecureUpstreamTLS: Bool = false,
        maxStoredBodyBytes: Int = 1_048_576, // 1 MB
        bypassHosts: [String] = ProxySettings.defaultBypassHosts,
        focusHosts: [String] = [],
        activeSessionId: String? = nil
    ) {
        self.enableHTTPSDecryption = enableHTTPSDecryption
        self.allowInsecureUpstreamTLS = allowInsecureUpstreamTLS
        self.maxStoredBodyBytes = maxStoredBodyBytes
        self.bypassHosts = bypassHosts
        self.focusHosts = focusHosts
        self.activeSessionId = activeSessionId
    }

    public static let defaultBypassHosts: [String] = [
        "*.apple.com",
        "*.icloud.com",
        "*.mzstatic.com",
        "*.push.apple.com",
        "ocsp.digicert.com"
    ]

    public func shouldBypassMITM(host: String) -> Bool {
        guard enableHTTPSDecryption else { return true }
        let lower = host.lowercased()
        for pattern in bypassHosts {
            if Self.hostMatches(lower, pattern: pattern.lowercased()) {
                return true
            }
        }
        return false
    }

    public func shouldRecord(host: String) -> Bool {
        if focusHosts.isEmpty { return true }
        let lower = host.lowercased()
        return focusHosts.contains { Self.hostMatches(lower, pattern: $0.lowercased()) }
    }

    public static func hostMatches(_ host: String, pattern: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed == "*" { return true }
        if trimmed.hasPrefix("*.") {
            let suffix = String(trimmed.dropFirst(2))
            return host == suffix || host.hasSuffix(".\(suffix)")
        }
        return host == trimmed
    }

    // MARK: - Persistence

    private static let storageKey = "pulse.proxy.settings.v1"

    public static func load() -> ProxySettings {
        guard let data = AppConfig.sharedDefaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(ProxySettings.self, from: data) else {
            return ProxySettings()
        }
        return decoded
    }

    public func save() {
        if let data = try? JSONEncoder().encode(self) {
            AppConfig.sharedDefaults.set(data, forKey: Self.storageKey)
            AppConfig.sharedDefaults.synchronize()
        }
    }
}

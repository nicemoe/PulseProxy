import Foundation
import NetworkExtension

/// iOS `NEPacketTunnelProvider` that configures system-wide HTTP/HTTPS proxy settings
/// pointing to our local in-extension `MITMProxyServer` (`127.0.0.1:9090`).
///
/// Key details:
/// - `tunnelRemoteAddress` uses a private non-loopback address (`10.8.0.1`) so iOS never
///   adds a physical-interface route that interferes with `127.0.0.1` loopback connections.
/// - `ipv4Settings` has no default route (`includedRoutes = []`), so non-HTTP/UDP traffic
///   continues directly over the device's normal Wi-Fi/Cellular interface.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private var proxyServer: MITMProxyServer?
    private var activeSessionId: String?

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        // Hydrate CA materials passed via providerConfiguration if App Group container didn't share them
        if let proto = protocolConfiguration as? NETunnelProviderProtocol,
           let config = proto.providerConfiguration {
            CertificateAuthority.shared.importSharedMaterialsIfNeeded(from: config)
        }

        // Ensure Root CA exists before accepting HTTPS connections
        _ = try? CertificateAuthority.shared.ensureRootCA()

        // Create a fresh CaptureSession for this capture run
        var settings = ProxySettings.load()
        let session = CaptureDatabase.shared.createSession()
        settings.activeSessionId = session.id
        settings.save()
        self.activeSessionId = session.id

        // Start local HTTP/HTTPS MITM proxy server
        let server = MITMProxyServer(port: AppConfig.proxyPort, sessionId: session.id)
        do {
            try server.start()
            self.proxyServer = server
        } catch {
            CaptureDatabase.shared.endSession(id: session.id)
            completionHandler(error)
            return
        }

        // Use private non-loopback remote address so 127.0.0.1 loopback stays strictly on lo0
        let networkSettings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "10.8.0.1")
        networkSettings.mtu = 1500

        let ipv4 = NEIPv4Settings(addresses: ["10.8.0.2"], subnetMasks: ["255.255.255.0"])
        ipv4.includedRoutes = []
        networkSettings.ipv4Settings = ipv4

        let proxySettings = NEProxySettings()
        let localProxy = NEProxyServer(address: "127.0.0.1", port: Int(AppConfig.proxyPort))
        proxySettings.httpEnabled = true
        proxySettings.httpServer = localProxy
        proxySettings.httpsEnabled = true
        proxySettings.httpsServer = localProxy
        proxySettings.excludeSimpleHostnames = false
        proxySettings.matchDomains = [""]
        proxySettings.exceptionList = ["127.0.0.1", "localhost", "::1"]
        networkSettings.proxySettings = proxySettings

        setTunnelNetworkSettings(networkSettings) { [weak self] error in
            if let error {
                self?.proxyServer?.stop()
                self?.proxyServer = nil
                if let sessionId = self?.activeSessionId {
                    CaptureDatabase.shared.endSession(id: sessionId)
                }
                completionHandler(error)
                return
            }
            DarwinNotifier.post(AppConfig.tunnelStatusNotification)
            completionHandler(nil)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        proxyServer?.stop()
        proxyServer = nil

        if let sessionId = activeSessionId {
            CaptureDatabase.shared.endSession(id: sessionId)
            activeSessionId = nil
        }

        var settings = ProxySettings.load()
        settings.activeSessionId = nil
        settings.save()

        DarwinNotifier.post(AppConfig.tunnelStatusNotification)
        completionHandler()
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        completionHandler?(messageData)
    }
}

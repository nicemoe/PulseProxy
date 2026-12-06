import Foundation
import NetworkExtension

/// iOS `NEPacketTunnelProvider` that configures system-wide HTTP/HTTPS proxy settings
/// pointing to our local in-extension `MITMProxyServer` (`127.0.0.1:9090`).
///
/// Using `NEProxySettings` without a default IPv4 route captures all system HTTP/HTTPS
/// traffic cleanly while allowing non-HTTP/UDP traffic to pass natively without breaking
/// connectivity or exceeding iOS's 50 MB NetworkExtension memory limit.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private var proxyServer: MITMProxyServer?
    private var activeSessionId: String?

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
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

        // Configure tunnel network settings with local HTTP/HTTPS proxy
        let networkSettings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        networkSettings.mtu = 1500

        // Dummy private IPv4 address without a default route so non-HTTP sockets bypass the tunnel
        let ipv4 = NEIPv4Settings(addresses: ["10.8.0.2"], subnetMasks: ["255.255.255.0"])
        networkSettings.ipv4Settings = ipv4

        let proxySettings = NEProxySettings()
        let localProxy = NEProxyServer(address: "127.0.0.1", port: Int(AppConfig.proxyPort))
        proxySettings.httpEnabled = true
        proxySettings.httpServer = localProxy
        proxySettings.httpsEnabled = true
        proxySettings.httpsServer = localProxy
        proxySettings.excludeSimpleHostnames = false
        proxySettings.matchDomains = [""]
        // Do not intercept our own local Root CA installation server
        proxySettings.exceptionList = ["127.0.0.1", "localhost"]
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

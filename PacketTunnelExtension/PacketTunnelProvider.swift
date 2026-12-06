import Foundation
import NetworkExtension

/// iOS `NEPacketTunnelProvider` that configures system-wide HTTP/HTTPS proxy settings
/// pointing to our local in-extension `MITMProxyServer` (`127.0.0.1:9090`).
///
/// Critical iOS routing mechanics:
/// 1. `includedRoutes = [NEIPv4Route.default()]` makes iOS apply `NEProxySettings` globally.
/// 2. `excludedRoutes` covers all non-loopback IPv4 space (`0.0.0.0`–`126.255.255.255` and
///    `128.0.0.0`–`255.255.255.255`) while deliberately **skipping `127.0.0.0/8`**, so:
///    - `127.0.0.1:9090` stays strictly on `lo0` loopback (never diverted to `en0` Wi-Fi!).
///    - All non-HTTP traffic and outbound proxy upstream sockets bypass `utun` cleanly.
/// 3. `MITMProxyServer.start()` is invoked *inside* `setTunnelNetworkSettings`'s completion
///    handler so iOS NECP socket policy is finalized before `NWListener` binds port 9090.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private var proxyServer: MITMProxyServer?
    private var recorder: FlowRecorder?
    private var activeSessionId: String?

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        var settings = ProxySettings.load()

        // Hydrate CA materials & ProxySettings passed via providerConfiguration
        if let proto = protocolConfiguration as? NETunnelProviderProtocol,
           let config = proto.providerConfiguration {
            CertificateAuthority.shared.importSharedMaterialsIfNeeded(from: config)
            if let settingsData = config["pulse_proxy_settings"] as? Data,
               let decoded = try? JSONDecoder().decode(ProxySettings.self, from: settingsData) {
                settings = decoded
                settings.save()
            }
        }

        // Ensure Root CA exists before accepting HTTPS connections
        _ = try? CertificateAuthority.shared.ensureRootCA()

        // Create a fresh CaptureSession for this capture run
        let session = CaptureDatabase.shared.createSession()
        settings.activeSessionId = session.id
        settings.save()
        self.activeSessionId = session.id

        let flowRecorder = FlowRecorder(sessionId: session.id, initialSettings: settings)
        self.recorder = flowRecorder

        // Configure tunnel network settings
        let networkSettings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "10.8.0.1")
        networkSettings.mtu = 1500

        // Exclude all IPv4 except 127.0.0.0/8 so loopback stays strictly on lo0,
        // while keeping NEIPv4Route.default() so iOS activates global NEProxySettings.
        let ipv4 = NEIPv4Settings(addresses: ["10.8.0.2"], subnetMasks: ["255.255.255.0"])
        ipv4.includedRoutes = [NEIPv4Route.default()]
        ipv4.excludedRoutes = [
            NEIPv4Route(destinationAddress: "0.0.0.0", subnetMask: "192.0.0.0"),     // 0.0.0.0/2    (0–63)
            NEIPv4Route(destinationAddress: "64.0.0.0", subnetMask: "224.0.0.0"),    // 64.0.0.0/3   (64–95)
            NEIPv4Route(destinationAddress: "96.0.0.0", subnetMask: "240.0.0.0"),    // 96.0.0.0/4   (96–111)
            NEIPv4Route(destinationAddress: "112.0.0.0", subnetMask: "248.0.0.0"),   // 112.0.0.0/5  (112–119)
            NEIPv4Route(destinationAddress: "120.0.0.0", subnetMask: "252.0.0.0"),   // 120.0.0.0/6  (120–123)
            NEIPv4Route(destinationAddress: "124.0.0.0", subnetMask: "254.0.0.0"),   // 124.0.0.0/7  (124–125)
            NEIPv4Route(destinationAddress: "126.0.0.0", subnetMask: "255.0.0.0"),   // 126.0.0.0/8  (126)
            // 127.0.0.0/8 intentionally omitted to keep lo0 loopback untouched
            NEIPv4Route(destinationAddress: "128.0.0.0", subnetMask: "128.0.0.0")    // 128.0.0.0/1  (128–255)
        ]
        networkSettings.ipv4Settings = ipv4

        let proxySettings = NEProxySettings()
        let localProxy = NEProxyServer(address: "127.0.0.1", port: Int(AppConfig.proxyPort))
        proxySettings.autoProxyConfigurationEnabled = false
        proxySettings.httpEnabled = true
        proxySettings.httpServer = localProxy
        proxySettings.httpsEnabled = true
        proxySettings.httpsServer = localProxy
        proxySettings.excludeSimpleHostnames = false
        proxySettings.matchDomains = [""]
        proxySettings.exceptionList = ["127.0.0.1", "localhost", "::1"]
        networkSettings.proxySettings = proxySettings

        setTunnelNetworkSettings(networkSettings) { [weak self] error in
            guard let self else {
                completionHandler(nil)
                return
            }
            if let error {
                CaptureDatabase.shared.endSession(id: session.id)
                completionHandler(error)
                return
            }

            // Start local HTTP/HTTPS MITM proxy AFTER tunnel settings & NECP policies are active
            let server = MITMProxyServer(port: AppConfig.proxyPort, recorder: flowRecorder)
            do {
                try server.start()
                self.proxyServer = server
                DarwinNotifier.post(AppConfig.tunnelStatusNotification)
                completionHandler(nil)
            } catch {
                flowRecorder.setProxyListening(false, error: error.localizedDescription)
                CaptureDatabase.shared.endSession(id: session.id)
                completionHandler(error)
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        proxyServer?.stop()
        proxyServer = nil
        recorder = nil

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
        guard let completionHandler else { return }
        guard let req = try? JSONDecoder().decode(TunnelIPCRequest.self, from: messageData) else {
            completionHandler(nil)
            return
        }

        switch req.action {
        case .sync:
            let since = req.sinceSeq ?? 0
            let response = recorder?.buildSyncResponse(sinceSeq: since)
                ?? TunnelIPCResponse(diagnostics: TunnelDiagnostics(), latestSeq: 0, flows: [])
            let encoded = try? JSONEncoder().encode(response)
            completionHandler(encoded)

        case .updateSettings:
            if let newSettings = req.settings {
                recorder?.updateSettings(newSettings)
            }
            let response = recorder?.buildSyncResponse(sinceSeq: req.sinceSeq ?? 0)
                ?? TunnelIPCResponse(diagnostics: TunnelDiagnostics(), latestSeq: 0, flows: [])
            let encoded = try? JSONEncoder().encode(response)
            completionHandler(encoded)
        }
    }
}

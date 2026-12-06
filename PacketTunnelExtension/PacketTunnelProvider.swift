import Foundation
import NetworkExtension

/// iOS `NEPacketTunnelProvider` that configures system-wide HTTP/HTTPS proxy settings
/// pointing to our local in-extension `MITMProxyServer` (`127.0.0.1:9090`).
///
/// Key iOS networking details:
/// - `tunnelRemoteAddress` uses a private non-loopback address (`10.8.0.1`) so iOS never
///   adds a physical-interface route that interferes with `127.0.0.1` loopback connections.
/// - `ipv4Settings.includedRoutes` MUST contain at least one route (here a dummy RFC 2544
///   subnet `198.18.0.0/16`) so iOS activates the tunnel's `NEProxySettings` system-wide
///   without hijacking real internet non-HTTP/UDP traffic into `packetFlow`.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private var proxyServer: MITMProxyServer?
    private var recorder: FlowRecorder?
    private var activeSessionId: String?

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        var settings = ProxySettings.load()

        // Hydrate CA materials & ProxySettings passed via providerConfiguration
        // (guarantees consistent CA and settings even if App Group isn't shared under custom re-signing)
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

        // Start local HTTP/HTTPS MITM proxy server
        let server = MITMProxyServer(port: AppConfig.proxyPort, recorder: flowRecorder)
        do {
            try server.start()
            self.proxyServer = server
        } catch {
            flowRecorder.setProxyListening(false, error: error.localizedDescription)
            CaptureDatabase.shared.endSession(id: session.id)
            completionHandler(error)
            return
        }

        // Configure tunnel network settings
        let networkSettings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "10.8.0.1")
        networkSettings.mtu = 1500

        // Global default route activates system-wide NEProxySettings (Safari & all apps),
        // while the two /1 excludedRoutes (0.0.0.0/1 + 128.0.0.0/1) have longer prefix match
        // in the kernel routing table so all non-HTTP TCP/UDP/DNS and upstream proxy sockets
        // continue directly over Wi-Fi/Cellular with zero packet loss and zero routing loop.
        let ipv4 = NEIPv4Settings(addresses: ["10.8.0.2"], subnetMasks: ["255.255.255.0"])
        ipv4.includedRoutes = [NEIPv4Route.default()]
        ipv4.excludedRoutes = [
            NEIPv4Route(destinationAddress: "0.0.0.0", subnetMask: "128.0.0.0"),
            NEIPv4Route(destinationAddress: "128.0.0.0", subnetMask: "128.0.0.0")
        ]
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

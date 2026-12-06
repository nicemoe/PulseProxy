import Foundation
import NetworkExtension

/// iOS `NEPacketTunnelProvider` configured in pure HTTP/HTTPS Proxy mode (matching proven
/// production iOS capture apps like `wanghongenpin/proxypin` and `Lojii/Knot`):
///
/// 1. Starts `MITMProxyServer` first and waits until `NWListener` confirms `.ready` (with automatic
///    ephemeral port fallback if port 9090 is busy), returning the exact `boundPort`.
/// 2. Configures `NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")` with
///    `NEIPv4Settings(addresses: ["10.0.0.2"], subnetMasks: ["255.255.255.255"])` and NO
///    `includedRoutes`/`excludedRoutes` — keeping `127.0.0.1` loopback and all non-HTTP traffic
///    100% untouched while `NEProxySettings(matchDomains: [""])` routes HTTP/HTTPS to our proxy.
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

        // Step 1: Start local MITM proxy and wait until NWListener is genuinely `.ready`
        let server = MITMProxyServer(preferredPort: AppConfig.proxyPort, recorder: flowRecorder)
        self.proxyServer = server

        server.start { [weak self] result in
            guard let self else {
                completionHandler(nil)
                return
            }
            switch result {
            case .failure(let error):
                flowRecorder.setProxyListening(false, error: error.localizedDescription)
                CaptureDatabase.shared.endSession(id: session.id)
                completionHandler(error)

            case .success(let boundPort):
                // Step 2: Apply ProxyPin-proven HTTP-proxy-only NEPacketTunnelNetworkSettings
                let networkSettings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
                networkSettings.mtu = 1500

                // Single host mask (/32) with NO includedRoutes and NO excludedRoutes:
                // - Never diverts 127.0.0.1 loopback away from lo0
                // - Never hijacks non-HTTP/UDP/upstream packets into utun
                let ipv4 = NEIPv4Settings(addresses: ["10.0.0.2"], subnetMasks: ["255.255.255.255"])
                networkSettings.ipv4Settings = ipv4

                let proxySettings = NEProxySettings()
                let localProxy = NEProxyServer(address: "127.0.0.1", port: Int(boundPort))
                proxySettings.autoProxyConfigurationEnabled = false
                proxySettings.httpEnabled = true
                proxySettings.httpServer = localProxy
                proxySettings.httpsEnabled = true
                proxySettings.httpsServer = localProxy
                proxySettings.excludeSimpleHostnames = false
                proxySettings.matchDomains = [""]
                proxySettings.exceptionList = ["127.0.0.1", "localhost", "::1"]
                networkSettings.proxySettings = proxySettings

                self.setTunnelNetworkSettings(networkSettings) { error in
                    if let error {
                        self.proxyServer?.stop()
                        self.proxyServer = nil
                        CaptureDatabase.shared.endSession(id: session.id)
                        completionHandler(error)
                        return
                    }
                    DarwinNotifier.post(AppConfig.tunnelStatusNotification)
                    completionHandler(nil)
                }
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

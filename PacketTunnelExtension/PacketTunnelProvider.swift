import Foundation
import NetworkExtension

/// Pure HTTP/HTTPS Proxy-Only `NEPacketTunnelProvider` matching the exact proven
/// production configuration of `wanghongenpin/proxypin`.
///
/// The actual HTTP/HTTPS MITM proxy server runs in the Main App process on `127.0.0.1:<port>`
/// (kept alive in the background via `BackgroundKeepAlive`), avoiding iOS NetworkExtension's
/// 50 MB RAM limit, NECP listener drops, and App Group / XPC sandbox boundaries completely.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        var proxyPort = Int(AppConfig.proxyPort)
        if let proto = protocolConfiguration as? NETunnelProviderProtocol,
           let config = proto.providerConfiguration,
           let configuredPort = config["proxyPort"] as? Int,
           configuredPort > 0 && configuredPort <= Int(UInt16.max) {
            proxyPort = configuredPort
        }

        let networkSettings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        networkSettings.mtu = 1500

        // Exact ProxyPin HTTP-proxy-only IPv4 settings:
        // /32 host mask with NO includedRoutes and NO excludedRoutes keeps 127.0.0.1 loopback
        // and all non-HTTP traffic completely untouched while activating NEProxySettings globally.
        let ipv4 = NEIPv4Settings(addresses: ["10.0.0.2"], subnetMasks: ["255.255.255.255"])
        networkSettings.ipv4Settings = ipv4

        let proxySettings = NEProxySettings()
        let localProxy = NEProxyServer(address: "127.0.0.1", port: proxyPort)
        proxySettings.autoProxyConfigurationEnabled = false
        proxySettings.httpEnabled = true
        proxySettings.httpServer = localProxy
        proxySettings.httpsEnabled = true
        proxySettings.httpsServer = localProxy
        proxySettings.excludeSimpleHostnames = false
        proxySettings.matchDomains = [""]
        proxySettings.exceptionList = ["127.0.0.1", "localhost", "::1"]
        networkSettings.proxySettings = proxySettings

        setTunnelNetworkSettings(networkSettings) { error in
            completionHandler(error)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        completionHandler?(messageData)
    }
}

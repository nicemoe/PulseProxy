import Foundation

/// Shared IPC message protocol between Main App (`NETunnelProviderSession.sendProviderMessage`)
/// and `PacketTunnelProvider.handleAppMessage`. Ensures real-time flow capture and live
/// diagnostics work 100% reliably even when App Group containers are unavailable under custom signing.
public struct TunnelIPCRequest: Codable, Sendable {
    public enum Action: String, Codable, Sendable {
        case sync
        case updateSettings
    }

    public let action: Action
    public let sinceSeq: Int64?
    public let settings: ProxySettings?

    public init(action: Action, sinceSeq: Int64? = nil, settings: ProxySettings? = nil) {
        self.action = action
        self.sinceSeq = sinceSeq
        self.settings = settings
    }
}

public struct TunnelDiagnostics: Codable, Equatable, Sendable {
    public var sessionId: String
    public var proxyListening: Bool
    public var proxyPort: UInt16
    public var acceptedConnections: Int
    public var recordedFlows: Int
    public var decryptedHTTPSCount: Int
    public var appGroupAvailable: Bool
    public var lastError: String?

    public init(
        sessionId: String = "",
        proxyListening: Bool = false,
        proxyPort: UInt16 = AppConfig.proxyPort,
        acceptedConnections: Int = 0,
        recordedFlows: Int = 0,
        decryptedHTTPSCount: Int = 0,
        appGroupAvailable: Bool = false,
        lastError: String? = nil
    ) {
        self.sessionId = sessionId
        self.proxyListening = proxyListening
        self.proxyPort = proxyPort
        self.acceptedConnections = acceptedConnections
        self.recordedFlows = recordedFlows
        self.decryptedHTTPSCount = decryptedHTTPSCount
        self.appGroupAvailable = appGroupAvailable
        self.lastError = lastError
    }
}

public struct TunnelIPCResponse: Codable, Sendable {
    public let diagnostics: TunnelDiagnostics
    public let latestSeq: Int64
    public let flows: [CapturedFlow]

    public init(diagnostics: TunnelDiagnostics, latestSeq: Int64, flows: [CapturedFlow]) {
        self.diagnostics = diagnostics
        self.latestSeq = latestSeq
        self.flows = flows
    }
}

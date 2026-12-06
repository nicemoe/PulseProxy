import Foundation

public struct HTTPHeaderField: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var value: String
    public var isEnabled: Bool

    public init(id: UUID = UUID(), name: String, value: String, isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.value = value
        self.isEnabled = isEnabled
    }
}

public struct CaptureSession: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var title: String
    public var startedAt: Date
    public var endedAt: Date?
    public var requestCount: Int
    public var totalBytes: Int64
    public var sampleHosts: [String]

    public init(
        id: String = UUID().uuidString,
        title: String,
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        requestCount: Int = 0,
        totalBytes: Int64 = 0,
        sampleHosts: [String] = []
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.requestCount = requestCount
        self.totalBytes = totalBytes
        self.sampleHosts = sampleHosts
    }

    public var isActive: Bool {
        endedAt == nil
    }
}

public struct CapturedFlow: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var sessionId: String
    public var createdAt: Date
    public var completedAt: Date?
    public var durationMs: Int?

    public var method: String
    public var scheme: String
    public var host: String
    public var port: Int
    public var path: String
    public var query: String?
    public var url: String

    public var statusCode: Int?
    public var statusText: String?
    public var protocolVersion: String

    public var requestHeaders: [HTTPHeaderField]
    public var requestBody: Data?
    public var requestBodySize: Int
    public var requestContentType: String?

    public var responseHeaders: [HTTPHeaderField]
    public var responseBody: Data?
    public var responseBodySize: Int
    public var responseContentType: String?

    public var isHTTPS: Bool
    public var isDecrypted: Bool
    public var isReplayed: Bool
    public var parentFlowId: String?
    public var errorMessage: String?

    public init(
        id: String = UUID().uuidString,
        sessionId: String,
        createdAt: Date = Date(),
        completedAt: Date? = nil,
        durationMs: Int? = nil,
        method: String,
        scheme: String,
        host: String,
        port: Int,
        path: String,
        query: String? = nil,
        url: String,
        statusCode: Int? = nil,
        statusText: String? = nil,
        protocolVersion: String = "HTTP/1.1",
        requestHeaders: [HTTPHeaderField] = [],
        requestBody: Data? = nil,
        requestBodySize: Int = 0,
        requestContentType: String? = nil,
        responseHeaders: [HTTPHeaderField] = [],
        responseBody: Data? = nil,
        responseBodySize: Int = 0,
        responseContentType: String? = nil,
        isHTTPS: Bool = false,
        isDecrypted: Bool = false,
        isReplayed: Bool = false,
        parentFlowId: String? = nil,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.sessionId = sessionId
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.durationMs = durationMs
        self.method = method
        self.scheme = scheme
        self.host = host
        self.port = port
        self.path = path
        self.query = query
        self.url = url
        self.statusCode = statusCode
        self.statusText = statusText
        self.protocolVersion = protocolVersion
        self.requestHeaders = requestHeaders
        self.requestBody = requestBody
        self.requestBodySize = requestBodySize
        self.requestContentType = requestContentType
        self.responseHeaders = responseHeaders
        self.responseBody = responseBody
        self.responseBodySize = responseBodySize
        self.responseContentType = responseContentType
        self.isHTTPS = isHTTPS
        self.isDecrypted = isDecrypted
        self.isReplayed = isReplayed
        self.parentFlowId = parentFlowId
        self.errorMessage = errorMessage
    }

    public var displayPath: String {
        if let query, !query.isEmpty {
            return "\(path)?\(query)"
        }
        return path.isEmpty ? "/" : path
    }

    public var queryItems: [URLQueryItem] {
        guard let components = URLComponents(string: url) else { return [] }
        return components.queryItems ?? []
    }

    public var requestBodyText: String? {
        guard let data = requestBody, !data.isEmpty else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public var responseBodyText: String? {
        guard let data = responseBody, !data.isEmpty else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public var shortContentType: String? {
        guard let ct = responseContentType?.lowercased() else { return nil }
        if ct.contains("json") { return "JSON" }
        if ct.contains("html") { return "HTML" }
        if ct.contains("xml") { return "XML" }
        if ct.contains("javascript") { return "JS" }
        if ct.contains("css") { return "CSS" }
        if ct.contains("image/") { return "IMG" }
        if ct.contains("text/plain") { return "TEXT" }
        if ct.contains("form-urlencoded") { return "FORM" }
        if ct.contains("protobuf") || ct.contains("grpc") { return "PB" }
        if ct.contains("octet-stream") { return "BIN" }
        return ct.split(separator: ";").first.map(String.init)
    }

    public var isResponseImage: Bool {
        responseContentType?.lowercased().hasPrefix("image/") == true
    }

    /// The client app refused our MITM certificate although the root CA is trusted (SSL Pinning).
    public var isPinningFailure: Bool {
        errorMessage?.contains("SSL Pinning") == true && statusCode == nil
    }

    public var isResponseJSON: Bool {
        if responseContentType?.lowercased().contains("json") == true { return true }
        guard let text = responseBodyText?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return (text.hasPrefix("{") && text.hasSuffix("}")) || (text.hasPrefix("[") && text.hasSuffix("]"))
    }

    public var isRequestJSON: Bool {
        if requestContentType?.lowercased().contains("json") == true { return true }
        guard let text = requestBodyText?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return (text.hasPrefix("{") && text.hasSuffix("}")) || (text.hasPrefix("[") && text.hasSuffix("]"))
    }

    public var formattedDuration: String {
        guard let ms = durationMs else { return "…" }
        if ms < 1000 { return "\(ms)ms" }
        return String(format: "%.2fs", Double(ms) / 1000.0)
    }

    public var formattedResponseSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(responseBodySize), countStyle: .file)
    }

    public var rawRequestHeadString: String {
        var lines: [String] = ["\(method) \(displayPath) \(protocolVersion)"]
        for header in requestHeaders {
            lines.append("\(header.name): \(header.value)")
        }
        return lines.joined(separator: "\r\n")
    }

    public var rawRequestBodyString: String? {
        if let body = requestBodyText {
            return body
        }
        if let data = requestBody, !data.isEmpty {
            return "<\(data.count) bytes binary payload>"
        }
        return nil
    }

    public var rawRequestString: String {
        var parts = [rawRequestHeadString, ""]
        if let body = rawRequestBodyString {
            parts.append(body)
        }
        return parts.joined(separator: "\r\n")
    }

    public var rawResponseHeadString: String {
        let status = statusCode.map(String.init) ?? "---"
        let reason = statusText ?? ""
        var lines: [String] = ["\(protocolVersion) \(status) \(reason)".trimmingCharacters(in: .whitespaces)]
        for header in responseHeaders {
            lines.append("\(header.name): \(header.value)")
        }
        return lines.joined(separator: "\r\n")
    }

    public var rawResponseBodyString: String? {
        if let body = responseBodyText {
            return body
        }
        if let data = responseBody, !data.isEmpty {
            return "<\(data.count) bytes binary payload>"
        }
        return nil
    }

    public var rawResponseString: String {
        var parts = [rawResponseHeadString, ""]
        if let body = rawResponseBodyString {
            parts.append(body)
        }
        return parts.joined(separator: "\r\n")
    }
}

public enum SearchScope: String, CaseIterable, Identifiable, Sendable {
    case all = "全部"
    case domain = "域名"
    case path = "路径"
    case content = "内容"
    case headers = "请求头"

    public var id: String { rawValue }
}

public enum StatusFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "全部状态"
    case success = "2xx"
    case redirect = "3xx"
    case clientError = "4xx"
    case serverError = "5xx"
    case failed = "错误"

    public var id: String { rawValue }
}

public enum ContentTypeFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "全部类型"
    case json = "JSON"
    case html = "HTML"
    case image = "图片"
    case form = "表单"
    case text = "文本"

    public var id: String { rawValue }
}

public struct FlowSearchQuery: Equatable, Sendable {
    public var text: String = ""
    public var scope: SearchScope = .all
    public var sessionId: String? = nil
    public var method: String? = nil
    public var status: StatusFilter = .all
    public var contentType: ContentTypeFilter = .all
    public var httpsOnly: Bool = false
    public var replayedOnly: Bool = false
    public var limit: Int = 300

    public init(
        text: String = "",
        scope: SearchScope = .all,
        sessionId: String? = nil,
        method: String? = nil,
        status: StatusFilter = .all,
        contentType: ContentTypeFilter = .all,
        httpsOnly: Bool = false,
        replayedOnly: Bool = false,
        limit: Int = 300
    ) {
        self.text = text
        self.scope = scope
        self.sessionId = sessionId
        self.method = method
        self.status = status
        self.contentType = contentType
        self.httpsOnly = httpsOnly
        self.replayedOnly = replayedOnly
        self.limit = limit
    }

    public var hasActiveFilters: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || method != nil
            || status != .all
            || contentType != .all
            || httpsOnly
            || replayedOnly
    }
}

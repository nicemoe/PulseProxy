import Foundation

struct ReplayRequestDraft: Equatable {
    var method: String
    var url: String
    var headers: [HTTPHeaderField]
    var bodyText: String
    var parentFlowId: String?

    init(
        method: String = "GET",
        url: String = "https://httpbin.org/get",
        headers: [HTTPHeaderField] = [
            HTTPHeaderField(name: "Accept", value: "application/json"),
            HTTPHeaderField(name: "User-Agent", value: "PulseProxy/1.0")
        ],
        bodyText: String = "",
        parentFlowId: String? = nil
    ) {
        self.method = method
        self.url = url
        self.headers = headers
        self.bodyText = bodyText
        self.parentFlowId = parentFlowId
    }

    init(from flow: CapturedFlow) {
        self.method = flow.method == "CONNECT" ? "GET" : flow.method
        self.url = flow.url
        let excluded: Set<String> = ["content-length", "host", "connection", "proxy-connection", "accept-encoding"]
        self.headers = flow.requestHeaders.filter { !excluded.contains($0.name.lowercased()) }
        self.bodyText = flow.requestBodyText ?? ""
        self.parentFlowId = flow.id
    }
}

/// Executes direct HTTP/HTTPS requests for 1-tap replay and edited request replay,
/// bypassing the local capture proxy to avoid duplicate recording, and persists
/// the resulting flow cleanly in `CaptureDatabase` tagged with `isReplayed = true`.
final class ReplayService: NSObject, @unchecked Sendable {
    static let shared = ReplayService()

    func execute(
        draft: ReplayRequestDraft,
        saveToHistory: Bool = true,
        targetSessionId: String? = nil
    ) async throws -> CapturedFlow {
        let trimmedURL = draft.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedURL),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host else {
            throw NSError(
                domain: "ReplayService",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "无效的 URL，请输入完整的 http:// 或 https:// 地址"]
            )
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = draft.method.uppercased()

        let activeHeaders = draft.headers.filter {
            $0.isEnabled && !$0.name.trimmingCharacters(in: .whitespaces).isEmpty
        }
        for header in activeHeaders {
            request.setValue(header.value, forHTTPHeaderField: header.name.trimmingCharacters(in: .whitespaces))
        }

        let bodyData: Data?
        if !draft.bodyText.isEmpty && !["GET", "HEAD"].contains(draft.method.uppercased()) {
            let encoded = Data(draft.bodyText.utf8)
            request.httpBody = encoded
            bodyData = encoded
        } else {
            bodyData = nil
        }

        let config = URLSessionConfiguration.ephemeral
        // Bypass system proxy so the PacketTunnel doesn't record a duplicate copy
        config.connectionProxyDictionary = [:]
        config.httpShouldSetCookies = false

        let allowInsecure = ProxySettings.load().allowInsecureUpstreamTLS
        let delegate = InsecureTLSDelegate(allowInsecure: allowInsecure)
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        let sessionId = resolveSessionId(preferred: targetSessionId)
        let startedAt = Date()
        let port = url.port ?? (scheme == "https" ? 443 : 80)
        let path = url.path.isEmpty ? "/" : url.path
        let reqContentType = activeHeaders.first { $0.name.lowercased() == "content-type" }?.value

        do {
            let (data, response) = try await session.data(for: request)
            let finishedAt = Date()
            let durationMs = max(1, Int(finishedAt.timeIntervalSince(startedAt) * 1000))

            let httpRes = response as? HTTPURLResponse
            let statusCode = httpRes?.statusCode
            let statusText = statusCode.map { HTTPURLResponse.localizedString(forStatusCode: $0).capitalized }
            let resHeaders: [HTTPHeaderField] = (httpRes?.allHeaderFields ?? [:]).compactMap { key, val in
                guard let k = key as? String else { return nil }
                return HTTPHeaderField(name: k, value: "\(val)")
            }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

            let resContentType = resHeaders.first { $0.name.lowercased() == "content-type" }?.value
            let flow = CapturedFlow(
                sessionId: sessionId,
                createdAt: startedAt,
                completedAt: finishedAt,
                durationMs: durationMs,
                method: draft.method.uppercased(),
                scheme: scheme,
                host: host,
                port: port,
                path: path,
                query: url.query,
                url: trimmedURL,
                statusCode: statusCode,
                statusText: statusText,
                protocolVersion: "HTTP/1.1",
                requestHeaders: activeHeaders,
                requestBody: bodyData,
                requestBodySize: bodyData?.count ?? 0,
                requestContentType: reqContentType,
                responseHeaders: resHeaders,
                responseBody: data.isEmpty ? nil : data,
                responseBodySize: data.count,
                responseContentType: resContentType,
                isHTTPS: scheme == "https",
                isDecrypted: scheme == "https",
                isReplayed: true,
                parentFlowId: draft.parentFlowId
            )

            if saveToHistory {
                CaptureDatabase.shared.upsertFlow(flow)
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .pulseFlowDidUpdate, object: nil)
                }
            }
            return flow
        } catch {
            let finishedAt = Date()
            let durationMs = max(1, Int(finishedAt.timeIntervalSince(startedAt) * 1000))
            let failedFlow = CapturedFlow(
                sessionId: sessionId,
                createdAt: startedAt,
                completedAt: finishedAt,
                durationMs: durationMs,
                method: draft.method.uppercased(),
                scheme: scheme,
                host: host,
                port: port,
                path: path,
                query: url.query,
                url: trimmedURL,
                requestHeaders: activeHeaders,
                requestBody: bodyData,
                requestBodySize: bodyData?.count ?? 0,
                requestContentType: reqContentType,
                isHTTPS: scheme == "https",
                isDecrypted: scheme == "https",
                isReplayed: true,
                parentFlowId: draft.parentFlowId,
                errorMessage: error.localizedDescription
            )
            if saveToHistory {
                CaptureDatabase.shared.upsertFlow(failedFlow)
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .pulseFlowDidUpdate, object: nil)
                }
            }
            return failedFlow
        }
    }

    private func resolveSessionId(preferred: String?) -> String {
        if let preferred { return preferred }
        if let active = ProxySettings.load().activeSessionId {
            return active
        }
        let replaySessionId = "pulse-replay-session"
        _ = CaptureDatabase.shared.ensureSessionExists(id: replaySessionId, title: "重放与调试请求")
        return replaySessionId
    }
}

private final class InsecureTLSDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    let allowInsecure: Bool

    init(allowInsecure: Bool) {
        self.allowInsecure = allowInsecure
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if allowInsecure,
           challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

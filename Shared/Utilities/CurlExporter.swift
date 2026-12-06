import Foundation

public enum CurlExporter {
    /// Generates a ready-to-run shell `curl` command reproducing the captured flow.
    public static func toCurl(_ flow: CapturedFlow) -> String {
        var parts: [String] = ["curl"]

        if flow.method.uppercased() != "GET" {
            parts.append("-X \(flow.method.uppercased())")
        }

        let skipHeaders: Set<String> = ["host", "content-length", "proxy-connection", "connection"]
        for header in flow.requestHeaders where header.isEnabled {
            if skipHeaders.contains(header.name.lowercased()) { continue }
            let escaped = shellEscape("\(header.name): \(header.value)")
            parts.append("-H \(escaped)")
        }

        if let bodyText = flow.requestBodyText, !bodyText.isEmpty {
            parts.append("--data-raw \(shellEscape(bodyText))")
        }

        parts.append(shellEscape(flow.url))
        return parts.joined(separator: " \\\n  ")
    }

    private static func shellEscape(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Exports one or more flows as a standard HAR 1.2 JSON document.
    public static func toHARData(flows: [CapturedFlow]) -> Data? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let entries: [[String: Any]] = flows.map { flow in
            let reqHeaders = flow.requestHeaders.map { ["name": $0.name, "value": $0.value] }
            let resHeaders = flow.responseHeaders.map { ["name": $0.name, "value": $0.value] }
            let queryString = flow.queryItems.map { ["name": $0.name, "value": $0.value ?? ""] }

            var requestObj: [String: Any] = [
                "method": flow.method,
                "url": flow.url,
                "httpVersion": flow.protocolVersion,
                "headers": reqHeaders,
                "queryString": queryString,
                "headersSize": -1,
                "bodySize": flow.requestBodySize
            ]
            if let text = flow.requestBodyText {
                requestObj["postData"] = [
                    "mimeType": flow.requestContentType ?? "text/plain",
                    "text": text
                ]
            }

            var contentObj: [String: Any] = [
                "size": flow.responseBodySize,
                "mimeType": flow.responseContentType ?? "application/octet-stream"
            ]
            if let text = flow.responseBodyText {
                contentObj["text"] = text
            } else if let data = flow.responseBody {
                contentObj["text"] = data.base64EncodedString()
                contentObj["encoding"] = "base64"
            }

            let responseObj: [String: Any] = [
                "status": flow.statusCode ?? 0,
                "statusText": flow.statusText ?? "",
                "httpVersion": flow.protocolVersion,
                "headers": resHeaders,
                "content": contentObj,
                "redirectURL": "",
                "headersSize": -1,
                "bodySize": flow.responseBodySize
            ]

            return [
                "startedDateTime": iso.string(from: flow.createdAt),
                "time": flow.durationMs ?? 0,
                "request": requestObj,
                "response": responseObj,
                "cache": [:],
                "timings": [
                    "send": 0,
                    "wait": flow.durationMs ?? 0,
                    "receive": 0
                ]
            ]
        }

        let har: [String: Any] = [
            "log": [
                "version": "1.2",
                "creator": [
                    "name": AppConfig.appName,
                    "version": "1.0.0"
                ],
                "entries": entries
            ]
        ]

        return try? JSONSerialization.data(withJSONObject: har, options: [.prettyPrinted, .sortedKeys])
    }
}

import Foundation

struct HTTPRequestHead {
    let method: String
    let target: String
    let version: String
    let headers: [HTTPHeaderField]
    let headerEndIndex: Int

    func headerValue(for name: String) -> String? {
        let lower = name.lowercased()
        return headers.first { $0.name.lowercased() == lower }?.value
    }

    var contentLength: Int? {
        headerValue(for: "content-length").flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }

    var isChunked: Bool {
        headerValue(for: "transfer-encoding")?.lowercased().contains("chunked") == true
    }

    var shouldKeepAlive: Bool {
        let conn = headerValue(for: "connection")?.lowercased() ?? ""
        if version == "HTTP/1.0" {
            return conn.contains("keep-alive")
        }
        return !conn.contains("close")
    }
}

struct HTTPResponseHead {
    let version: String
    let statusCode: Int
    let statusText: String
    let headers: [HTTPHeaderField]
    let headerEndIndex: Int

    func headerValue(for name: String) -> String? {
        let lower = name.lowercased()
        return headers.first { $0.name.lowercased() == lower }?.value
    }

    var contentLength: Int? {
        headerValue(for: "content-length").flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }

    var isChunked: Bool {
        headerValue(for: "transfer-encoding")?.lowercased().contains("chunked") == true
    }

    var shouldKeepAlive: Bool {
        let conn = headerValue(for: "connection")?.lowercased() ?? ""
        if version == "HTTP/1.0" {
            return conn.contains("keep-alive")
        }
        return !conn.contains("close")
    }

    func hasNoBody(forRequestMethod method: String) -> Bool {
        if method.uppercased() == "HEAD" { return true }
        if (100..<200).contains(statusCode) || statusCode == 204 || statusCode == 304 {
            return true
        }
        return false
    }
}

enum HTTPParser {
    private static let crlfCRLF = Data([0x0D, 0x0A, 0x0D, 0x0A])

    static func findHeaderEnd(in buffer: Data) -> Int? {
        guard let range = buffer.range(of: crlfCRLF) else { return nil }
        return range.upperBound
    }

    static func parseRequestHead(from data: Data) -> HTTPRequestHead? {
        guard let headerEnd = findHeaderEnd(in: data) else { return nil }
        let headerData = data.subdata(in: 0..<(headerEnd - 4))
        guard let text = String(data: headerData, encoding: .utf8)
                ?? String(data: headerData, encoding: .isoLatin1) else { return nil }

        let lines = text.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return nil }

        let method = String(parts[0]).uppercased()
        let target = String(parts[1])
        let version = parts.count >= 3 ? String(parts[2]) : "HTTP/1.1"
        let headers = parseHeaders(Array(lines.dropFirst()))

        return HTTPRequestHead(
            method: method,
            target: target,
            version: version,
            headers: headers,
            headerEndIndex: headerEnd
        )
    }

    static func parseResponseHead(from data: Data) -> HTTPResponseHead? {
        guard let headerEnd = findHeaderEnd(in: data) else { return nil }
        let headerData = data.subdata(in: 0..<(headerEnd - 4))
        guard let text = String(data: headerData, encoding: .utf8)
                ?? String(data: headerData, encoding: .isoLatin1) else { return nil }

        let lines = text.components(separatedBy: "\r\n")
        guard let statusLine = lines.first else { return nil }
        let parts = statusLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard parts.count >= 2, let code = Int(parts[1]) else { return nil }

        let version = String(parts[0])
        let reason = parts.count >= 3 ? String(parts[2]) : HTTPURLResponse.localizedString(forStatusCode: code)
        let headers = parseHeaders(Array(lines.dropFirst()))

        return HTTPResponseHead(
            version: version,
            statusCode: code,
            statusText: reason,
            headers: headers,
            headerEndIndex: headerEnd
        )
    }

    private static func parseHeaders(_ lines: [String]) -> [HTTPHeaderField] {
        var headers: [HTTPHeaderField] = []
        headers.reserveCapacity(lines.count)
        for line in lines {
            guard let colonIndex = line.firstIndex(of: ":") else { continue }
            let name = String(line[..<colonIndex]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colonIndex)...]).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty {
                headers.append(HTTPHeaderField(name: name, value: value))
            }
        }
        return headers
    }

    /// Parses host and port from a CONNECT authority (`api.example.com:443` or `[::1]:443`).
    static func parseAuthority(_ authority: String, defaultPort: Int) -> (host: String, port: Int) {
        if authority.hasPrefix("["), let closeBracket = authority.firstIndex(of: "]") {
            let host = String(authority[authority.index(after: authority.startIndex)..<closeBracket])
            let remainder = authority[authority.index(after: closeBracket)...]
            if remainder.hasPrefix(":"), let port = Int(remainder.dropFirst()) {
                return (host, port)
            }
            return (host, defaultPort)
        }
        if let lastColon = authority.lastIndex(of: ":"),
           let port = Int(authority[authority.index(after: lastColon)...]) {
            let host = String(authority[..<lastColon])
            return (host, port)
        }
        return (authority, defaultPort)
    }

    /// Rebuilds an HTTP/1.1 request head converting proxy-form absolute URI to origin-form path.
    static func serializeOriginRequestHead(
        method: String,
        originTarget: String,
        version: String,
        headers: [HTTPHeaderField],
        forceCloseConnection: Bool = false
    ) -> Data {
        var lines: [String] = ["\(method) \(originTarget) \(version)"]
        var hasConnectionHeader = false
        for header in headers {
            let lower = header.name.lowercased()
            if lower == "proxy-connection" || lower == "proxy-authorization" || lower == "expect" { continue }
            if lower == "connection" {
                hasConnectionHeader = true
                if forceCloseConnection {
                    lines.append("Connection: close")
                    continue
                }
            }
            lines.append("\(header.name): \(header.value)")
        }
        if forceCloseConnection && !hasConnectionHeader {
            lines.append("Connection: close")
        }
        let raw = lines.joined(separator: "\r\n") + "\r\n\r\n"
        return Data(raw.utf8)
    }

    /// Decodes a complete or partial HTTP/1.1 `Transfer-Encoding: chunked` body.
    /// Returns `(decodedBody, totalBytesConsumed, isComplete)`.
    static func parseChunkedBody(_ data: Data, maxCaptureBytes: Int) -> (decoded: Data, consumed: Int, isComplete: Bool) {
        let crlf = Data([0x0D, 0x0A])
        var cursor = 0
        var decoded = Data()

        while cursor < data.count {
            guard let lineEnd = data.range(of: crlf, in: cursor..<data.count) else {
                return (decoded, cursor, false)
            }
            let sizeLineData = data.subdata(in: cursor..<lineEnd.lowerBound)
            guard let sizeLine = String(data: sizeLineData, encoding: .ascii) else {
                return (decoded, cursor, true)
            }
            let hexPart = sizeLine.split(separator: ";").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
            guard let chunkSize = Int(hexPart, radix: 16) else {
                return (decoded, cursor, true)
            }

            let chunkDataStart = lineEnd.upperBound
            if chunkSize == 0 {
                // Consume optional trailer headers ending in \r\n\r\n or immediate \r\n
                if data.count >= chunkDataStart + 2,
                   data[chunkDataStart] == 0x0D, data[chunkDataStart + 1] == 0x0A {
                    return (decoded, chunkDataStart + 2, true)
                }
                if let trailerEnd = data.range(of: crlfCRLF, in: chunkDataStart..<data.count) {
                    return (decoded, trailerEnd.upperBound, true)
                }
                return (decoded, cursor, false)
            }

            let chunkEnd = chunkDataStart + chunkSize
            guard data.count >= chunkEnd + 2 else {
                return (decoded, cursor, false)
            }

            if decoded.count < maxCaptureBytes {
                let remaining = maxCaptureBytes - decoded.count
                let captureLen = min(chunkSize, remaining)
                decoded.append(data.subdata(in: chunkDataStart..<(chunkDataStart + captureLen)))
            }
            cursor = chunkEnd + 2 // skip trailing \r\n
        }

        return (decoded, cursor, false)
    }
}

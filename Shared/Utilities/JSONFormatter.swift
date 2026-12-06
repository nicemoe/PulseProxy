import Foundation

public enum JSONFormatter {
    /// Returns pretty-printed JSON string if the input is valid JSON, otherwise nil.
    public static func prettyPrint(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let formatted = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else {
            return nil
        }
        return String(data: formatted, encoding: .utf8)
    }

    public static func prettyPrint(_ string: String) -> String? {
        guard let data = string.data(using: .utf8) else { return nil }
        return prettyPrint(data)
    }

    public static func isValidJSON(_ string: String) -> Bool {
        guard let data = string.data(using: .utf8) else { return false }
        return (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) != nil
    }

    /// Formats binary data as a classic 16-byte-per-line Hex + ASCII dump.
    public static func hexDump(_ data: Data, maxBytes: Int = 8192) -> String {
        let slice = data.prefix(maxBytes)
        var lines: [String] = []
        let bytes = Array(slice)

        for offset in stride(from: 0, to: bytes.count, by: 16) {
            let end = min(offset + 16, bytes.count)
            let chunk = bytes[offset..<end]

            let addr = String(format: "%08X", offset)
            var hexParts: [String] = []
            var asciiParts = ""

            for i in 0..<16 {
                if offset + i < end {
                    let b = chunk[offset + i]
                    hexParts.append(String(format: "%02X", b))
                    asciiParts.append((b >= 32 && b <= 126) ? String(UnicodeScalar(b)) : ".")
                } else {
                    hexParts.append("  ")
                    asciiParts.append(" ")
                }
            }
            let leftHex = hexParts[0..<8].joined(separator: " ")
            let rightHex = hexParts[8..<16].joined(separator: " ")
            lines.append("\(addr)  \(leftHex)  \(rightHex)  |\(asciiParts)|")
        }

        if data.count > maxBytes {
            lines.append("... (\(data.count - maxBytes) more bytes truncated)")
        }
        return lines.joined(separator: "\n")
    }

    /// Extracts a short snippet around the first occurrence of `keyword` for search result previews.
    public static func matchSnippet(in text: String, keyword: String, radius: Int = 36) -> String? {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let range = text.range(of: trimmed, options: .caseInsensitive) else {
            return nil
        }

        let start = text.index(range.lowerBound, offsetBy: -radius, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: radius, limitedBy: text.endIndex) ?? text.endIndex
        var snippet = String(text[start..<end])
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        if start > text.startIndex { snippet = "…" + snippet }
        if end < text.endIndex { snippet += "…" }
        return snippet
    }
}

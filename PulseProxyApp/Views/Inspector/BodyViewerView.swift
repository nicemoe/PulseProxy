import SwiftUI
import UIKit

/// Minimalist syntax-aware payload viewer supporting Pretty JSON, Raw Text, Hex Dump,
/// Image preview, and in-body keyword search.
struct BodyViewerView: View {
    let title: String
    let data: Data?
    let contentType: String?
    var onCopy: ((String) -> Void)? = nil

    enum Mode: String, CaseIterable, Identifiable {
        case pretty = "格式化"
        case raw = "文本"
        case hex = "Hex"

        var id: String { rawValue }
    }

    @State private var mode: Mode = .pretty
    @State private var searchText = ""

    private var rawText: String? {
        guard let data, !data.isEmpty else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private var prettyJSONText: String? {
        guard let data, !data.isEmpty else { return nil }
        return JSONFormatter.prettyPrint(data)
    }

    private var isImage: Bool {
        contentType?.lowercased().hasPrefix("image/") == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                PulseSectionHeader(
                    title: title,
                    trailing: (data?.isEmpty == false)
                        ? ByteCountFormatter.string(fromByteCount: Int64(data!.count), countStyle: .file)
                        : nil
                )
                if let data, !data.isEmpty, !isImage {
                    PulseLinkButton(title: "复制") {
                        UIPasteboard.general.string = displayedText
                        onCopy?("已复制内容")
                    }
                }
            }

            if let data, !data.isEmpty {
                if isImage, let uiImage = UIImage(data: data) {
                    VStack(spacing: 8) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 260)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        Text("\(Int(uiImage.size.width)) × \(Int(uiImage.size.height)) px")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .pulseBlock(padding: 14)
                } else {
                    HStack(spacing: 6) {
                        ForEach(Mode.allCases) { m in
                            PulseChip(title: m.rawValue, active: mode == m) { mode = m }
                        }
                        Spacer(minLength: 0)
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        TextField("在内容中搜索", text: $searchText)
                            .font(.system(size: 14, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !searchText.isEmpty {
                            Text("\(matchCount) 处")
                                .font(.footnote)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.footnote)
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .pulseInput()

                    ScrollView([.horizontal, .vertical]) {
                        Text(highlightedAttributedText)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 420)
                    .pulseBlock()
                }
            } else {
                Text("无内容")
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 11)
            }
        }
    }

    private var displayedText: String {
        guard let data, !data.isEmpty else { return "" }
        switch mode {
        case .pretty:
            return prettyJSONText ?? rawText ?? JSONFormatter.hexDump(data)
        case .raw:
            return rawText ?? JSONFormatter.hexDump(data)
        case .hex:
            return JSONFormatter.hexDump(data)
        }
    }

    private var matchCount: Int {
        let needle = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return 0 }
        let text = displayedText
        var count = 0
        var range = text.startIndex..<text.endIndex
        while let found = text.range(of: needle, options: .caseInsensitive, range: range) {
            count += 1
            range = found.upperBound..<text.endIndex
        }
        return count
    }

    private var highlightedAttributedText: AttributedString {
        let text = displayedText
        var attr = AttributedString(text)

        // Subtle JSON syntax tinting when in Pretty JSON mode (kept fast for <= 64 KB)
        if mode == .pretty, prettyJSONText != nil, text.count <= 65_536 {
            applyJSONSyntaxColors(to: &attr, source: text)
        }

        // Highlight search keyword matches
        let needle = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !needle.isEmpty {
            var searchStart = text.startIndex
            while let found = text.range(of: needle, options: .caseInsensitive, range: searchStart..<text.endIndex) {
                if let attrRange = Range(found, in: attr) {
                    attr[attrRange].backgroundColor = Color.yellow.opacity(0.45)
                    attr[attrRange].foregroundColor = .primary
                }
                searchStart = found.upperBound
            }
        }

        return attr
    }

    private func applyJSONSyntaxColors(to attr: inout AttributedString, source: String) {
        let nsText = source as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        // JSON Keys: `"key" :`
        if let keyRegex = try? NSRegularExpression(pattern: "\"([^\"\\\\]|\\\\.)*\"(?=\\s*:)") {
            for match in keyRegex.matches(in: source, range: fullRange) {
                if let strRange = Range(match.range, in: source),
                   let attrRange = Range(strRange, in: attr) {
                    attr[attrRange].foregroundColor = PulseTheme.accent
                }
            }
        }

        // JSON String values: `: "value"`
        if let strRegex = try? NSRegularExpression(pattern: "(?<=:\\s)\"([^\"\\\\]|\\\\.)*\"") {
            for match in strRegex.matches(in: source, range: fullRange) {
                if let strRange = Range(match.range, in: source),
                   let attrRange = Range(strRange, in: attr) {
                    attr[attrRange].foregroundColor = Color(red: 0.06, green: 0.56, blue: 0.36)
                }
            }
        }

        // JSON Numbers & Booleans
        if let numRegex = try? NSRegularExpression(pattern: "(?<=:\\s)(-?\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?|true|false|null)\\b") {
            for match in numRegex.matches(in: source, range: fullRange) {
                if let strRange = Range(match.range, in: source),
                   let attrRange = Range(strRange, in: attr) {
                    attr[attrRange].foregroundColor = Color(red: 0.78, green: 0.36, blue: 0.04)
                }
            }
        }
    }
}

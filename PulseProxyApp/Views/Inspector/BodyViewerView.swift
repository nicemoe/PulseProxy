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
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                if let data, !data.isEmpty {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                if let data, !data.isEmpty, !isImage {
                    Picker("格式", selection: $mode) {
                        ForEach(Mode.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 170)

                    Button {
                        UIPasteboard.general.string = displayedText
                        onCopy?("已复制内容")
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.caption)
                    }
                    .padding(.leading, 4)
                }
            }

            if let data, !data.isEmpty {
                if isImage, let uiImage = UIImage(data: data) {
                    VStack(spacing: 8) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 260)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Text("\(Int(uiImage.size.width)) × \(Int(uiImage.size.height)) px")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(14)
                    .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    // Inline body keyword search bar
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("在 Body 中搜索关键词…", text: $searchText)
                            .font(.system(size: 12, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !searchText.isEmpty {
                            Text("\(matchCount) 处")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(PulseTheme.accent)
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                    ScrollView([.horizontal, .vertical]) {
                        Text(highlightedAttributedText)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .frame(maxHeight: 420)
                    .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            } else {
                Text("无 Body 数据")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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

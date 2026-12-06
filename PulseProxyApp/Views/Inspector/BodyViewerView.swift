import SwiftUI
import UIKit

/// Smooth, async-rendered payload viewer supporting Pretty JSON, Raw Text, Hex Dump,
/// Image preview, and in-body keyword search without blocking the main thread or
/// fighting the outer ScrollView.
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

    private static let previewCharLimit = 24_000
    private static let syntaxHighlightLimit = 32_768
    private static let chunkLineCount = 60

    private static let keyRegex = try? NSRegularExpression(pattern: "\"([^\"\\\\]|\\\\.)*\"(?=\\s*:)")
    private static let strRegex = try? NSRegularExpression(pattern: "(?<=:\\s)\"([^\"\\\\]|\\\\.)*\"")
    private static let numRegex = try? NSRegularExpression(pattern: "(?<=:\\s)(-?\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?|true|false|null)\\b")

    @State private var mode: Mode = .pretty
    @State private var searchText = ""
    @State private var showFullText = false

    @State private var fullPlainText: String = ""
    @State private var renderedChunks: [AttributedString] = []
    @State private var isTruncated = false
    @State private var matchCount = 0
    @State private var isRendering = false
    @State private var decodedImage: UIImage?

    private var isImage: Bool {
        contentType?.lowercased().hasPrefix("image/") == true
    }

    private var renderKey: String {
        let len = data?.count ?? 0
        return "\(len)|\(mode.rawValue)|\(searchText)|\(showFullText)"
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
                        let copyText = fullPlainText.isEmpty ? (String(data: data, encoding: .utf8) ?? JSONFormatter.hexDump(data)) : fullPlainText
                        UIPasteboard.general.string = copyText
                        onCopy?("已复制内容")
                    }
                }
            }
            .padding(.horizontal, 4)

            if let data, !data.isEmpty {
                if isImage, let uiImage = decodedImage {
                    VStack(spacing: 8) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 260)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        Text("\(Int(uiImage.size.width)) × \(Int(uiImage.size.height)) px")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(PulseTheme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .pulseBlock(padding: 14)
                } else {
                    HStack(spacing: 6) {
                        ForEach(Mode.allCases) { m in
                            PulseChip(title: m.rawValue, active: mode == m) {
                                mode = m
                                showFullText = false
                            }
                        }
                        Spacer(minLength: 0)
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.footnote)
                            .foregroundStyle(PulseTheme.inkSecondary)
                        TextField("在内容中搜索", text: $searchText)
                            .font(.system(size: 13.5, design: .monospaced))
                            .foregroundStyle(PulseTheme.ink)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !searchText.isEmpty {
                            Text("\(matchCount) 处")
                                .font(.footnote)
                                .monospacedDigit()
                                .foregroundStyle(PulseTheme.inkSecondary)
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.footnote)
                                    .foregroundStyle(PulseTheme.inkTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .pulseInput()

                    VStack(alignment: .leading, spacing: 0) {
                        if isRendering && renderedChunks.isEmpty {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("正在解析内容…")
                                    .font(.footnote)
                                    .foregroundStyle(PulseTheme.inkSecondary)
                            }
                            .padding(.vertical, 8)
                        } else {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(renderedChunks.enumerated()), id: \.offset) { _, chunk in
                                    Text(chunk)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(PulseTheme.ink)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .textSelection(.enabled)
                        }

                        if isTruncated {
                            PulseDivider()
                                .padding(.vertical, 10)
                            HStack {
                                Text("为保证流畅仅预览前 \(Self.previewCharLimit / 1000)K 字符")
                                    .font(.caption)
                                    .foregroundStyle(PulseTheme.inkSecondary)
                                Spacer(minLength: 8)
                                PulseLinkButton(title: "展开全部") {
                                    showFullText = true
                                }
                            }
                        }
                    }
                    .pulseBlock()
                }
            } else {
                Text("无内容")
                    .font(.subheadline)
                    .foregroundStyle(PulseTheme.inkTertiary)
                    .padding(.vertical, 11)
            }
        }
        .task(id: renderKey) {
            await prepareContent()
        }
    }

    private func prepareContent() async {
        guard let data, !data.isEmpty else {
            fullPlainText = ""
            renderedChunks = []
            isTruncated = false
            matchCount = 0
            decodedImage = nil
            return
        }

        if isImage {
            let img = await Task.detached(priority: .userInitiated) {
                UIImage(data: data)
            }.value
            decodedImage = img
            return
        }

        isRendering = true
        let currentMode = mode
        let currentNeedle = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let expandAll = showFullText

        let result = await Task.detached(priority: .userInitiated) { () -> (String, [AttributedString], Bool, Int) in
            let prettyJSON: String? = (currentMode == .pretty) ? JSONFormatter.prettyPrint(data) : nil
            let fullText: String
            switch currentMode {
            case .pretty:
                fullText = prettyJSON ?? String(data: data, encoding: .utf8) ?? JSONFormatter.hexDump(data)
            case .raw:
                fullText = String(data: data, encoding: .utf8) ?? JSONFormatter.hexDump(data)
            case .hex:
                fullText = JSONFormatter.hexDump(data)
            }

            let count: Int
            if currentNeedle.isEmpty {
                count = 0
            } else {
                var c = 0
                var range = fullText.startIndex..<fullText.endIndex
                while let found = fullText.range(of: currentNeedle, options: .caseInsensitive, range: range) {
                    c += 1
                    range = found.upperBound..<fullText.endIndex
                }
                count = c
            }

            let truncated = !expandAll && fullText.count > Self.previewCharLimit
            let visibleText: String
            if truncated {
                let endIdx = fullText.index(fullText.startIndex, offsetBy: Self.previewCharLimit)
                visibleText = String(fullText[..<endIdx])
            } else {
                visibleText = fullText
            }

            let applySyntax = (currentMode == .pretty && prettyJSON != nil && visibleText.count <= Self.syntaxHighlightLimit)
            let chunks = Self.buildAttributedChunks(
                from: visibleText,
                applyJSONSyntax: applySyntax,
                needle: currentNeedle
            )
            return (fullText, chunks, truncated, count)
        }.value

        guard !Task.isCancelled else { return }
        fullPlainText = result.0
        renderedChunks = result.1
        isTruncated = result.2
        matchCount = result.3
        isRendering = false
    }

    private static func buildAttributedChunks(
        from source: String,
        applyJSONSyntax: Bool,
        needle: String
    ) -> [AttributedString] {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        var result: [AttributedString] = []
        result.reserveCapacity((lines.count / chunkLineCount) + 1)

        var idx = 0
        while idx < lines.count {
            let end = min(idx + chunkLineCount, lines.count)
            let sliceText = lines[idx..<end].joined(separator: "\n")
            var attr = AttributedString(sliceText)

            if applyJSONSyntax {
                applyJSONSyntaxColors(to: &attr, source: sliceText)
            }

            if !needle.isEmpty {
                var searchStart = sliceText.startIndex
                while let found = sliceText.range(of: needle, options: .caseInsensitive, range: searchStart..<sliceText.endIndex) {
                    if let attrRange = Range(found, in: attr) {
                        attr[attrRange].backgroundColor = Color.yellow.opacity(0.45)
                        attr[attrRange].foregroundColor = PulseTheme.ink
                    }
                    searchStart = found.upperBound
                }
            }

            result.append(attr)
            idx = end
        }
        return result
    }

    private static func applyJSONSyntaxColors(to attr: inout AttributedString, source: String) {
        let nsText = source as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        if let keyRegex {
            for match in keyRegex.matches(in: source, range: fullRange) {
                if let strRange = Range(match.range, in: source),
                   let attrRange = Range(strRange, in: attr) {
                    attr[attrRange].foregroundColor = PulseTheme.accent
                }
            }
        }

        if let strRegex {
            for match in strRegex.matches(in: source, range: fullRange) {
                if let strRange = Range(match.range, in: source),
                   let attrRange = Range(strRange, in: attr) {
                    attr[attrRange].foregroundColor = Color(red: 0.06, green: 0.56, blue: 0.36)
                }
            }
        }

        if let numRegex {
            for match in numRegex.matches(in: source, range: fullRange) {
                if let strRange = Range(match.range, in: source),
                   let attrRange = Range(strRange, in: attr) {
                    attr[attrRange].foregroundColor = Color(red: 0.78, green: 0.36, blue: 0.04)
                }
            }
        }
    }
}

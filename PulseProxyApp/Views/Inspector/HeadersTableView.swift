import SwiftUI
import UIKit

struct HeadersTableView: View {
    let title: String
    let headers: [HTTPHeaderField]
    var onCopy: ((String) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                PulseSectionHeader(title: title, trailing: "\(headers.count)")
                if !headers.isEmpty {
                    PulseLinkButton(title: "复制") {
                        let all = headers.map { "\($0.name): \($0.value)" }.joined(separator: "\n")
                        UIPasteboard.general.string = all
                        onCopy?("已复制\(title)")
                    }
                }
            }
            .padding(.horizontal, 4)

            if headers.isEmpty {
                Text("无")
                    .font(.subheadline)
                    .foregroundStyle(PulseTheme.inkTertiary)
                    .padding(.vertical, 11)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(headers.enumerated()), id: \.element.id) { index, header in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(header.name)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(PulseTheme.inkSecondary)
                            Text(header.value)
                                .font(.system(size: 13.5, design: .monospaced))
                                .foregroundStyle(PulseTheme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button {
                                UIPasteboard.general.string = header.value
                                onCopy?("已复制 \(header.name) 的值")
                            } label: {
                                Label("复制值", systemImage: "doc.on.doc")
                            }
                            Button {
                                UIPasteboard.general.string = "\(header.name): \(header.value)"
                                onCopy?("已复制 \(header.name)")
                            } label: {
                                Label("复制整行", systemImage: "text.alignleft")
                            }
                        }

                        if index < headers.count - 1 {
                            PulseDivider()
                        }
                    }
                }
            }
        }
    }
}

struct QueryParamsTableView: View {
    let items: [URLQueryItem]

    var body: some View {
        if !items.isEmpty {
            PulseSection(title: "Query 参数", trailing: "\(items.count)") {
                PulseKeyValueList(pairs: items.map { ($0.name, $0.value ?? "") })
            }
        }
    }
}

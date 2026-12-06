import SwiftUI
import UIKit

struct HeadersTableView: View {
    let title: String
    let headers: [HTTPHeaderField]
    var onCopy: ((String) -> Void)? = nil

    var body: some View {
        PulseSection(title: title, trailing: "\(headers.count)") {
            if headers.isEmpty {
                Text("无")
                    .font(.subheadline)
                    .foregroundStyle(PulseTheme.inkTertiary)
                    .padding(.vertical, 11)
            } else {
                PulseGroup {
                    ForEach(Array(headers.enumerated()), id: \.element.id) { index, header in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(header.name)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(PulseTheme.inkSecondary)
                            Text(header.value)
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundStyle(PulseTheme.ink)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                        .onLongPressGesture {
                            UIPasteboard.general.string = "\(header.name): \(header.value)"
                            onCopy?("已复制 \(header.name)")
                        }

                        if index < headers.count - 1 {
                            PulseDivider(leadingInset: 14)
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

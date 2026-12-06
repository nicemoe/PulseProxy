import SwiftUI
import UIKit

struct HeadersTableView: View {
    let title: String
    let headers: [HTTPHeaderField]
    var onCopy: ((String) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(headers.count)")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }

            if headers.isEmpty {
                Text("无")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(headers.enumerated()), id: \.element.id) { index, header in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(header.name)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(PulseTheme.accent)
                            Text(header.value)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                        .onLongPressGesture {
                            UIPasteboard.general.string = "\(header.name): \(header.value)"
                            onCopy?("已复制 \(header.name)")
                        }

                        if index < headers.count - 1 {
                            Divider().padding(.leading, 12)
                        }
                    }
                }
                .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}

struct QueryParamsTableView: View {
    let items: [URLQueryItem]

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Query 参数")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(items.count)")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }

                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        HStack(alignment: .top, spacing: 10) {
                            Text(item.name)
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 8)
                            Text(item.value ?? "")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.trailing)
                                .textSelection(.enabled)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)

                        if index < items.count - 1 {
                            Divider().padding(.leading, 12)
                        }
                    }
                }
                .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}

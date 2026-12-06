import SwiftUI

struct FlowRowView: View {
    let flow: CapturedFlow
    var matchContext: (label: String, snippet: String)? = nil
    var isReplaying: Bool = false

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Line 1: Method + Status + Host + Timing
            HStack(spacing: 6) {
                MethodBadge(method: flow.method)
                StatusBadge(code: flow.statusCode, errorMessage: flow.errorMessage)

                if flow.isHTTPS {
                    Image(systemName: flow.isDecrypted ? "lock.open.fill" : "lock.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(flow.isDecrypted ? Color.green : Color.secondary)
                }

                Text(flow.host)
                    .font(.system(.subheadline, design: .default).weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 4)

                if isReplaying {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Text(flow.formattedDuration)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            // Line 2: Path + Metadata pills
            HStack(spacing: 6) {
                Text(flow.displayPath)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 6)

                if flow.isReplayed {
                    TagPill(text: "重放", color: PulseTheme.accent)
                }
                if let ct = flow.shortContentType {
                    TagPill(text: ct)
                }
                if flow.responseBodySize > 0 {
                    Text(flow.formattedResponseSize)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                Text(Self.timeFormatter.string(from: flow.createdAt))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }

            // Optional search match preview
            if let matchContext {
                HStack(spacing: 6) {
                    Text(matchContext.label)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(PulseTheme.accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(PulseTheme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 4))
                    Text(matchContext.snippet)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.top, 1)
            } else if let errorMessage = flow.errorMessage {
                Text(errorMessage.split(separator: "\n").first.map(String.init) ?? errorMessage)
                    .font(.caption2)
                    .foregroundStyle(flow.isPinningFailure ? .orange : .red)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

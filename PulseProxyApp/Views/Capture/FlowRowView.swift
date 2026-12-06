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
        VStack(alignment: .leading, spacing: 4) {
            // Line 1: Method + Status + Host + Timing
            HStack(spacing: 8) {
                MethodBadge(method: flow.method)
                StatusBadge(code: flow.statusCode, errorMessage: flow.errorMessage)

                Text(flow.host)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if flow.isHTTPS && !flow.isDecrypted {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }

                Spacer(minLength: 4)

                if isReplaying {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Text(flow.formattedDuration)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            // Line 2: Path + quiet metadata
            HStack(spacing: 8) {
                Text(flow.displayPath)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 6)

                if flow.isReplayed {
                    Text("重放")
                        .font(.caption2)
                        .foregroundStyle(PulseTheme.accent)
                }
                if let ct = flow.shortContentType {
                    Text(ct)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                if flow.responseBodySize > 0 {
                    Text(flow.formattedResponseSize)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
                Text(Self.timeFormatter.string(from: flow.createdAt))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }

            // Optional search match preview
            if let matchContext {
                HStack(spacing: 6) {
                    Text(matchContext.label)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(PulseTheme.accent)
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
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

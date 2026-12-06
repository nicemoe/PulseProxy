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
            HStack(spacing: 7) {
                MethodBadge(method: flow.method)
                StatusBadge(code: flow.statusCode, errorMessage: flow.errorMessage)

                Text(flow.host)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(PulseTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if flow.isHTTPS && !flow.isDecrypted {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(PulseTheme.inkTertiary)
                }

                Spacer(minLength: 4)

                if isReplaying {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Text(flow.formattedDuration)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(PulseTheme.inkSecondary)
                }
            }

            // Line 2: Path + quiet metadata
            HStack(spacing: 8) {
                Text(flow.displayPath)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(PulseTheme.inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 6)

                if flow.isReplayed {
                    Text("重放")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(PulseTheme.accent)
                }
                if let ct = flow.shortContentType {
                    Text(ct)
                        .font(.system(size: 11.5))
                        .foregroundStyle(PulseTheme.inkTertiary)
                }
                if flow.responseBodySize > 0 {
                    Text(flow.formattedResponseSize)
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(PulseTheme.inkTertiary)
                }
                Text(Self.timeFormatter.string(from: flow.createdAt))
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(PulseTheme.inkTertiary)
            }

            // Optional search match preview
            if let matchContext {
                HStack(spacing: 6) {
                    Text(matchContext.label)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(PulseTheme.accent)
                    Text(matchContext.snippet)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(PulseTheme.inkSecondary)
                        .lineLimit(1)
                }
                .padding(.top, 1)
            } else if let errorMessage = flow.errorMessage {
                Text(errorMessage.split(separator: "\n").first.map(String.init) ?? errorMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(flow.isPinningFailure ? Color.orange : Color.red)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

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
        VStack(alignment: .leading, spacing: 4.5) {
            // Line 1: Light Method + Status + Slim Host + Quiet Timing
            HStack(spacing: 6) {
                MethodBadge(method: flow.method)
                if let code = flow.statusCode {
                    StatusBadge(code: code, errorMessage: nil)
                }

                Text(flow.host)
                    .font(.system(size: 14.5, weight: .regular))
                    .foregroundStyle(PulseTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if flow.isHTTPS && !flow.isDecrypted {
                    Image(systemName: "lock")
                        .font(.system(size: 9.5, weight: .regular))
                        .foregroundStyle(PulseTheme.inkTertiary)
                }

                Spacer(minLength: 4)

                if isReplaying {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Text(flow.formattedDuration)
                        .font(.system(size: 11.5, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(PulseTheme.inkTertiary)
                }
            }

            // Line 2: Clean sans-serif Path (no thick SF Mono!) + quiet metadata
            HStack(spacing: 7) {
                Text(flow.displayPath)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(PulseTheme.inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 6)

                if flow.isReplayed {
                    Text("重放")
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(PulseTheme.accent)
                }
                if let ct = flow.shortContentType {
                    Text(ct)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(PulseTheme.inkTertiary)
                }
                if flow.responseBodySize > 0 {
                    Text(flow.formattedResponseSize)
                        .font(.system(size: 11, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(PulseTheme.inkTertiary)
                }
                Text(Self.timeFormatter.string(from: flow.createdAt))
                    .font(.system(size: 11, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(PulseTheme.inkTertiary)
            }

            if let matchContext {
                HStack(spacing: 6) {
                    Text(matchContext.label)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PulseTheme.accent)
                    Text(matchContext.snippet)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(PulseTheme.inkSecondary)
                        .lineLimit(1)
                }
                .padding(.top, 1)
            }
        }
        .padding(.vertical, 2.5)
        .contentShape(Rectangle())
    }
}

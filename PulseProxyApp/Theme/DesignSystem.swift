import SwiftUI

// MARK: - Tokens
//
// One visual language for every screen:
//  - white page, 20pt side margins
//  - gray footnote section headers, hairline-separated rows
//  - big rounded numbers for key figures
//  - monochrome chips for filters / tabs
//  - accent-colored text links for actions (no colored button blocks)
//  - gray blocks only for code, inputs and notices

enum PulseTheme {
    static let accent = Color(red: 0.15, green: 0.39, blue: 0.92)
    static let live = Color(red: 0.08, green: 0.68, blue: 0.44)
    static let surface = Color(.secondarySystemBackground)
    static let background = Color(.systemBackground)
    static let hairline = Color(.separator).opacity(0.45)
    static let inset: CGFloat = 20

    static func methodColor(_ method: String) -> Color {
        switch method.uppercased() {
        case "GET": return Color(red: 0.06, green: 0.60, blue: 0.42)
        case "POST": return Color(red: 0.15, green: 0.39, blue: 0.92)
        case "PUT": return Color(red: 0.85, green: 0.47, blue: 0.02)
        case "PATCH": return Color(red: 0.55, green: 0.30, blue: 0.88)
        case "DELETE": return Color(red: 0.86, green: 0.19, blue: 0.24)
        default: return Color.secondary
        }
    }

    static func statusColor(_ code: Int?, hasError: Bool = false) -> Color {
        if hasError { return Color(red: 0.86, green: 0.19, blue: 0.24) }
        guard let code else { return .secondary }
        switch code {
        case 200..<300: return Color(red: 0.06, green: 0.60, blue: 0.42)
        case 300..<400: return Color(red: 0.15, green: 0.39, blue: 0.92)
        case 400..<500: return Color(red: 0.85, green: 0.47, blue: 0.02)
        case 500..<600: return Color(red: 0.86, green: 0.19, blue: 0.24)
        default: return .secondary
        }
    }
}

// MARK: - Badges

struct MethodBadge: View {
    let method: String

    var body: some View {
        Text(method.uppercased())
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(PulseTheme.methodColor(method))
    }
}

struct StatusBadge: View {
    let code: Int?
    let errorMessage: String?

    var body: some View {
        let isError = errorMessage != nil && code == nil
        Text(code.map(String.init) ?? (isError ? "ERR" : "···"))
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(PulseTheme.statusColor(code, hasError: isError))
    }
}

struct TagPill: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .overlay(Capsule().strokeBorder(color.opacity(0.35), lineWidth: 0.5))
    }
}

// MARK: - Structure

struct PulseSectionHeader: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing).monospacedDigit()
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .textCase(nil)
    }
}

/// Header + content, used in scroll-view (non-List) screens.
struct PulseSection<Content: View>: View {
    let title: String
    var trailing: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            PulseSectionHeader(title: title, trailing: trailing)
                .padding(.bottom, 2)
            content
        }
    }
}

struct PulseDivider: View {
    var leadingInset: CGFloat = 0

    var body: some View {
        Rectangle()
            .fill(PulseTheme.hairline)
            .frame(height: 0.5)
            .padding(.leading, leadingInset)
    }
}

/// Whisper-light tonal rounded container for settings groups, control panels, and composer blocks.
struct PulseGroup<Content: View>: View {
    var cornerRadius: CGFloat = 14
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            PulseTheme.surface,
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }
}

struct PulseKeyValueRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(.subheadline, design: .monospaced))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .padding(.vertical, 11)
    }
}

/// Key/value rows separated by hairlines.
struct PulseKeyValueList: View {
    let pairs: [(String, String)]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(pairs.enumerated()), id: \.offset) { index, pair in
                PulseKeyValueRow(label: pair.0, value: pair.1)
                if index < pairs.count - 1 {
                    PulseDivider()
                }
            }
        }
    }
}

// MARK: - Controls

/// Monochrome chip: gray when off, solid primary when on. Used for filters and tabs everywhere.
struct PulseChip: View {
    let title: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(active ? Color(.systemBackground) : Color.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? Color.primary : PulseTheme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Accent text action. The only action style besides the power switch and the send button.
struct PulseLinkButton: View {
    let title: String
    var systemImage: String? = nil
    var color: Color = PulseTheme.accent
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
            }
            .font(.subheadline)
            .foregroundStyle(color)
        }
        .buttonStyle(.plain)
    }
}

/// Solid capsule for the primary action on a screen (e.g. Send / Start).
struct PulsePrimaryButton: View {
    let title: String
    var systemImage: String? = nil
    var fill: Color = .primary
    var foreground: Color = Color(.systemBackground)
    var isLoading: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isLoading {
                    ProgressView()
                        .tint(foreground)
                        .controlSize(.mini)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .semibold))
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(fill, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Big rounded number with a small caption, as on the capture screen.
struct PulseMetric: View {
    let value: String
    let label: String
    var color: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Tinted notice for errors / warnings (color only because it carries meaning).
struct PulseNotice<Extra: View>: View {
    let systemImage: String
    let text: String
    var tint: Color = .red
    @ViewBuilder var extra: Extra

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: systemImage)
                    .foregroundStyle(tint)
                Text(text)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(tint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            extra
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

extension PulseNotice where Extra == EmptyView {
    init(systemImage: String, text: String, tint: Color = .red) {
        self.systemImage = systemImage
        self.text = text
        self.tint = tint
        self.extra = EmptyView()
    }
}

// MARK: - Legacy helpers kept for compatibility

/// Flat gray block.
struct MinimalistCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content.pulseBlock(padding: 16)
    }
}

struct ToastBanner: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.footnote.weight(.medium))
            .foregroundStyle(Color(.systemBackground))
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.primary.opacity(0.88), in: Capsule())
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Settings-style row label: small gray symbol + title.
struct SettingRowLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(.secondary)
                .frame(width: 22)
            Text(title)
                .foregroundStyle(.primary)
        }
    }
}

// MARK: - Modifiers

extension View {
    /// Plain white list, used by every list screen.
    func pulseListStyle() -> some View {
        self
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(PulseTheme.background)
    }

    /// Standard list row: 20pt side margins, full-width hairline separator.
    func pulseListRow(vertical: CGFloat = 10) -> some View {
        self
            .listRowInsets(EdgeInsets(top: vertical, leading: PulseTheme.inset, bottom: vertical, trailing: PulseTheme.inset))
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }

    /// Gray rounded block for code, previews and grouped content.
    func pulseBlock(padding: CGFloat = 12) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// Gray rounded input field.
    func pulseInput() -> some View {
        self
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

import SwiftUI
import UIKit

// MARK: - Tokens
//
// Cohesive airy minimalist palette:
//  - Clear Sky Blue accent for active controls, tabs, and primary actions
//  - Soft Charcoal-Slate ink instead of harsh pure #000000
//  - Crisp white canvas with whisper-light cool-neutral (#F6F7FA) rounded groups
//  - Refined emerald green reserved for live capture & trusted/2xx status

enum PulseTheme {
    private static func dynamic(light: (CGFloat, CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat, CGFloat)) -> Color {
        Color(UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
    }

    /// Clear Sky Blue — primary brand accent.
    static let accent = dynamic(
        light: (0.23, 0.43, 0.96, 1.0), // #3B6EF5
        dark:  (0.36, 0.55, 1.00, 1.0)  // #5C8BFF
    )

    /// Refined emerald green — running capture, trusted cert, enabled toggles.
    static let live = dynamic(
        light: (0.08, 0.68, 0.44, 1.0), // #14AD70
        dark:  (0.16, 0.79, 0.54, 1.0)  // #2AC989
    )

    /// Soft Charcoal-Slate primary text (gentler than stark #000000).
    static let ink = dynamic(
        light: (0.18, 0.21, 0.27, 1.0), // #2E3545
        dark:  (0.91, 0.93, 0.95, 1.0)  // #E8ECF2
    )

    /// Calm cool-gray secondary text.
    static let inkSecondary = dynamic(
        light: (0.43, 0.47, 0.53, 1.0), // #6E7787
        dark:  (0.61, 0.64, 0.71, 1.0)  // #9BA4B5
    )

    /// Quiet tertiary metadata ink.
    static let inkTertiary = dynamic(
        light: (0.62, 0.65, 0.71, 1.0), // #9EA7B5
        dark:  (0.42, 0.45, 0.52, 1.0)  // #6B7485
    )

    /// Whisper-light cool neutral surface for inputs, code blocks, and inactive chips.
    static let surface = dynamic(
        light: (0.965, 0.970, 0.980, 1.0), // #F6F7FA
        dark:  (0.110, 0.122, 0.149, 1.0)  // #1C1F26
    )

    /// Crisp pure white page canvas for content & list screens.
    static let background = dynamic(
        light: (1.00, 1.00, 1.00, 1.0),    // #FFFFFF
        dark:  (0.067, 0.075, 0.094, 1.0)  // #111318
    )

    /// Whisper-light canvas for Settings screens (paired with crisp white `card` groups).
    static let groupedBackground = dynamic(
        light: (0.969, 0.973, 0.982, 1.0), // #F7F8FA
        dark:  (0.067, 0.075, 0.094, 1.0)  // #111318
    )

    /// Crisp elevated surface inside `groupedBackground` (pure white in light mode).
    static let card = dynamic(
        light: (1.00, 1.00, 1.00, 1.0),    // #FFFFFF
        dark:  (0.118, 0.129, 0.157, 1.0)  // #1E2128
    )

    /// Delicate cool hairline divider.
    static let hairline = dynamic(
        light: (0.18, 0.21, 0.27, 0.08),
        dark:  (0.91, 0.93, 0.95, 0.10)
    )

    static let inset: CGFloat = 15

    static func methodColor(_ method: String) -> Color {
        switch method.uppercased() {
        case "GET": return Color(red: 0.08, green: 0.62, blue: 0.44)
        case "POST": return accent
        case "PUT": return Color(red: 0.85, green: 0.48, blue: 0.06)
        case "PATCH": return Color(red: 0.54, green: 0.34, blue: 0.88)
        case "DELETE": return Color(red: 0.86, green: 0.24, blue: 0.28)
        default: return inkSecondary
        }
    }

    static func statusColor(_ code: Int?, hasError: Bool = false) -> Color {
        if hasError { return Color(red: 0.86, green: 0.24, blue: 0.28) }
        guard let code else { return inkSecondary }
        switch code {
        case 200..<300: return Color(red: 0.08, green: 0.62, blue: 0.44)
        case 300..<400: return accent
        case 400..<500: return Color(red: 0.85, green: 0.48, blue: 0.06)
        case 500..<600: return Color(red: 0.86, green: 0.24, blue: 0.28)
        default: return inkSecondary
        }
    }
}

// MARK: - Badges

struct MethodBadge: View {
    let method: String

    var body: some View {
        let color = PulseTheme.methodColor(method)
        Text(method.uppercased())
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 2)
            .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
    }
}

struct StatusBadge: View {
    let code: Int?
    let errorMessage: String?

    var body: some View {
        let isError = errorMessage != nil && code == nil
        Text(code.map(String.init) ?? (isError ? "ERR" : "···"))
            .font(.system(size: 11, weight: .regular))
            .monospacedDigit()
            .foregroundStyle(PulseTheme.statusColor(code, hasError: isError))
    }
}

struct TagPill: View {
    let text: String
    var color: Color = PulseTheme.inkSecondary

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.10), in: Capsule())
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
        .font(.system(size: 12, weight: .regular))
        .foregroundStyle(PulseTheme.inkTertiary)
        .textCase(nil)
    }
}

/// Header + content, used in scroll-view (non-List) screens.
struct PulseSection<Content: View>: View {
    let title: String
    var trailing: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PulseSectionHeader(title: title, trailing: trailing)
                .padding(.horizontal, 4)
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

/// Clean rounded container: pure white on `groupedBackground` by default (Settings),
/// or soft `surface` when explicitly requested (inputs / code containers).
struct PulseGroup<Content: View>: View {
    var cornerRadius: CGFloat = 14
    var backgroundColor: Color = PulseTheme.card
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            backgroundColor,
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
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(PulseTheme.inkSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 13.5, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(PulseTheme.ink)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .padding(.vertical, 10.5)
    }
}

/// Open key/value rows on pure white, separated by delicate hairlines.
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

/// Soft surface when inactive, light sky-blue tint when active (featherweight, matching Sign).
struct PulseChip: View {
    let title: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: active ? .medium : .regular))
                .foregroundStyle(active ? PulseTheme.accent : PulseTheme.inkSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(
                    active ? PulseTheme.accent.opacity(0.10) : PulseTheme.surface,
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }
}

enum PulseToolbarIconKind {
    case add
    case filter
    case share
    case more
}

/// Borderless 8% soft sky-blue 32×32 circular toolbar button with dead-centered symmetrical 1.55pt linear vector glyphs.
/// Rendered at @3x with `.alwaysOriginal` so SwiftUI `Button`, `Menu`, and `ShareLink` in `ToolbarItem` never strip the circle.
struct PulseToolbarLineIcon: View {
    let kind: PulseToolbarIconKind
    var active: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image(uiImage: Self.renderImage(kind: kind, active: active, isDark: colorScheme == .dark))
            .frame(width: 32, height: 32)
            .contentShape(Circle())
    }

    private static func renderImage(kind: PulseToolbarIconKind, active: Bool, isDark: Bool) -> UIImage {
        let size = CGSize(width: 32, height: 32)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3.0
        format.opaque = false

        let accent = UIColor(red: 0.231, green: 0.431, blue: 0.961, alpha: 1.0) // #3B6EF5
        let circleFill: UIColor = active
            ? accent
            : accent.withAlphaComponent(isDark ? 0.16 : 0.08)
        let strokeColor: UIColor = active ? .white : accent

        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setAllowsAntialiasing(true)
            cg.setShouldAntialias(true)

            // 1. Borderless soft sky-blue circular disc
            cg.setFillColor(circleFill.cgColor)
            cg.fillEllipse(in: CGRect(x: 0, y: 0, width: 32, height: 32))

            // 2. Symmetrical minimalist linear glyph
            strokeColor.setStroke()
            strokeColor.setFill()
            cg.setStrokeColor(strokeColor.cgColor)
            cg.setFillColor(strokeColor.cgColor)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            switch kind {
            case .add:
                // Upright dead-centered "+" (11pt span)
                cg.setLineWidth(1.6)
                cg.move(to: CGPoint(x: 16.0, y: 10.5))
                cg.addLine(to: CGPoint(x: 16.0, y: 21.5))
                cg.move(to: CGPoint(x: 10.5, y: 16.0))
                cg.addLine(to: CGPoint(x: 21.5, y: 16.0))
                cg.strokePath()

            case .filter:
                // Symmetrical dual-track horizontal sliders with hollow circular knobs
                cg.setLineWidth(1.5)
                let minX: CGFloat = 9.5
                let maxX: CGFloat = 22.5
                let knobR: CGFloat = 2.05

                // Top track (y = 12.6, knob at x = 18.2)
                let topY: CGFloat = 12.6
                let topK: CGFloat = 18.2
                cg.move(to: CGPoint(x: minX, y: topY))
                cg.addLine(to: CGPoint(x: topK - knobR, y: topY))
                cg.move(to: CGPoint(x: topK + knobR, y: topY))
                cg.addLine(to: CGPoint(x: maxX, y: topY))
                cg.strokePath()
                cg.strokeEllipse(in: CGRect(x: topK - knobR, y: topY - knobR, width: knobR * 2, height: knobR * 2))

                // Bottom track (y = 19.4, knob at x = 13.8)
                let botY: CGFloat = 19.4
                let botK: CGFloat = 13.8
                cg.move(to: CGPoint(x: minX, y: botY))
                cg.addLine(to: CGPoint(x: botK - knobR, y: botY))
                cg.move(to: CGPoint(x: botK + knobR, y: botY))
                cg.addLine(to: CGPoint(x: maxX, y: botY))
                cg.strokePath()
                cg.strokeEllipse(in: CGRect(x: botK - knobR, y: botY - knobR, width: knobR * 2, height: knobR * 2))

            case .share:
                // Optically centered minimalist export tray + upward arrow
                cg.setLineWidth(1.5)
                // Open U-tray with smooth rounded bottom corners
                let tray = UIBezierPath()
                tray.move(to: CGPoint(x: 10.4, y: 16.6))
                tray.addLine(to: CGPoint(x: 10.4, y: 19.3))
                tray.addQuadCurve(to: CGPoint(x: 12.6, y: 21.5), controlPoint: CGPoint(x: 10.4, y: 21.5))
                tray.addLine(to: CGPoint(x: 19.4, y: 21.5))
                tray.addQuadCurve(to: CGPoint(x: 21.6, y: 19.3), controlPoint: CGPoint(x: 21.6, y: 21.5))
                tray.addLine(to: CGPoint(x: 21.6, y: 16.6))
                tray.lineWidth = 1.5
                tray.lineCapStyle = .round
                tray.lineJoinStyle = .round
                tray.stroke()

                // Upward shaft + chevron
                cg.move(to: CGPoint(x: 16.0, y: 17.6))
                cg.addLine(to: CGPoint(x: 16.0, y: 10.3))
                cg.move(to: CGPoint(x: 13.1, y: 13.1))
                cg.addLine(to: CGPoint(x: 16.0, y: 10.2))
                cg.addLine(to: CGPoint(x: 18.9, y: 13.1))
                cg.strokePath()

            case .more:
                // Three crisp symmetrical horizontal dots
                let r: CGFloat = 1.35
                for cx in [11.3, 16.0, 20.7] as [CGFloat] {
                    cg.fillEllipse(in: CGRect(x: cx - r, y: 16.0 - r, width: r * 2, height: r * 2))
                }
            }
        }
        return img.withRenderingMode(.alwaysOriginal)
    }
}

/// Compact top inline search bar shared across Capture, History, and SessionDetail (aligned with Sign).
struct PulseInlineSearchBar: View {
    @Binding var text: String
    var placeholder: String = "搜索"

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13.5))
                .foregroundStyle(PulseTheme.inkTertiary)

            TextField(placeholder, text: $text)
                .font(.system(size: 14))
                .foregroundStyle(PulseTheme.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13.5))
                        .foregroundStyle(PulseTheme.inkTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7.5)
        .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.horizontal, PulseTheme.inset)
        .padding(.vertical, 7)
        .background(PulseTheme.background)
    }
}

/// Accent text action.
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

/// Solid capsule for the primary action on a screen (e.g. Send / Start / Add).
struct PulsePrimaryButton: View {
    let title: String
    var systemImage: String? = nil
    var fill: Color = PulseTheme.accent
    var foreground: Color = .white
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

/// Rounded number with a quiet caption.
struct PulseMetric: View {
    let value: String
    let label: String
    var color: Color = PulseTheme.ink

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption)
                .foregroundStyle(PulseTheme.inkSecondary)
        }
    }
}

/// Tinted notice for errors / warnings.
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
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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

// MARK: - Helpers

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
            .foregroundStyle(Color.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(PulseTheme.ink.opacity(0.92), in: Capsule())
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

struct SettingRowLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(PulseTheme.inkSecondary)
                .frame(width: 22)
            Text(title)
                .foregroundStyle(PulseTheme.ink)
        }
    }
}

// MARK: - Modifiers

extension View {
    /// Clean white list used by Capture, History, and SessionDetail.
    func pulseListStyle() -> some View {
        self
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(PulseTheme.background)
    }

    /// Clean inset hairline row on pure white (no heavy card box around list items).
    func pulseCleanRow(isLast: Bool = false, vertical: CGFloat = 11) -> some View {
        self
            .listRowInsets(EdgeInsets(top: vertical, leading: PulseTheme.inset, bottom: vertical, trailing: PulseTheme.inset))
            .listRowSeparator(.hidden)
            .listRowBackground(
                PulseTheme.background
                    .overlay(alignment: .bottom) {
                        if !isLast {
                            Rectangle()
                                .fill(PulseTheme.hairline)
                                .frame(height: 0.5)
                                .padding(.horizontal, PulseTheme.inset)
                        }
                    }
            )
    }

    /// Tonal rounded-14 grouped row inside a virtualized List, matching `PulseGroup` visually
    /// while preserving native SwiftUI swipe actions and disclosure chevrons.
    func pulseGroupedRow(isFirst: Bool, isLast: Bool, vertical: CGFloat = 11) -> some View {
        self
            .listRowInsets(EdgeInsets(
                top: vertical,
                leading: PulseTheme.inset + 14,
                bottom: vertical,
                trailing: PulseTheme.inset + 14
            ))
            .listRowSeparator(.hidden)
            .listRowBackground(
                UnevenRoundedRectangle(
                    topLeadingRadius: isFirst ? 14 : 0,
                    bottomLeadingRadius: isLast ? 14 : 0,
                    bottomTrailingRadius: isLast ? 14 : 0,
                    topTrailingRadius: isFirst ? 14 : 0,
                    style: .continuous
                )
                .fill(PulseTheme.surface)
                .padding(.horizontal, PulseTheme.inset)
                .overlay(alignment: .bottom) {
                    if !isLast {
                        Rectangle()
                            .fill(PulseTheme.hairline)
                            .frame(height: 0.5)
                            .padding(.leading, PulseTheme.inset + 14)
                            .padding(.trailing, PulseTheme.inset)
                    }
                }
            )
    }

    /// Soft rounded block for code, previews and grouped content.
    func pulseBlock(padding: CGFloat = 12) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// Soft rounded input field.
    func pulseInput() -> some View {
        self
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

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

    static let inset: CGFloat = 20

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
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 2)
            .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

struct StatusBadge: View {
    let code: Int?
    let errorMessage: String?

    var body: some View {
        let isError = errorMessage != nil && code == nil
        Text(code.map(String.init) ?? (isError ? "ERR" : "···"))
            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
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
        .font(.footnote.weight(.medium))
        .foregroundStyle(PulseTheme.inkSecondary)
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
                .font(.subheadline)
                .foregroundStyle(PulseTheme.inkSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(.subheadline, design: .monospaced))
                .foregroundStyle(PulseTheme.ink)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .padding(.vertical, 11)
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

/// Soft surface when inactive, Clear Sky Blue when active.
struct PulseChip: View {
    let title: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(active ? Color.white : PulseTheme.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? PulseTheme.accent : PulseTheme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Bespoke vector glyph catalog for top-right navigation toolbar medallions.
enum PulseToolbarGlyph {
    case replay
    case filter
    case export
    case more
}

/// Refined porcelain-glass circular toolbar medallion with custom dual-tone vector artwork,
/// keeping every top-right action button cohesive, crisp, and optically balanced across all screens.
struct PulseToolbarCircleIcon: View {
    let glyph: PulseToolbarGlyph
    var active: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            // Base ceramic / active sky-blue disc
            Circle()
                .fill(medallionFill)
                .shadow(color: shadowColor, radius: active ? 5 : 3.5, x: 0, y: active ? 2 : 1.5)

            // Crisp outer rim gradient
            Circle()
                .strokeBorder(borderGradient, lineWidth: active ? 0.8 : 0.9)

            // Delicate top-edge inner specular highlight
            Circle()
                .inset(by: 0.9)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(active ? 0.30 : (colorScheme == .dark ? 0.14 : 0.85)),
                            Color.white.opacity(0.0)
                        ],
                        startPoint: .top,
                        endPoint: .center
                    ),
                    lineWidth: 0.65
                )

            // Custom-drawn dual-tone vector glyph (18×18 optical canvas inside 34×34 medallion)
            PulseToolbarGlyphView(glyph: glyph, active: active)
                .frame(width: 18, height: 18)
        }
        .frame(width: 34, height: 34)
        .contentShape(Circle())
    }

    private var medallionFill: LinearGradient {
        if active {
            return LinearGradient(
                colors: [
                    Color(red: 0.31, green: 0.52, blue: 1.00),
                    Color(red: 0.17, green: 0.37, blue: 0.92)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        if colorScheme == .dark {
            return LinearGradient(
                colors: [
                    Color(red: 0.155, green: 0.178, blue: 0.235),
                    Color(red: 0.112, green: 0.128, blue: 0.172)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            colors: [
                Color.white,
                Color(red: 0.935, green: 0.957, blue: 1.00)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var borderGradient: LinearGradient {
        if active {
            return LinearGradient(
                colors: [Color.white.opacity(0.28), Color.black.opacity(0.08)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        if colorScheme == .dark {
            return LinearGradient(
                colors: [PulseTheme.accent.opacity(0.32), PulseTheme.accent.opacity(0.12)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            colors: [PulseTheme.accent.opacity(0.22), PulseTheme.accent.opacity(0.10)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var shadowColor: Color {
        if active {
            return PulseTheme.accent.opacity(0.30)
        }
        return colorScheme == .dark
            ? Color.black.opacity(0.30)
            : PulseTheme.accent.opacity(0.10)
    }
}

private struct PulseToolbarGlyphView: View {
    let glyph: PulseToolbarGlyph
    let active: Bool

    var body: some View {
        let primary: Color = active ? .white : PulseTheme.accent
        let softFill: Color = active ? Color.white.opacity(0.28) : PulseTheme.accent.opacity(0.18)
        let mutedStroke: Color = active ? Color.white.opacity(0.45) : PulseTheme.accent.opacity(0.38)

        Canvas { context, size in
            let w = size.width
            let h = size.height
            let sx = w / 18.0
            let sy = h / 18.0
            context.scaleBy(x: sx, y: sy)

            let roundStyle = StrokeStyle(lineWidth: 1.65, lineCap: .round, lineJoin: .round)

            switch glyph {
            case .replay:
                let center = CGPoint(x: 9.0, y: 9.0)
                let radius: CGFloat = 6.0

                // Soft central pulse halo + precision core dot
                let haloRect = CGRect(x: 9.0 - 3.2, y: 9.0 - 3.2, width: 6.4, height: 6.4)
                context.fill(Path(ellipseIn: haloRect), with: .color(softFill))
                let coreRect = CGRect(x: 9.0 - 1.55, y: 9.0 - 1.55, width: 3.1, height: 3.1)
                context.fill(Path(ellipseIn: coreRect), with: .color(primary))

                // Smooth 290° clockwise orbital arc (14° → 304° in y-down space, sampled for zero clockwise-flag ambiguity)
                var arc = Path()
                let startDeg = 14.0
                let endDeg = 304.0
                let steps = 56
                for i in 0...steps {
                    let deg = startDeg + (endDeg - startDeg) * Double(i) / Double(steps)
                    let rad = deg * Double.pi / 180.0
                    let pt = CGPoint(
                        x: center.x + radius * CGFloat(cos(rad)),
                        y: center.y + radius * CGFloat(sin(rad))
                    )
                    if i == 0 {
                        arc.move(to: pt)
                    } else {
                        arc.addLine(to: pt)
                    }
                }
                context.stroke(arc, with: .color(primary), style: roundStyle)

                // Sculpted dart arrowhead tangent to arc end (304°)
                let endRad = 304.0 * Double.pi / 180.0
                let ex = 9.0 + Double(radius) * cos(endRad)
                let ey = 9.0 + Double(radius) * sin(endRad)
                let dirRad = (304.0 + 96.0) * Double.pi / 180.0 // slight inward hug
                let dx = cos(dirRad)
                let dy = sin(dirRad)
                let nx = -dy
                let ny = dx

                let tip = CGPoint(x: ex + dx * 2.15, y: ey + dy * 2.15)
                let backL = CGPoint(x: ex - dx * 2.05 + nx * 2.15, y: ey - dy * 2.05 + ny * 2.15)
                let backR = CGPoint(x: ex - dx * 2.05 - nx * 2.15, y: ey - dy * 2.05 - ny * 2.15)
                let notch = CGPoint(x: ex - dx * 1.15, y: ey - dy * 1.15)

                var head = Path()
                head.move(to: tip)
                head.addLine(to: backL)
                head.addLine(to: notch)
                head.addLine(to: backR)
                head.closeSubpath()

                context.fill(head, with: .color(primary))
                context.stroke(
                    head,
                    with: .color(primary),
                    style: StrokeStyle(lineWidth: 0.75, lineCap: .round, lineJoin: .round)
                )

            case .filter:
                // Precision dual-track equalizer sliders with dual-tone circular knobs
                let topY: CGFloat = 5.6
                let topKnobX: CGFloat = 11.8
                let botY: CGFloat = 12.4
                let botKnobX: CGFloat = 6.2
                let knobR: CGFloat = 2.45
                let gap: CGFloat = 0.25

                // Active track segments (full opacity)
                var activeTracks = Path()
                activeTracks.move(to: CGPoint(x: 2.2, y: topY))
                activeTracks.addLine(to: CGPoint(x: topKnobX - knobR - gap, y: topY))
                activeTracks.move(to: CGPoint(x: botKnobX + knobR + gap, y: botY))
                activeTracks.addLine(to: CGPoint(x: 15.8, y: botY))
                context.stroke(activeTracks, with: .color(primary), style: roundStyle)

                // Trailing track stubs (subtle secondary hierarchy)
                var mutedTracks = Path()
                mutedTracks.move(to: CGPoint(x: topKnobX + knobR + gap, y: topY))
                mutedTracks.addLine(to: CGPoint(x: 15.8, y: topY))
                mutedTracks.move(to: CGPoint(x: 2.2, y: botY))
                mutedTracks.addLine(to: CGPoint(x: botKnobX - knobR - gap, y: botY))
                context.stroke(mutedTracks, with: .color(mutedStroke), style: roundStyle)

                // Dual-tone circular knobs
                for pt in [CGPoint(x: topKnobX, y: topY), CGPoint(x: botKnobX, y: botY)] {
                    let rect = CGRect(x: pt.x - knobR, y: pt.y - knobR, width: knobR * 2, height: knobR * 2)
                    let knob = Path(ellipseIn: rect)
                    context.fill(knob, with: .color(softFill))
                    context.stroke(knob, with: .color(primary), style: roundStyle)
                }

            case .export:
                // Soft translucent tray interior tint
                let trayFill = Path(roundedRect: CGRect(x: 3.1, y: 10.2, width: 11.8, height: 4.8), cornerRadius: 2.4)
                context.fill(trayFill, with: .color(softFill))

                // Precision open-top U-tray with smooth quad-curved corners
                var tray = Path()
                tray.move(to: CGPoint(x: 3.1, y: 10.2))
                tray.addLine(to: CGPoint(x: 3.1, y: 12.6))
                tray.addQuadCurve(to: CGPoint(x: 5.5, y: 15.0), control: CGPoint(x: 3.1, y: 15.0))
                tray.addLine(to: CGPoint(x: 12.5, y: 15.0))
                tray.addQuadCurve(to: CGPoint(x: 14.9, y: 12.6), control: CGPoint(x: 14.9, y: 15.0))
                tray.addLine(to: CGPoint(x: 14.9, y: 10.2))
                context.stroke(tray, with: .color(primary), style: roundStyle)

                // Upward shaft + sculpted chevron arrowhead
                var arrow = Path()
                arrow.move(to: CGPoint(x: 9.0, y: 11.4))
                arrow.addLine(to: CGPoint(x: 9.0, y: 3.2))
                arrow.move(to: CGPoint(x: 5.8, y: 6.3))
                arrow.addLine(to: CGPoint(x: 9.0, y: 3.1))
                arrow.addLine(to: CGPoint(x: 12.2, y: 6.3))
                context.stroke(arrow, with: .color(primary), style: roundStyle)

            case .more:
                // Subtle pill glow behind center dot + precision 3-dot trio
                let centerHalo = Path(ellipseIn: CGRect(x: 9.0 - 2.9, y: 9.0 - 2.9, width: 5.8, height: 5.8))
                context.fill(centerHalo, with: .color(softFill))

                let dots: [(CGFloat, Double)] = [(4.1, 0.72), (9.0, 1.0), (13.9, 0.72)]
                for (x, opacity) in dots {
                    let r: CGFloat = x == 9.0 ? 1.65 : 1.45
                    let dot = Path(ellipseIn: CGRect(x: x - r, y: 9.0 - r, width: r * 2, height: r * 2))
                    context.fill(dot, with: .color(primary.opacity(opacity)))
                }
            }
        }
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

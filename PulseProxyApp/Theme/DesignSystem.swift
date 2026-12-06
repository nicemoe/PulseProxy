import SwiftUI

/// Minimal design tokens: flat surfaces, no borders/shadows, color only where it carries meaning.
enum PulseTheme {
    static let accent = Color(red: 0.15, green: 0.39, blue: 0.92)
    /// Subtle gray block used for grouped content, inputs and chips.
    static let surface = Color(.secondarySystemBackground)
    /// Page background.
    static let background = Color(.systemBackground)
    static let hairline = Color(.separator).opacity(0.5)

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

/// Colored monospaced text, no background block.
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

/// Flat gray block. No border, no shadow.
struct MinimalistCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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

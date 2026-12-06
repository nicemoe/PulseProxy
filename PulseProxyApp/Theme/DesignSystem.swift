import SwiftUI

/// Modern minimalist design tokens & reusable UI primitives for Pulse.
enum PulseTheme {
    static let accent = Color(red: 0.15, green: 0.39, blue: 0.92) // Crisp Cobalt Indigo
    static let surface = Color(.secondarySystemGroupedBackground)
    static let background = Color(.systemGroupedBackground)
    static let hairline = Color(.separator).opacity(0.45)

    static func methodColor(_ method: String) -> Color {
        switch method.uppercased() {
        case "GET": return Color(red: 0.06, green: 0.65, blue: 0.45)
        case "POST": return Color(red: 0.15, green: 0.39, blue: 0.92)
        case "PUT": return Color(red: 0.85, green: 0.47, blue: 0.02)
        case "PATCH": return Color(red: 0.55, green: 0.30, blue: 0.88)
        case "DELETE": return Color(red: 0.86, green: 0.19, blue: 0.24)
        case "CONNECT": return Color.secondary
        default: return Color.primary.opacity(0.75)
        }
    }

    static func statusColor(_ code: Int?, hasError: Bool = false) -> Color {
        if hasError { return Color(red: 0.86, green: 0.19, blue: 0.24) }
        guard let code else { return .secondary }
        switch code {
        case 200..<300: return Color(red: 0.06, green: 0.65, blue: 0.45)
        case 300..<400: return Color(red: 0.15, green: 0.39, blue: 0.92)
        case 400..<500: return Color(red: 0.85, green: 0.47, blue: 0.02)
        case 500..<600: return Color(red: 0.86, green: 0.19, blue: 0.24)
        default: return .secondary
        }
    }
}

struct MethodBadge: View {
    let method: String

    var body: some View {
        let color = PulseTheme.methodColor(method)
        Text(method.uppercased())
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

struct StatusBadge: View {
    let code: Int?
    let errorMessage: String?

    var body: some View {
        let isError = errorMessage != nil && code == nil
        let color = PulseTheme.statusColor(code, hasError: isError)
        let label = code.map(String.init) ?? (isError ? "ERR" : "···")

        Text(label)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

struct TagPill: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(color.opacity(0.10), in: Capsule())
    }
}

struct MinimalistCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.5)
            )
    }
}

struct ToastBanner: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.footnote.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.black.opacity(0.84), in: Capsule())
            .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

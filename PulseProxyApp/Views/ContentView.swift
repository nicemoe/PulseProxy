import SwiftUI
import UIKit

struct ContentView: View {
    @State private var selectedTab: Tab = .capture

    enum Tab: Hashable {
        case capture
        case history
        case settings
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            CaptureHomeView()
                .tabItem {
                    Label {
                        Text("抓包")
                    } icon: {
                        Image(uiImage: Self.outlineTabIcon("arrow.up.arrow.down.circle"))
                    }
                    .environment(\.symbolVariants, .none)
                }
                .tag(Tab.capture)

            HistoryHomeView()
                .tabItem {
                    Label {
                        Text("历史")
                    } icon: {
                        Image(uiImage: Self.outlineTabIcon("clock"))
                    }
                    .environment(\.symbolVariants, .none)
                }
                .tag(Tab.history)

            SettingsHomeView()
                .tabItem {
                    Label {
                        Text("设置")
                    } icon: {
                        Image(uiImage: Self.outlineTabIcon("gearshape"))
                    }
                    .environment(\.symbolVariants, .none)
                }
                .tag(Tab.settings)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                PulseFilterModal.shared.prewarmIfNeeded()
            }
        }
    }

    /// 以 @3x 高清倍率与统一 26×24 画布绘制 20.5pt 纯空心线条图标（与 Sign 保持完全一致的极简家族底栏）。
    private static func outlineTabIcon(_ systemName: String) -> UIImage {
        let config = UIImage.SymbolConfiguration(pointSize: 20.5, weight: .regular, scale: .medium)
        guard let sym = UIImage(systemName: systemName, withConfiguration: config) else {
            return UIImage()
        }
        let canvas = CGSize(width: max(26, sym.size.width), height: max(24, sym.size.height))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3.0
        format.opaque = false
        let rendered = UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            let origin = CGPoint(
                x: (canvas.width - sym.size.width) * 0.5,
                y: (canvas.height - sym.size.height) * 0.5
            )
            sym.draw(in: CGRect(origin: origin, size: sym.size))
        }
        return rendered.withRenderingMode(.alwaysTemplate)
    }
}

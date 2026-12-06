import SwiftUI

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
                    Label("抓包", systemImage: "waveform.path.ecg")
                }
                .tag(Tab.capture)

            HistoryHomeView()
                .tabItem {
                    Label("历史", systemImage: "clock.arrow.circlepath")
                }
                .tag(Tab.history)

            SettingsHomeView()
                .tabItem {
                    Label("设置", systemImage: "slider.horizontal.3")
                }
                .tag(Tab.settings)
        }
    }
}

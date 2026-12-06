import SwiftUI

struct BypassRulesView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @State private var newHost = ""

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    TextField("例如 *.bank.com", text: $newHost)
                        .font(.system(size: 15, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { addHost() }
                        .pulseInput()

                    PulseLinkButton(title: "添加") {
                        addHost()
                    }
                    .disabled(newHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .pulseListRow()
                .listRowSeparator(.hidden)
            } header: {
                PulseSectionHeader(title: "添加")
            } footer: {
                Text("这些域名不做 HTTPS 解密，直接放行，适合锁定了证书的 App。支持 *.example.com 通配。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 8)
            }

            Section {
                if viewModel.settings.bypassHosts.isEmpty {
                    Text("暂无")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                        .pulseListRow()
                } else {
                    ForEach(viewModel.settings.bypassHosts, id: \.self) { host in
                        Text(host)
                            .font(.system(size: 15, design: .monospaced))
                            .pulseListRow()
                    }
                    .onDelete { offsets in
                        viewModel.removeBypassHosts(at: offsets)
                    }
                }
            } header: {
                PulseSectionHeader(title: "直通域名", trailing: "\(viewModel.settings.bypassHosts.count)")
            }

            Section {
                PulseLinkButton(title: "恢复默认列表") {
                    viewModel.settings.bypassHosts = ProxySettings.defaultBypassHosts
                    viewModel.saveSettings()
                }
                .pulseListRow()
                .listRowSeparator(.hidden)
            }
        }
        .pulseListStyle()
        .navigationTitle("直通域名")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func addHost() {
        viewModel.addBypassHost(newHost)
        newHost = ""
    }
}

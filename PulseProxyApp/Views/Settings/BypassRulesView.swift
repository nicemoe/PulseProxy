import SwiftUI

struct BypassRulesView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @State private var newHost = ""

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("例如 *.bank.com 或 auth.example.com", text: $newHost)
                        .font(.system(size: 13, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { addHost() }

                    Button("添加") {
                        addHost()
                    }
                    .font(.subheadline.weight(.semibold))
                    .disabled(newHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } header: {
                Text("添加直通域名")
            } footer: {
                Text("匹配白名单的域名将跳过 HTTPS 中间人解密并直接透传 TCP 隧道，适用于开启了 SSL Pinning 的系统服务或第三方 App。支持前导通配符（如 *.apple.com）。")
            }

            Section("当前白名单 (\(viewModel.settings.bypassHosts.count))") {
                ForEach(viewModel.settings.bypassHosts, id: \.self) { host in
                    Text(host)
                        .font(.system(size: 13, design: .monospaced))
                }
                .onDelete { offsets in
                    viewModel.removeBypassHosts(at: offsets)
                }
            }

            Section {
                Button("恢复默认系统白名单") {
                    viewModel.settings.bypassHosts = ProxySettings.defaultBypassHosts
                    viewModel.saveSettings()
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("HTTPS 直通白名单")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func addHost() {
        viewModel.addBypassHost(newHost)
        newHost = ""
    }
}

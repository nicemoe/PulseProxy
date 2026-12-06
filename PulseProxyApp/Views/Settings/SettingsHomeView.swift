import SwiftUI

struct SettingsHomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var viewModel = SettingsViewModel()
    @State private var showClearConfirm = false
    @State private var showNewComposer = false

    private let bodyLimitOptions: [(label: String, bytes: Int)] = [
        ("512 KB", 524_288),
        ("1 MB", 1_048_576),
        ("2 MB", 2_097_152),
        ("4 MB", 4_194_304)
    ]

    var body: some View {
        NavigationStack {
            List {
                // MARK: HTTPS
                Section {
                    Toggle(isOn: $viewModel.settings.enableHTTPSDecryption) {
                        SettingRowLabel(title: "HTTPS 解密", systemImage: "lock.open")
                    }
                    .tint(Color.green)
                    .pulseListRow(vertical: 8)
                    .onChange(of: viewModel.settings.enableHTTPSDecryption) { _, _ in
                        viewModel.saveSettings()
                    }

                    NavigationLink {
                        CertificateSetupView()
                    } label: {
                        LabeledContent {
                            Text(certStatusText)
                                .foregroundStyle(viewModel.trustStatus.isTrusted ? Color.secondary : Color.orange)
                        } label: {
                            SettingRowLabel(title: "根证书", systemImage: "checkmark.seal")
                        }
                    }
                    .pulseListRow()

                    NavigationLink {
                        BypassRulesView(viewModel: viewModel)
                    } label: {
                        LabeledContent {
                            Text("\(viewModel.settings.bypassHosts.count)").monospacedDigit()
                        } label: {
                            SettingRowLabel(title: "直通域名", systemImage: "arrow.left.arrow.right")
                        }
                    }
                    .pulseListRow()
                } header: {
                    PulseSectionHeader(title: "HTTPS")
                } footer: {
                    footer("开启后通过本机根证书解密 HTTPS 流量。直通域名只记录连接，不解密内容。")
                }

                // MARK: Debug
                Section {
                    Toggle(isOn: $viewModel.settings.allowInsecureUpstreamTLS) {
                        SettingRowLabel(title: "忽略服务器证书错误", systemImage: "exclamationmark.shield")
                    }
                    .tint(Color.green)
                    .pulseListRow(vertical: 8)
                    .onChange(of: viewModel.settings.allowInsecureUpstreamTLS) { _, _ in
                        viewModel.saveSettings()
                    }

                    Picker(selection: $viewModel.settings.maxStoredBodyBytes) {
                        ForEach(bodyLimitOptions, id: \.bytes) { opt in
                            Text(opt.label).tag(opt.bytes)
                        }
                    } label: {
                        SettingRowLabel(title: "Body 保存上限", systemImage: "doc.text")
                    }
                    .tint(Color.secondary)
                    .pulseListRow(vertical: 8)
                    .onChange(of: viewModel.settings.maxStoredBodyBytes) { _, _ in
                        viewModel.saveSettings()
                    }

                    Button {
                        showNewComposer = true
                    } label: {
                        HStack {
                            SettingRowLabel(title: "构造请求", systemImage: "square.and.pencil")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    .pulseListRow()
                } header: {
                    PulseSectionHeader(title: "调试")
                } footer: {
                    footer("「忽略服务器证书错误」用于联调使用自签名证书的测试环境。")
                }

                // MARK: Data
                Section {
                    valueRow("会话", "clock", "\(viewModel.sessionCount)")
                    valueRow("请求", "list.bullet", "\(viewModel.flowCount)")
                    valueRow("占用空间", "internaldrive", viewModel.formattedDBSize)

                    Button {
                        showClearConfirm = true
                    } label: {
                        Text("清空全部记录")
                            .font(.body)
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .pulseListRow()
                } header: {
                    PulseSectionHeader(title: "数据")
                }

                // MARK: About
                Section {
                    valueRow("代理端口", "network", "127.0.0.1:\(String(AppConfig.proxyPort))")
                    valueRow("版本", "info.circle", "1.0.0")
                } header: {
                    PulseSectionHeader(title: "关于")
                }
            }
            .pulseListStyle()
            .navigationTitle("设置")
            .onAppear {
                viewModel.refresh()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    viewModel.checkTrustStatus()
                }
            }
            .sheet(isPresented: $showNewComposer) {
                ReplayComposerView(initialDraft: ReplayRequestDraft()) { _ in
                    viewModel.refresh()
                }
            }
            .confirmationDialog("确定清空全部记录？", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("清空全部记录", role: .destructive) {
                    viewModel.clearAllHistory()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("所有会话与请求将被永久删除。")
            }
        }
    }

    private var certStatusText: String {
        if viewModel.trustStatus.isTrusted { return "已信任" }
        return viewModel.caInfo == nil ? "未生成" : "未信任"
    }

    private func valueRow(_ title: String, _ icon: String, _ value: String) -> some View {
        LabeledContent {
            Text(value)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        } label: {
            SettingRowLabel(title: title, systemImage: icon)
        }
        .pulseListRow()
    }

    private func footer(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.top, 2)
            .padding(.bottom, 8)
            .listRowSeparator(.hidden)
    }
}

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
                Section("HTTPS 解密") {
                    Toggle(isOn: $viewModel.settings.enableHTTPSDecryption) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("启用 HTTPS 抓包解密")
                            Text("通过本机 CA 证书动态签发中间证书查看 HTTPS 明文")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: viewModel.settings.enableHTTPSDecryption) { _, _ in
                        viewModel.saveSettings()
                    }

                    NavigationLink {
                        CertificateSetupView()
                    } label: {
                        HStack {
                            Label("根证书安装与信任指引", systemImage: "checkmark.shield")
                            Spacer()
                            if viewModel.trustStatus.isTrusted {
                                Text("已信任")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.green)
                            } else if viewModel.caInfo != nil {
                                Text("待信任")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.orange)
                            }
                        }
                    }

                    NavigationLink {
                        BypassRulesView(viewModel: viewModel)
                    } label: {
                        HStack {
                            Label("HTTPS 直通白名单", systemImage: "shield.slash")
                            Spacer()
                            Text("\(viewModel.settings.bypassHosts.count) 条")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("开发调试选项") {
                    Toggle(isOn: $viewModel.settings.allowInsecureUpstreamTLS) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("允许上游自签名证书")
                            Text("联调本地 / 测试环境 HTTPS 服务时忽略证书校验")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: viewModel.settings.allowInsecureUpstreamTLS) { _, _ in
                        viewModel.saveSettings()
                    }

                    Picker("单条 Body 最大保存体积", selection: $viewModel.settings.maxStoredBodyBytes) {
                        ForEach(bodyLimitOptions, id: \.bytes) { opt in
                            Text(opt.label).tag(opt.bytes)
                        }
                    }
                    .onChange(of: viewModel.settings.maxStoredBodyBytes) { _, _ in
                        viewModel.saveSettings()
                    }

                    Button {
                        showNewComposer = true
                    } label: {
                        Label("手动构造 HTTP/HTTPS 请求", systemImage: "paperplane")
                    }
                }

                Section("历史存储") {
                    HStack {
                        Text("历史会话")
                        Spacer()
                        Text("\(viewModel.sessionCount) 个")
                            .font(.system(.footnote, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("抓包记录")
                        Spacer()
                        Text("\(viewModel.flowCount) 条")
                            .font(.system(.footnote, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("数据库占用")
                        Spacer()
                        Text(viewModel.formattedDBSize)
                            .font(.system(.footnote, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        Label("清空全部历史抓包", systemImage: "trash")
                    }
                }

                Section("关于") {
                    HStack {
                        Text("本地代理监听端口")
                        Spacer()
                        Text("127.0.0.1:\(AppConfig.proxyPort)")
                            .font(.system(.footnote, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("版本")
                        Spacer()
                        Text("1.0.0")
                            .font(.system(.footnote, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.insetGrouped)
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
            .confirmationDialog("确定清空全部历史抓包记录？", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("清空全部数据", role: .destructive) {
                    viewModel.clearAllHistory()
                }
                Button("取消", role: .cancel) {}
            }
        }
    }
}

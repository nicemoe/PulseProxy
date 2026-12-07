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

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private var appBundleID: String {
        Bundle.main.bundleIdentifier ?? "cn.nicemoe.hound"
    }

    private var certStatusText: String {
        if viewModel.trustStatus.isTrusted { return "已信任" }
        return viewModel.caInfo == nil ? "未生成" : "未信任"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        CertificateSetupView()
                    } label: {
                        HStack {
                            Text("HTTPS 根证书")
                            Spacer()
                            TagPill(
                                text: certStatusText,
                                color: viewModel.trustStatus.isTrusted ? PulseTheme.live : .orange
                            )
                        }
                    }

                    Toggle("HTTPS 解密", isOn: $viewModel.settings.enableHTTPSDecryption)
                        .tint(PulseTheme.accent)
                        .onChange(of: viewModel.settings.enableHTTPSDecryption) { _, _ in
                            viewModel.saveSettings()
                        }

                    NavigationLink {
                        BypassRulesView(viewModel: viewModel)
                    } label: {
                        HStack {
                            Text("直通域名")
                            Spacer()
                            Text("\(viewModel.settings.bypassHosts.count) 项")
                                .font(.system(size: 13))
                                .monospacedDigit()
                                .foregroundStyle(PulseTheme.inkSecondary)
                        }
                    }

                    Toggle("忽略服务器证书错误", isOn: $viewModel.settings.allowInsecureUpstreamTLS)
                        .tint(PulseTheme.accent)
                        .onChange(of: viewModel.settings.allowInsecureUpstreamTLS) { _, _ in
                            viewModel.saveSettings()
                        }
                } footer: {
                    Text("开启 HTTPS 解密后通过本机根证书解析加密流量；直通域名仅记录连接，不解密内容。")
                }

                Section {
                    Picker("Body 保存上限", selection: $viewModel.settings.maxStoredBodyBytes) {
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
                        HStack {
                            Text("构造并发送请求")
                                .foregroundStyle(PulseTheme.ink)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(PulseTheme.inkTertiary)
                        }
                    }
                }

                Section {
                    LabeledContent("已存会话与请求") {
                        Text("\(viewModel.sessionCount) 会话 · \(viewModel.flowCount) 条")
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(PulseTheme.inkSecondary)
                    }

                    LabeledContent("数据库空间") {
                        Text(viewModel.formattedDBSize)
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(PulseTheme.inkSecondary)
                    }

                    Button("清空全部历史记录", role: .destructive) {
                        showClearConfirm = true
                    }
                }

                Section {
                    EmptyView()
                } footer: {
                    VStack(spacing: 4) {
                        Text("V · \(appVersion)")
                        Text(appBundleID)
                        Text("127.0.0.1:\(String(AppConfig.proxyPort))")
                    }
                    .font(.system(size: 12.5))
                    .foregroundStyle(PulseTheme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(PulseTheme.groupedBackground)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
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
}

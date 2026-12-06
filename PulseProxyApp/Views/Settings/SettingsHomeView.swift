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

    private var currentBodyLimitLabel: String {
        bodyLimitOptions.first(where: { $0.bytes == viewModel.settings.maxStoredBodyBytes })?.label
            ?? ByteCountFormatter.string(fromByteCount: Int64(viewModel.settings.maxStoredBodyBytes), countStyle: .file)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    certificateBanner

                    // MARK: Capture & HTTPS
                    settingsSection(
                        title: "抓包与解密",
                        footer: "开启 HTTPS 解密后通过本机根证书解析加密流量；直通域名仅记录连接，不解密内容。忽略证书错误适合联调自签名测试环境。"
                    ) {
                        PulseGroup {
                            toggleRow(
                                icon: "lock.open",
                                title: "HTTPS 解密",
                                isOn: $viewModel.settings.enableHTTPSDecryption
                            )

                            PulseDivider(leadingInset: 50)

                            NavigationLink {
                                BypassRulesView(viewModel: viewModel)
                            } label: {
                                navigationRow(
                                    icon: "arrow.left.arrow.right",
                                    title: "直通域名",
                                    trailing: "\(viewModel.settings.bypassHosts.count)"
                                )
                            }
                            .buttonStyle(.plain)

                            PulseDivider(leadingInset: 50)

                            toggleRow(
                                icon: "exclamationmark.shield",
                                title: "忽略服务器证书错误",
                                isOn: $viewModel.settings.allowInsecureUpstreamTLS
                            )

                            PulseDivider(leadingInset: 50)

                            Menu {
                                ForEach(bodyLimitOptions, id: \.bytes) { opt in
                                    Button {
                                        viewModel.settings.maxStoredBodyBytes = opt.bytes
                                        viewModel.saveSettings()
                                    } label: {
                                        HStack {
                                            Text(opt.label)
                                            if viewModel.settings.maxStoredBodyBytes == opt.bytes {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    rowIcon("doc.text")
                                    Text("Body 保存上限")
                                        .font(.body)
                                        .foregroundStyle(PulseTheme.ink)
                                    Spacer(minLength: 8)
                                    HStack(spacing: 4) {
                                        Text(currentBodyLimitLabel)
                                            .font(.subheadline)
                                            .monospacedDigit()
                                        Image(systemName: "chevron.up.chevron.down")
                                            .font(.system(size: 10, weight: .semibold))
                                    }
                                    .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 13)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // MARK: Tools
                    settingsSection(title: "工具") {
                        PulseGroup {
                            Button {
                                showNewComposer = true
                            } label: {
                                navigationRow(
                                    icon: "paperplane",
                                    title: "构造并发送请求",
                                    trailing: nil
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // MARK: Storage & Data
                    settingsSection(title: "本地数据") {
                        PulseGroup {
                            HStack(spacing: 0) {
                                dataMetric(value: "\(viewModel.sessionCount)", label: "会话")
                                dataMetric(value: "\(viewModel.flowCount)", label: "请求")
                                dataMetric(value: viewModel.formattedDBSize, label: "占用空间")
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)

                            PulseDivider()

                            Button {
                                showClearConfirm = true
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "trash")
                                        .font(.system(size: 14, weight: .medium))
                                    Text("清空全部历史记录")
                                        .font(.subheadline.weight(.medium))
                                }
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // MARK: About
                    settingsSection(title: "关于") {
                        PulseGroup {
                            infoRow(
                                icon: "network",
                                title: "本地代理",
                                value: "127.0.0.1:\(String(AppConfig.proxyPort))",
                                monospaced: true
                            )
                            PulseDivider(leadingInset: 50)
                            infoRow(icon: "info.circle", title: "版本", value: "1.0.0")
                        }
                    }
                }
                .padding(.horizontal, PulseTheme.inset)
                .padding(.top, 8)
                .padding(.bottom, 36)
            }
            .background(PulseTheme.groupedBackground)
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

    // MARK: - Hero Certificate Row

    private var certificateBanner: some View {
        let trusted = viewModel.trustStatus.isTrusted
        let tint: Color = trusted ? PulseTheme.live : .orange

        return NavigationLink {
            CertificateSetupView()
        } label: {
            PulseGroup(cornerRadius: 16) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(tint.opacity(0.12))
                            .frame(width: 40, height: 40)
                        Image(systemName: trusted ? "checkmark.seal.fill" : "exclamationmark.shield.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(tint)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("HTTPS 根证书")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(PulseTheme.ink)
                        Text(trusted ? "系统已完全信任，可解密 HTTPS" : "尚未信任，轻点按步骤配置")
                            .font(.footnote)
                            .foregroundStyle(PulseTheme.inkSecondary)
                    }

                    Spacer(minLength: 8)

                    Text(certStatusText)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(tint.opacity(0.12), in: Capsule())

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
    }

    private var certStatusText: String {
        if viewModel.trustStatus.isTrusted { return "已信任" }
        return viewModel.caInfo == nil ? "未生成" : "未信任"
    }

    // MARK: - Section & Row Helpers

    private func settingsSection<Content: View>(
        title: String,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            content()

            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .padding(.top, 2)
            }
        }
    }

    private func rowIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .regular))
            .foregroundStyle(.secondary)
            .frame(width: 24, alignment: .center)
    }

    private func toggleRow(icon: String, title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            rowIcon(icon)
            Text(title)
                .font(.body)
                .foregroundStyle(PulseTheme.ink)
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(PulseTheme.live)
                .onChange(of: isOn.wrappedValue) { _, _ in
                    viewModel.saveSettings()
                }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func navigationRow(icon: String, title: String, trailing: String?) -> some View {
        HStack(spacing: 12) {
            rowIcon(icon)
            Text(title)
                .font(.body)
                .foregroundStyle(PulseTheme.ink)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(PulseTheme.inkSecondary)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PulseTheme.inkTertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }

    private func infoRow(icon: String, title: String, value: String, monospaced: Bool = false) -> some View {
        HStack(spacing: 12) {
            rowIcon(icon)
            Text(title)
                .font(.body)
                .foregroundStyle(PulseTheme.ink)
            Spacer(minLength: 8)
            Text(value)
                .font(monospaced ? .system(size: 14, design: .monospaced) : .subheadline)
                .monospacedDigit()
                .foregroundStyle(PulseTheme.inkSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
    }

    private func dataMetric(value: String, label: String) -> some View {
        VStack(alignment: .center, spacing: 2) {
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(PulseTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption)
                .foregroundStyle(PulseTheme.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

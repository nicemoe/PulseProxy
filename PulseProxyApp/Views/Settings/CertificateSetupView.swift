import SwiftUI

struct CertificateSetupView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var viewModel = SettingsViewModel()
    @State private var showRegenerateConfirm = false
    @State private var certExportURL: URL?

    private var trusted: Bool { viewModel.trustStatus.isTrusted }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                statusHeader

                PulseSection(title: "设置步骤") {
                    VStack(spacing: 0) {
                        stepRow(
                            number: 1,
                            done: viewModel.caInfo != nil,
                            title: "生成根证书",
                            detail: "密钥只在本机生成和保存，不会上传。"
                        ) {
                            if viewModel.caInfo == nil {
                                PulseLinkButton(title: "生成") {
                                    viewModel.ensureRootCA()
                                    prepareCertExport()
                                }
                            }
                        }
                        PulseDivider()
                        stepRow(
                            number: 2,
                            done: trusted,
                            title: "安装描述文件",
                            detail: "用 Safari 下载后，到 设置 → 通用 → VPN 与设备管理 中安装。"
                        ) {
                            HStack(spacing: 20) {
                                PulseLinkButton(title: trusted ? "重新安装" : "安装") {
                                    installViaSafari()
                                }
                                if let certExportURL {
                                    ShareLink(item: certExportURL) {
                                        Text("导出")
                                            .font(.subheadline)
                                            .foregroundStyle(PulseTheme.accent)
                                    }
                                }
                            }
                        }
                        PulseDivider()
                        stepRow(
                            number: 3,
                            done: trusted,
                            title: "开启完全信任",
                            detail: "设置 → 通用 → 关于本机 → 证书信任设置，打开「\(AppConfig.caCommonName)」。"
                        ) {
                            if viewModel.isCheckingTrust {
                                ProgressView().controlSize(.small)
                            } else {
                                PulseLinkButton(title: "重新检测") {
                                    viewModel.checkTrustStatus()
                                }
                            }
                        }
                    }
                }

                if let info = viewModel.caInfo {
                    PulseSection(title: "证书信息") {
                        PulseKeyValueList(pairs: [
                            ("名称", info.commonName),
                            ("有效期至", info.expiresAt.formatted(date: .abbreviated, time: .omitted))
                        ])
                        PulseDivider()
                        VStack(alignment: .leading, spacing: 4) {
                            Text("SHA-256")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(info.sha256Fingerprint)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 11)
                    }
                }

                PulseLinkButton(title: "重新生成根证书", color: .red) {
                    showRegenerateConfirm = true
                }
            }
            .padding(.horizontal, PulseTheme.inset)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(PulseTheme.background)
        .navigationTitle("根证书")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            viewModel.ensureRootCA()
            prepareCertExport()
        }
        .onChange(of: scenePhase) { _, newPhase in
            // Re-check as soon as the user comes back from iOS Settings.
            if newPhase == .active {
                viewModel.checkTrustStatus()
            }
        }
        .onDisappear {
            LocalCertServer.shared.stop()
        }
        .confirmationDialog("重新生成根证书？", isPresented: $showRegenerateConfirm, titleVisibility: .visible) {
            Button("重新生成", role: .destructive) {
                viewModel.regenerateRootCA()
                prepareCertExport()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("旧证书将失效，需要重新安装并信任新证书。")
        }
        .alert("提示", isPresented: Binding(
            get: { viewModel.statusAlert != nil },
            set: { if !$0 { viewModel.statusAlert = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(viewModel.statusAlert ?? "")
        }
    }

    // MARK: - Status header (same structure as the capture screen)

    private var statusHeader: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(trusted ? "已信任" : "未信任")
                    .font(.system(size: 26, weight: .semibold))
                Text(trusted ? "可以解密 HTTPS 流量" : "完成下面三步后即可解密 HTTPS")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            ZStack {
                Circle()
                    .fill(trusted ? Color.green : Color(.systemGray5))
                    .frame(width: 60, height: 60)
                Image(systemName: trusted ? "checkmark" : "exclamationmark")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(trusted ? Color.white : Color.primary)
            }
        }
    }

    private func stepRow<Action: View>(
        number: Int,
        done: Bool,
        title: String,
        detail: String,
        @ViewBuilder action: () -> Action
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle()
                    .fill(done ? Color.green : PulseTheme.surface)
                    .frame(width: 24, height: 24)
                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    Text("\(number)")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.body.weight(.medium))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                action()
                    .padding(.top, 2)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 14)
    }

    private func installViaSafari() {
        do {
            _ = try CertificateAuthority.shared.ensureRootCA()
            try LocalCertServer.shared.start()
            openURL(LocalCertServer.shared.installProfileURL)
        } catch {
            viewModel.statusAlert = "无法启动本地证书下载服务：\(error.localizedDescription)"
        }
    }

    private func prepareCertExport() {
        guard let der = try? CertificateAuthority.shared.rootCACertificateDER() else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("PulseRootCA.cer")
        try? der.write(to: url, options: .atomic)
        certExportURL = url
    }
}

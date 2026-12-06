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
            VStack(alignment: .leading, spacing: 24) {
                statusBanner

                VStack(alignment: .leading, spacing: 8) {
                    Text("配置步骤")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)

                    PulseGroup {
                        stepRow(
                            number: 1,
                            done: viewModel.caInfo != nil,
                            title: "生成根证书",
                            detail: "密钥只在本机生成和保存，不会上传。"
                        ) {
                            if viewModel.caInfo == nil {
                                PulseLinkButton(title: "立即生成") {
                                    viewModel.ensureRootCA()
                                    prepareCertExport()
                                }
                            }
                        }

                        PulseDivider(leadingInset: 50)

                        stepRow(
                            number: 2,
                            done: trusted,
                            title: "安装描述文件",
                            detail: "用 Safari 下载后，到 设置 → 通用 → VPN 与设备管理 中安装。"
                        ) {
                            HStack(spacing: 18) {
                                PulseLinkButton(title: trusted ? "重新安装" : "下载描述文件") {
                                    installViaSafari()
                                }
                                if let certExportURL {
                                    ShareLink(item: certExportURL) {
                                        Text("导出 .cer")
                                            .font(.subheadline)
                                            .foregroundStyle(PulseTheme.accent)
                                    }
                                }
                            }
                        }

                        PulseDivider(leadingInset: 50)

                        stepRow(
                            number: 3,
                            done: trusted,
                            title: "开启完全信任",
                            detail: "设置 → 通用 → 关于本机 → 证书信任设置，打开「\(AppConfig.caCommonName)」。"
                        ) {
                            if viewModel.isCheckingTrust {
                                ProgressView().controlSize(.small)
                            } else {
                                PulseLinkButton(title: "重新检测状态") {
                                    viewModel.checkTrustStatus()
                                }
                            }
                        }
                    }
                }

                if let info = viewModel.caInfo {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("证书信息")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)

                        PulseGroup {
                            certInfoRow(label: "名称", value: info.commonName)
                            PulseDivider(leadingInset: 14)
                            certInfoRow(
                                label: "有效期至",
                                value: info.expiresAt.formatted(date: .abbreviated, time: .omitted)
                            )
                            PulseDivider(leadingInset: 14)
                            VStack(alignment: .leading, spacing: 6) {
                                Text("SHA-256 指纹")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Text(info.sha256Fingerprint)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(PulseTheme.ink)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                        }
                    }
                }

                PulseGroup {
                    Button {
                        showRegenerateConfirm = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 14, weight: .medium))
                            Text("重新生成根证书")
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
            .padding(.horizontal, PulseTheme.inset)
            .padding(.top, 10)
            .padding(.bottom, 40)
        }
        .background(PulseTheme.groupedBackground)
        .navigationTitle("HTTPS 根证书")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            viewModel.ensureRootCA()
            prepareCertExport()
        }
        .onChange(of: scenePhase) { _, newPhase in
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

    // MARK: - Status Banner

    private var statusBanner: some View {
        let tint: Color = trusted ? PulseTheme.live : .orange

        return PulseGroup(cornerRadius: 16) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(tint.opacity(0.12))
                        .frame(width: 46, height: 46)
                    Image(systemName: trusted ? "checkmark.seal.fill" : "exclamationmark.shield.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(tint)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(trusted ? "根证书已信任" : "根证书未信任")
                        .font(.headline)
                        .foregroundStyle(PulseTheme.ink)
                    Text(trusted ? "可以正常解密本机 HTTPS 流量" : "完成下方三步后即可开启 HTTPS 解密")
                        .font(.footnote)
                        .foregroundStyle(PulseTheme.inkSecondary)
                }

                Spacer(minLength: 0)
            }
            .padding(16)
        }
    }

    private func stepRow<Action: View>(
        number: Int,
        done: Bool,
        title: String,
        detail: String,
        @ViewBuilder action: () -> Action
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(done ? PulseTheme.live : Color(.systemGray4))
                    .frame(width: 22, height: 22)
                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    Text("\(number)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                }
            }
            .padding(.top, 2)

            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.body.weight(.medium))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                action()
                    .padding(.top, 3)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
    }

    private func certInfoRow(label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(.subheadline, design: .monospaced))
                .foregroundStyle(PulseTheme.ink)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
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
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("HoundRootCA.cer")
        try? der.write(to: url, options: .atomic)
        certExportURL = url
    }
}

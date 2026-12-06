import SwiftUI

struct CertificateSetupView: View {
    @Environment(\.openURL) private var openURL
    @StateObject private var viewModel = SettingsViewModel()
    @State private var showRegenerateConfirm = false
    @State private var certExportURL: URL?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Step 1
                stepCard(
                    step: "01",
                    title: "本机根证书状态",
                    subtitle: "密钥仅在你的设备本地生成与保存，不会上传至任何服务器。"
                ) {
                    if let info = viewModel.caInfo {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label(info.commonName, systemImage: "checkmark.seal.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.green)
                                Spacer()
                            }
                            Text("SHA-256 指纹")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(info.sha256Fingerprint)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            Text("有效期至 \(info.expiresAt.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    } else {
                        Button("立即生成本地根证书") {
                            viewModel.ensureRootCA()
                            prepareCertExport()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                // Step 2
                stepCard(
                    step: "02",
                    title: "安装配置描述文件",
                    subtitle: "点击下方按钮通过 Safari 下载 .mobileconfig 描述文件，随后前往「系统设置 → 已下载描述文件」完成安装。"
                ) {
                    HStack(spacing: 10) {
                        Button {
                            installViaSafari()
                        } label: {
                            Label("一键安装 CA 证书", systemImage: "arrow.down.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(PulseTheme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)

                        if let certExportURL {
                            ShareLink(item: certExportURL) {
                                Image(systemName: "square.and.arrow.up")
                                    .padding(10)
                                    .background(PulseTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .foregroundStyle(PulseTheme.accent)
                            }
                        }
                    }
                }

                // Step 3
                stepCard(
                    step: "03",
                    title: "在 iOS 中开启完全信任",
                    subtitle: "iOS 安全机制要求手动开启根证书完全信任后，才能解密 HTTPS 流量："
                ) {
                    VStack(alignment: .leading, spacing: 8) {
                        instructionRow(num: "1", text: "打开系统「设置」→「通用」→「VPN 与设备管理」安装 Pulse 描述文件")
                        instructionRow(num: "2", text: "返回「设置」→「通用」→「关于本机」→ 最底部「证书信任设置」")
                        instructionRow(num: "3", text: "开启「\(AppConfig.caCommonName)」的完全信任开关")
                    }
                }

                // Regenerate Action
                Button(role: .destructive) {
                    showRegenerateConfirm = true
                } label: {
                    Label("重新生成新的根证书", systemImage: "arrow.triangle.2.circlepath")
                        .font(.footnote.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(.top, 4)
            }
            .padding(16)
        }
        .background(PulseTheme.background)
        .navigationTitle("HTTPS 证书配置")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            viewModel.ensureRootCA()
            prepareCertExport()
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
            Text("旧证书将失效，需要重新在系统中安装并信任新证书。")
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

    private func stepCard<Content: View>(
        step: String,
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        MinimalistCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(step)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(PulseTheme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(PulseTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                    Text(title)
                        .font(.headline)
                }

                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                content()
            }
        }
    }

    private func instructionRow(num: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(num)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .background(Color(.tertiarySystemFill), in: Circle())
            Text(text)
                .font(.footnote)
                .foregroundStyle(.primary)
        }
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

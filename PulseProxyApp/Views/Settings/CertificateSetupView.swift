import SwiftUI

struct CertificateSetupView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var viewModel = SettingsViewModel()
    @State private var showRegenerateConfirm = false
    @State private var certExportURL: URL?

    private var trusted: Bool { viewModel.trustStatus.isTrusted }

    var body: some View {
        List {
            Section {
                Button {
                    viewModel.checkTrustStatus()
                } label: {
                    HStack {
                        Text("证书状态检测")
                            .foregroundStyle(PulseTheme.ink)
                        Spacer()
                        if viewModel.isCheckingTrust {
                            ProgressView().controlSize(.small)
                        } else {
                            TagPill(
                                text: trusted ? "已信任" : "未信任",
                                color: trusted ? PulseTheme.live : .orange
                            )
                        }
                    }
                }

                Button(trusted ? "重新安装证书" : "安装证书") {
                    installViaSafari()
                }

                if let certExportURL {
                    ShareLink(item: certExportURL) {
                        Text("导出 .cer 证书文件")
                    }
                }
            } header: {
                Text("根证书")
            } footer: {
                Text("通过 Safari 下载安装描述文件后，请前往系统「设置 → 通用 → 关于本机 → 证书信任设置」打开「\(AppConfig.caCommonName)」完全信任开关。")
            }

            if let info = viewModel.caInfo {
                Section("证书详情") {
                    LabeledContent("通用名称", value: info.commonName)
                    LabeledContent("有效期至", value: info.expiresAt.formatted(date: .abbreviated, time: .omitted))
                    VStack(alignment: .leading, spacing: 5) {
                        Text("SHA-256 指纹")
                            .font(.caption)
                            .foregroundStyle(PulseTheme.inkSecondary)
                        Text(info.sha256Fingerprint)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(PulseTheme.ink)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 2)
                }
            }

            Section {
                Button("重新生成根证书", role: .destructive) {
                    showRegenerateConfirm = true
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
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

import SwiftUI

struct BypassRulesView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @State private var newHost = ""

    private var canAdd: Bool {
        !newHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("添加直通域名")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)

                    HStack(spacing: 10) {
                        TextField("例如 *.bank.com", text: $newHost)
                            .font(.system(size: 14, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { addHost() }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(PulseTheme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        PulsePrimaryButton(title: "添加") {
                            addHost()
                        }
                        .disabled(!canAdd)
                        .opacity(canAdd ? 1 : 0.45)
                    }

                    Text("这些域名不做 HTTPS 解密，直接放行，适合启用了 SSL Pinning 的 App。支持 *.example.com 通配。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("已配置域名")
                        Spacer()
                        Text("\(viewModel.settings.bypassHosts.count)")
                            .monospacedDigit()
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                    PulseGroup {
                        if viewModel.settings.bypassHosts.isEmpty {
                            Text("暂无直通域名")
                                .font(.subheadline)
                                .foregroundStyle(.tertiary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 16)
                        } else {
                            ForEach(Array(viewModel.settings.bypassHosts.enumerated()), id: \.element) { idx, host in
                                HStack(spacing: 12) {
                                    Text(host)
                                        .font(.system(size: 14, design: .monospaced))
                                        .foregroundStyle(PulseTheme.ink)
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    Button {
                                        if let currentIdx = viewModel.settings.bypassHosts.firstIndex(of: host) {
                                            viewModel.removeBypassHosts(at: IndexSet(integer: currentIdx))
                                            VPNManager.shared.pushSettingsToTunnel(viewModel.settings)
                                        }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(.tertiary)
                                            .frame(width: 28, height: 28)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("移除 \(host)")
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)

                                if idx < viewModel.settings.bypassHosts.count - 1 {
                                    PulseDivider(leadingInset: 14)
                                }
                            }
                        }
                    }
                }

                PulseGroup {
                    Button {
                        viewModel.settings.bypassHosts = ProxySettings.defaultBypassHosts
                        viewModel.saveSettings()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 14, weight: .medium))
                            Text("恢复默认直通列表")
                                .font(.subheadline.weight(.medium))
                        }
                        .foregroundStyle(PulseTheme.accent)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, PulseTheme.inset)
            .padding(.top, 12)
            .padding(.bottom, 36)
        }
        .background(PulseTheme.groupedBackground)
        .navigationTitle("直通域名")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func addHost() {
        viewModel.addBypassHost(newHost)
        VPNManager.shared.pushSettingsToTunnel(viewModel.settings)
        newHost = ""
    }
}

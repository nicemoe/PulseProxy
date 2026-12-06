import SwiftUI
import UIKit

struct CaptureHomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var vpnManager: VPNManager
    @StateObject private var viewModel = CaptureViewModel()

    @State private var replayDraft: ReplayRequestDraft?
    @State private var showCertSetup = false
    @State private var showNewComposer = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                List {
                    Section {
                        heroControlCard
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 6, trailing: 0))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)

                        quickFilterStrip
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 0, trailing: 0))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }

                    if viewModel.flows.isEmpty {
                        Section {
                            emptyStateView
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    } else {
                        Section {
                            ForEach(viewModel.flows) { flow in
                                NavigationLink(value: flow.id) {
                                    FlowRowView(
                                        flow: flow,
                                        isReplaying: viewModel.isReplayingFlowId == flow.id
                                    )
                                }
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    Button {
                                        viewModel.quickReplay(flow)
                                    } label: {
                                        Label("重放", systemImage: "arrow.clockwise")
                                    }
                                    .tint(PulseTheme.accent)

                                    Button {
                                        replayDraft = ReplayRequestDraft(from: flow)
                                    } label: {
                                        Label("编辑", systemImage: "slider.horizontal.below.rectangle")
                                    }
                                    .tint(.indigo)
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        viewModel.deleteFlow(flow)
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }

                                    Button {
                                        UIPasteboard.general.string = CurlExporter.toCurl(flow)
                                        viewModel.showToast("已复制 cURL 命令")
                                    } label: {
                                        Label("cURL", systemImage: "terminal")
                                    }
                                    .tint(.gray)
                                }
                            }
                        } header: {
                            HStack {
                                Text(vpnManager.isRunning ? "实时请求" : "最近抓包")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(viewModel.stats.total) 条")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            .textCase(nil)
                            .padding(.bottom, 2)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(10)
                .contentMargins(.top, 4, for: .scrollContent)
                .searchable(text: $viewModel.query.text, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索域名、路径或内容…")
                .onChange(of: viewModel.query) { _, _ in
                    viewModel.reload()
                }
                .onChange(of: vpnManager.status) { _, _ in
                    viewModel.reload()
                }
                .onChange(of: vpnManager.displaySessionId) { _, _ in
                    viewModel.reload()
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        viewModel.refreshCATrustStatus()
                        vpnManager.refreshSystemProxySummary()
                        viewModel.reload()
                    }
                }
                .refreshable {
                    vpnManager.refreshSystemProxySummary()
                    viewModel.reload()
                    viewModel.refreshCATrustStatus()
                }

                if let toast = viewModel.toastMessage {
                    ToastBanner(message: toast)
                        .padding(.bottom, 14)
                }
            }
            .navigationTitle("Pulse")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showNewComposer = true
                    } label: {
                        Image(systemName: "arrow.clockwise.circle")
                    }
                    .accessibilityLabel("重放 / 新建调试请求")

                    Button {
                        viewModel.isShowingFilterSheet = true
                    } label: {
                        Image(systemName: viewModel.query.hasActiveFilters
                              ? "line.3.horizontal.decrease.circle.fill"
                              : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("筛选")
                }
            }
            .navigationDestination(for: String.self) { flowId in
                FlowDetailView(flowId: flowId)
            }
            .sheet(isPresented: $viewModel.isShowingFilterSheet) {
                FilterSheetView(query: $viewModel.query)
            }
            .sheet(item: Binding(
                get: { replayDraft.map { IdentifiableDraft(draft: $0) } },
                set: { replayDraft = $0?.draft }
            )) { wrapper in
                ReplayComposerView(initialDraft: wrapper.draft) { _ in
                    viewModel.reload()
                }
            }
            .sheet(isPresented: $showNewComposer) {
                ReplayComposerView(initialDraft: ReplayRequestDraft()) { _ in
                    viewModel.reload()
                }
            }
            .sheet(isPresented: $showCertSetup, onDismiss: {
                viewModel.refreshCATrustStatus()
            }) {
                NavigationStack {
                    CertificateSetupView()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("完成") { showCertSetup = false }
                            }
                        }
                }
            }
            .alert("抓包通道提示", isPresented: Binding(
                get: { vpnManager.lastError != nil },
                set: { if !$0 { vpnManager.lastError = nil } }
            )) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(vpnManager.lastError ?? "")
            }
            .onAppear {
                vpnManager.refreshSystemProxySummary()
                viewModel.reload()
                viewModel.refreshCATrustStatus()
            }
        }
    }

    // MARK: - Hero Minimalist Capture Control Card

    private var heroControlCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(vpnManager.isRunning ? Color.green : Color.secondary.opacity(0.35))
                            .frame(width: 9, height: 9)
                        Text(vpnManager.statusLabel)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.primary)
                    }

                    if vpnManager.isRunning, let start = vpnManager.connectedDate {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let elapsed = max(0, Int(context.date.timeIntervalSince(start)))
                            let statusInfo: String = {
                                if let d = vpnManager.diagnostics {
                                    return "接管 \(d.acceptedConnections) · 录得 \(d.recordedFlows) · \(formatElapsed(elapsed))"
                                }
                                return formatElapsed(elapsed)
                            }()
                            Text(statusInfo)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        if let proxyErr = vpnManager.diagnostics?.lastError ?? vpnManager.lastSyncError {
                            Text(proxyErr)
                                .font(.caption2)
                                .foregroundStyle(.red)
                                .lineLimit(2)
                        }
                        if vpnManager.manualProxyMode {
                            Text("手动代理模式：设置 → 无线局域网 → ⓘ → 配置代理 → 手动，服务器 127.0.0.1 端口 \(String(vpnManager.activeProxyPort))")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Text("点击右侧开关开始抓包")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    // Live HTTPS Trust Status Pill
                    Button {
                        showCertSetup = true
                    } label: {
                        let trusted = viewModel.caTrustStatus.isTrusted
                        HStack(spacing: 4) {
                            Image(systemName: trusted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                                .font(.caption2.weight(.semibold))
                            Text(trusted ? "HTTPS 已信任" : "待信任证书")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(trusted ? Color.green : Color.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background((trusted ? Color.green : Color.orange).opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }

                Spacer(minLength: 8)

                powerToggleButton
            }

            if vpnManager.isRunning {
                Button {
                    viewModel.sendProxySelfTestRequest()
                } label: {
                    Label("发送一条探测请求", systemImage: "antenna.radiowaves.left.and.right")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(PulseTheme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .foregroundStyle(PulseTheme.accent)
                }
                .buttonStyle(.plain)
            }

            // 3-Column Metrics Strip
            HStack(spacing: 0) {
                heroMetric(
                    title: "已捕获",
                    value: "\(viewModel.stats.total)",
                    color: .primary
                )
                Divider().frame(height: 28)
                heroMetric(
                    title: "HTTPS 已解密",
                    value: "\(viewModel.stats.decrypted)",
                    color: .green
                )
                Divider().frame(height: 28)
                let errorCount = viewModel.stats.errors
                heroMetric(
                    title: "异常响应",
                    value: "\(errorCount)",
                    color: errorCount > 0 ? .orange : .secondary
                )
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    vpnManager.isRunning ? Color.green.opacity(0.28) : Color.primary.opacity(0.06),
                    lineWidth: 1
                )
        )
    }

    /// Circular power toggle: blue when off, green with a halo ring when capturing.
    private var powerToggleButton: some View {
        let running = vpnManager.isRunning
        let tint: Color = running ? .green : PulseTheme.accent

        return Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            Task { await vpnManager.toggle() }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .stroke(tint.opacity(running ? 0.25 : 0.12), lineWidth: 6)
                        .frame(width: 82, height: 82)
                    Circle()
                        .fill(tint.gradient)
                        .frame(width: 68, height: 68)
                        .shadow(color: tint.opacity(0.35), radius: 8, y: 3)
                    if vpnManager.isTransitioning {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "power")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                Text(running ? "已开启" : "已关闭")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(running ? Color.green : .secondary)
            }
            .animation(.easeInOut(duration: 0.2), value: running)
        }
        .buttonStyle(.plain)
        .disabled(vpnManager.isTransitioning)
        .accessibilityLabel(running ? "停止抓包" : "开始抓包")
    }

    private func heroMetric(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(.title2, design: .monospaced).weight(.bold))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .foregroundStyle(color)
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func formatElapsed(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 {
            return String(format: "%02d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    // MARK: - Quick Filter Strip

    private var quickFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: "HTTPS", active: viewModel.query.httpsOnly) {
                    viewModel.query.httpsOnly.toggle()
                }
                filterChip(title: "JSON", active: viewModel.query.contentType == .json) {
                    viewModel.query.contentType = viewModel.query.contentType == .json ? .all : .json
                }
                filterChip(title: "4xx", active: viewModel.query.status == .clientError) {
                    viewModel.query.status = viewModel.query.status == .clientError ? .all : .clientError
                }
                filterChip(title: "5xx", active: viewModel.query.status == .serverError) {
                    viewModel.query.status = viewModel.query.status == .serverError ? .all : .serverError
                }
                filterChip(title: "重放", active: viewModel.query.replayedOnly) {
                    viewModel.query.replayedOnly.toggle()
                }

                if viewModel.query.hasActiveFilters {
                    Button("重置") {
                        viewModel.query = FlowSearchQuery(limit: 1000)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                }
            }
        }
    }

    private func filterChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(active ? .white : .primary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    active ? PulseTheme.accent : PulseTheme.surface,
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.secondary)

            Text(viewModel.query.hasActiveFilters ? "没有符合筛选条件的请求" : "等待网络请求")
                .font(.headline)

            Text(viewModel.query.hasActiveFilters
                 ? "尝试修改关键词或清除筛选条件"
                 : "点击上方「开始抓包」后切换至 Safari 或目标 App，或直接生成示例流量体验搜索与重放。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            if !viewModel.query.hasActiveFilters {
                HStack(spacing: 10) {
                    Button {
                        viewModel.seedSampleData()
                    } label: {
                        Label("生成示例抓包", systemImage: "sparkles")
                            .font(.footnote.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(PulseTheme.accent.opacity(0.12), in: Capsule())
                            .foregroundStyle(PulseTheme.accent)
                    }
                    .buttonStyle(.plain)

                    Button {
                        viewModel.sendLiveTestRequest()
                    } label: {
                        Label("发送测试请求", systemImage: "paperplane")
                            .font(.footnote.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(PulseTheme.surface, in: Capsule())
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }
}

private struct IdentifiableDraft: Identifiable {
    let id = UUID()
    let draft: ReplayRequestDraft
}

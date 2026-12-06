import SwiftUI
import UIKit

struct CaptureHomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var vpnManager: VPNManager
    @StateObject private var viewModel = CaptureViewModel()

    @State private var replayDraft: ReplayRequestDraft?
    @State private var showCertSetup = false
    @State private var showNewComposer = false

    private let rowInsets = EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20)

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                List {
                    Section {
                        statusHeader
                            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 14, trailing: 20))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)

                        quickFilterStrip
                            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 8, trailing: 20))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                    .listSectionSeparator(.hidden)

                    if viewModel.flows.isEmpty {
                        emptyStateView
                            .listRowInsets(rowInsets)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    } else {
                        Section {
                            ForEach(Array(viewModel.flows.enumerated()), id: \.element.id) { idx, flow in
                                NavigationLink(value: flow.id) {
                                    FlowRowView(
                                        flow: flow,
                                        isReplaying: viewModel.isReplayingFlowId == flow.id
                                    )
                                }
                                .pulseGroupedRow(
                                    isFirst: idx == 0,
                                    isLast: idx == viewModel.flows.count - 1
                                )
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
                            PulseSectionHeader(
                                title: vpnManager.isRunning ? "实时请求" : "最近抓包",
                                trailing: "\(viewModel.stats.total)"
                            )
                            .padding(.horizontal, 4)
                        }
                        .listSectionSeparator(.hidden)
                    }
                }
                .pulseListStyle()
                .searchable(text: $viewModel.query.text, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索域名、路径或内容")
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
            .tint(PulseTheme.accent)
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

    // MARK: - Capture Control Panel

    private var statusHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            PulseGroup(cornerRadius: 16) {
                // Top row: Live status + flat capsule switch
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 7) {
                            Circle()
                                .fill(vpnManager.isRunning ? PulseTheme.live : PulseTheme.inkTertiary)
                                .frame(width: 7, height: 7)
                            Text(headline)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(PulseTheme.ink)
                        }

                        if vpnManager.isRunning, let start = vpnManager.connectedDate {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                let elapsed = max(0, Int(context.date.timeIntervalSince(start)))
                                Text("已运行 \(formatElapsed(elapsed))")
                                    .font(.footnote)
                                    .monospacedDigit()
                                    .foregroundStyle(PulseTheme.inkSecondary)
                            }
                        } else {
                            Text("点击右侧开始捕获 HTTP / HTTPS")
                                .font(.footnote)
                                .foregroundStyle(PulseTheme.inkSecondary)
                        }
                    }

                    Spacer(minLength: 8)

                    powerToggleButton
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 15)

                PulseDivider(leadingInset: 16)

                // Middle row: Evenly distributed 3-column metrics
                HStack(spacing: 0) {
                    statColumn(
                        value: viewModel.stats.total,
                        label: "已捕获",
                        color: PulseTheme.ink
                    )
                    statColumn(
                        value: viewModel.stats.decrypted,
                        label: "已解密",
                        color: viewModel.stats.decrypted > 0 ? PulseTheme.live : PulseTheme.ink
                    )
                    statColumn(
                        value: viewModel.stats.errors,
                        label: "异常",
                        color: viewModel.stats.errors > 0 ? Color.orange : PulseTheme.ink
                    )
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                PulseDivider(leadingInset: 16)

                // Bottom utility strip: Certificate status + quick probe / port
                HStack(spacing: 12) {
                    Button {
                        showCertSetup = true
                    } label: {
                        let trusted = viewModel.caTrustStatus.isTrusted
                        HStack(spacing: 5) {
                            Image(systemName: trusted ? "checkmark.seal.fill" : "exclamationmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(trusted ? PulseTheme.live : Color.orange)
                            Text(trusted ? "根证书已信任" : "根证书未信任，去配置")
                                .font(.footnote)
                                .foregroundStyle(trusted ? PulseTheme.inkSecondary : Color.orange)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(PulseTheme.inkTertiary)
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 8)

                    if vpnManager.isRunning {
                        Button {
                            viewModel.sendProxySelfTestRequest()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .font(.system(size: 11))
                                Text("发送探测")
                                    .font(.footnote.weight(.medium))
                            }
                            .foregroundStyle(PulseTheme.accent)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("127.0.0.1:\(String(vpnManager.activeProxyPort))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
            }

            if let proxyErr = vpnManager.diagnostics?.lastError ?? vpnManager.lastSyncError, vpnManager.isRunning {
                PulseNotice(systemImage: "exclamationmark.triangle", text: proxyErr, tint: .red)
            }

            if vpnManager.manualProxyMode {
                PulseNotice(
                    systemImage: "wifi",
                    text: "手动代理模式：设置 → 无线局域网 → ⓘ → 配置代理 → 手动，服务器 127.0.0.1，端口 \(String(vpnManager.activeProxyPort))",
                    tint: .orange
                )
            }
        }
    }

    private var headline: String {
        if vpnManager.isTransitioning { return vpnManager.statusLabel }
        return vpnManager.isRunning ? "正在抓包" : "准备就绪"
    }

    /// Flat capsule power toggle: Sky Blue when idle, Emerald when running.
    private var powerToggleButton: some View {
        let running = vpnManager.isRunning

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task { await vpnManager.toggle() }
        } label: {
            HStack(spacing: 6) {
                if vpnManager.isTransitioning {
                    ProgressView()
                        .tint(Color.white)
                        .controlSize(.mini)
                } else {
                    Image(systemName: "power")
                        .font(.system(size: 13, weight: .bold))
                }
                Text(running ? "停止" : "开始")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(
                running ? PulseTheme.live : PulseTheme.accent,
                in: Capsule()
            )
            .animation(.easeInOut(duration: 0.18), value: running)
        }
        .buttonStyle(.plain)
        .disabled(vpnManager.isTransitioning)
        .accessibilityLabel(running ? "停止抓包" : "开始抓包")
    }

    private func statColumn(value: Int, label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption)
                .foregroundStyle(PulseTheme.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
            HStack(spacing: 6) {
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
                    Button("清除") {
                        viewModel.query = FlowSearchQuery(limit: 1000)
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                }
            }
        }
    }

    /// Monochrome chip: gray when off, solid primary when on.
    private func filterChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        PulseChip(title: title, active: active, action: action)
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        VStack(spacing: 10) {
            Text(viewModel.query.hasActiveFilters ? "没有符合条件的请求" : "暂无请求")
                .font(.headline)
                .foregroundStyle(PulseTheme.ink)

            Text(viewModel.query.hasActiveFilters
                 ? "修改关键词或清除筛选条件"
                 : "开启抓包后切换到 Safari 或目标 App")
                .font(.subheadline)
                .foregroundStyle(PulseTheme.inkSecondary)
                .multilineTextAlignment(.center)

            if !viewModel.query.hasActiveFilters {
                HStack(spacing: 20) {
                    Button("生成示例数据") { viewModel.seedSampleData() }
                    Button("发送测试请求") { viewModel.sendLiveTestRequest() }
                }
                .font(.subheadline)
                .foregroundStyle(PulseTheme.accent)
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

private struct IdentifiableDraft: Identifiable {
    let id = UUID()
    let draft: ReplayRequestDraft
}

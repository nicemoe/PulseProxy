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

                        quickFilterStrip
                            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 8, trailing: 20))
                            .listRowSeparator(.hidden)
                    }

                    if viewModel.flows.isEmpty {
                        emptyStateView
                            .listRowInsets(rowInsets)
                            .listRowSeparator(.hidden)
                    } else {
                        Section {
                            ForEach(viewModel.flows) { flow in
                                NavigationLink(value: flow.id) {
                                    FlowRowView(
                                        flow: flow,
                                        isReplaying: viewModel.isReplayingFlowId == flow.id
                                    )
                                }
                                .listRowInsets(rowInsets)
                                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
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
                                Spacer()
                                Text("\(viewModel.stats.total)")
                                    .monospacedDigit()
                            }
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .textCase(nil)
                            .padding(.horizontal, 4)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(PulseTheme.background)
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
            .tint(.primary)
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

    // MARK: - Status header (no card)

    private var statusHeader: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(headline)
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.primary)

                    if vpnManager.isRunning, let start = vpnManager.connectedDate {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let elapsed = max(0, Int(context.date.timeIntervalSince(start)))
                            Text("已运行 \(formatElapsed(elapsed))")
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("轻点开关开始抓取 HTTP / HTTPS")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                powerToggleButton
            }

            HStack(alignment: .firstTextBaseline, spacing: 28) {
                metric(value: viewModel.stats.total, label: "请求", color: .primary)
                metric(value: viewModel.stats.decrypted, label: "已解密", color: .primary)
                metric(value: viewModel.stats.errors, label: "异常",
                       color: viewModel.stats.errors > 0 ? .orange : .primary)
                Spacer(minLength: 0)
            }

            HStack(spacing: 16) {
                Button {
                    showCertSetup = true
                } label: {
                    let trusted = viewModel.caTrustStatus.isTrusted
                    HStack(spacing: 5) {
                        Circle()
                            .fill(trusted ? Color.green : Color.orange)
                            .frame(width: 6, height: 6)
                        Text(trusted ? "证书已信任" : "证书未信任")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                if vpnManager.isRunning {
                    Button {
                        viewModel.sendProxySelfTestRequest()
                    } label: {
                        Text("发送探测请求")
                            .font(.footnote)
                            .foregroundStyle(PulseTheme.accent)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)
            }

            if let proxyErr = vpnManager.diagnostics?.lastError ?? vpnManager.lastSyncError, vpnManager.isRunning {
                Text(proxyErr)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }

            if vpnManager.manualProxyMode {
                Text("手动代理模式：设置 → 无线局域网 → ⓘ → 配置代理 → 手动，服务器 127.0.0.1，端口 \(String(vpnManager.activeProxyPort))")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var headline: String {
        if vpnManager.isTransitioning { return vpnManager.statusLabel }
        return vpnManager.isRunning ? "抓包中" : "未开启"
    }

    /// Flat power switch: solid fill, no gradient, no shadow, no halo.
    private var powerToggleButton: some View {
        let running = vpnManager.isRunning

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task { await vpnManager.toggle() }
        } label: {
            ZStack {
                Circle()
                    .fill(running ? Color.green : Color(.systemGray5))
                    .frame(width: 60, height: 60)
                if vpnManager.isTransitioning {
                    ProgressView()
                        .tint(running ? .white : .primary)
                } else {
                    Image(systemName: "power")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(running ? Color.white : Color.primary)
                }
            }
            .animation(.easeInOut(duration: 0.18), value: running)
        }
        .buttonStyle(.plain)
        .disabled(vpnManager.isTransitioning)
        .accessibilityLabel(running ? "停止抓包" : "开始抓包")
    }

    private func metric(value: Int, label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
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
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(active ? Color(.systemBackground) : Color.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? Color.primary : PulseTheme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        VStack(spacing: 10) {
            Text(viewModel.query.hasActiveFilters ? "没有符合条件的请求" : "暂无请求")
                .font(.headline)
                .foregroundStyle(.primary)

            Text(viewModel.query.hasActiveFilters
                 ? "修改关键词或清除筛选条件"
                 : "开启抓包后切换到 Safari 或目标 App")
                .font(.subheadline)
                .foregroundStyle(.secondary)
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

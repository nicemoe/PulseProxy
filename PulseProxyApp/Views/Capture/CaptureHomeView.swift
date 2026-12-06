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
                            .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 6, trailing: 20))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)

                        listSearchBar
                            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 6, trailing: 20))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)

                        quickFilterStrip
                            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 2, trailing: 20))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)

                        if viewModel.flows.isEmpty {
                            emptyStateView
                                .listRowInsets(rowInsets)
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        } else {
                            let lastFlowId = viewModel.flows.last?.id
                            HStack(spacing: 8) {
                                HStack(spacing: 5) {
                                    if vpnManager.isRunning {
                                        Circle()
                                            .fill(PulseTheme.live)
                                            .frame(width: 6, height: 6)
                                    }
                                    Text(vpnManager.isRunning ? "实时请求" : "最近抓包")
                                        .font(.system(size: 12, weight: .medium))
                                }
                                .foregroundStyle(vpnManager.isRunning ? PulseTheme.live : PulseTheme.inkSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    vpnManager.isRunning ? PulseTheme.live.opacity(0.10) : PulseTheme.surface,
                                    in: Capsule()
                                )

                                Spacer(minLength: 8)

                                Text("\(viewModel.stats.total)")
                                    .font(.footnote.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundStyle(PulseTheme.inkSecondary)
                            }
                            .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 2, trailing: 20))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)

                            ForEach(viewModel.flows) { flow in
                                NavigationLink(value: flow.id) {
                                    FlowRowView(
                                        flow: flow,
                                        isReplaying: viewModel.isReplayingFlowId == flow.id
                                    )
                                }
                                .pulseCleanRow(isLast: flow.id == lastFlowId)
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    Button {
                                        viewModel.quickReplay(flow)
                                    } label: {
                                        Label("重放", systemImage: "arrow.clockwise")
                                    }
                                    .tint(PulseTheme.accent)

                                    Button {
                                        let full = CaptureDatabase.shared.fetchFlow(id: flow.id) ?? flow
                                        replayDraft = ReplayRequestDraft(from: full)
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
                                        let full = CaptureDatabase.shared.fetchFlow(id: flow.id) ?? flow
                                        UIPasteboard.general.string = CurlExporter.toCurl(full)
                                        viewModel.showToast("已复制 cURL 命令")
                                    } label: {
                                        Label("cURL", systemImage: "terminal")
                                    }
                                    .tint(.gray)
                                }
                            }
                        }
                    }
                    .listSectionSeparator(.hidden)
                }
                .pulseListStyle()
                .listSectionSpacing(0)
                .contentMargins(.top, 0, for: .scrollContent)
                .scrollDismissesKeyboard(.interactively)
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
            .navigationTitle("猎手")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showNewComposer = true
                    } label: {
                        Image(systemName: "arrow.clockwise.circle")
                            .foregroundStyle(PulseTheme.accent)
                    }
                    .accessibilityLabel("重放 / 新建调试请求")

                    Button {
                        viewModel.isShowingFilterSheet = true
                    } label: {
                        Image(systemName: viewModel.query.hasActiveFilters
                              ? "line.3.horizontal.decrease.circle.fill"
                              : "line.3.horizontal.decrease.circle")
                            .foregroundStyle(PulseTheme.accent)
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

    // MARK: - Capture Control Header (full-width flat bar aligned with search bar)

    private var statusHeader: some View {
        VStack(spacing: 11) {
            powerActionBar

            // Single compact status strip: Certificate on left, color-coded stat capsules on right
            HStack(spacing: 6) {
                Button {
                    showCertSetup = true
                } label: {
                    let trusted = viewModel.caTrustStatus.isTrusted
                    HStack(spacing: 4) {
                        Image(systemName: trusted ? "checkmark.seal.fill" : "exclamationmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(trusted ? PulseTheme.live : Color.orange)
                        Text(trusted ? "证书已信任" : "证书未信任")
                            .font(.footnote)
                            .foregroundStyle(trusted ? PulseTheme.inkSecondary : Color.orange)
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(PulseTheme.inkTertiary)
                    }
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    statCapsule(label: "捕获", value: viewModel.stats.total, color: PulseTheme.accent)
                    statCapsule(label: "解密", value: viewModel.stats.decrypted, color: PulseTheme.live)
                    statCapsule(label: "异常", value: viewModel.stats.errors, color: Color.orange)
                }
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

            PulseDivider()
                .padding(.top, 2)
        }
    }

    /// Prominent 64pt hero action bar: Sky Blue when idle, Emerald Green while capturing.
    private var powerActionBar: some View {
        let running = vpnManager.isRunning

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task { await vpnManager.toggle() }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.20))
                        .frame(width: 40, height: 40)

                    if vpnManager.isTransitioning {
                        ProgressView()
                            .tint(Color.white)
                            .controlSize(.small)
                    } else {
                        Image(systemName: "power")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Color.white)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(vpnManager.isTransitioning
                         ? vpnManager.statusLabel
                         : (running ? "正在抓包" : "开始抓包"))
                        .font(.system(size: 16.5, weight: .semibold))
                        .foregroundStyle(Color.white)

                    if running, let start = vpnManager.connectedDate {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let elapsed = max(0, Int(context.date.timeIntervalSince(start)))
                            Text("已运行 \(formatElapsed(elapsed)) · 127.0.0.1:\(String(vpnManager.activeProxyPort))")
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(Color.white.opacity(0.86))
                                .lineLimit(1)
                        }
                    } else {
                        Text("本机 HTTP / HTTPS 流量捕获")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white.opacity(0.86))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                if !vpnManager.isTransitioning {
                    Text(running ? "停止" : "GO")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.20), in: Capsule())
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 64)
            .frame(maxWidth: .infinity)
            .background(
                running ? PulseTheme.live : PulseTheme.accent,
                in: RoundedRectangle(cornerRadius: 15, style: .continuous)
            )
            .animation(.easeInOut(duration: 0.18), value: running)
        }
        .buttonStyle(.plain)
        .disabled(vpnManager.isTransitioning)
        .accessibilityLabel(running ? "停止抓包" : "开始抓包")
    }

    /// Always-visible inline search bar positioned logically with the request list below the capture zone.
    private var listSearchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(PulseTheme.inkSecondary)

            TextField("搜索域名、路径或内容", text: $viewModel.query.text)
                .font(.subheadline)
                .foregroundStyle(PulseTheme.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)

            if !viewModel.query.text.isEmpty {
                Button {
                    viewModel.query.text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(PulseTheme.inkTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func statCapsule(label: String, value: Int, color: Color) -> some View {
        Text("\(label) \(value)")
            .font(.system(size: 11.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.10), in: Capsule())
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
        VStack(spacing: 8) {
            Text(viewModel.query.hasActiveFilters ? "没有符合条件的请求" : "暂无请求")
                .font(.system(size: 17.5, weight: .semibold))
                .foregroundStyle(PulseTheme.ink)

            Text(viewModel.query.hasActiveFilters
                 ? "修改关键词或清除筛选条件"
                 : "开启抓包后切换到 Safari 或目标 App")
                .font(.system(size: 14.5))
                .foregroundStyle(PulseTheme.inkSecondary)
                .multilineTextAlignment(.center)

            if !viewModel.query.hasActiveFilters {
                HStack(spacing: 22) {
                    Button("生成示例数据") { viewModel.seedSampleData() }
                    Button("发送测试请求") {
                        if vpnManager.isRunning {
                            viewModel.sendProxySelfTestRequest()
                        } else {
                            viewModel.sendLiveTestRequest()
                        }
                    }
                }
                .font(.system(size: 14.5))
                .foregroundStyle(PulseTheme.accent)
                .buttonStyle(.plain)
                .padding(.top, 4)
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

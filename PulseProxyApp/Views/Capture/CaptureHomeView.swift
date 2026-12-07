import SwiftUI
import UIKit

struct CaptureHomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var vpnManager: VPNManager
    @StateObject private var viewModel = CaptureViewModel()

    @State private var replayDraft: ReplayRequestDraft?
    @State private var showCertSetup = false
    @State private var showNewComposer = false

    private let rowInsets = EdgeInsets(top: 10, leading: PulseTheme.inset, bottom: 10, trailing: PulseTheme.inset)

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    PulseInlineSearchBar(text: $viewModel.query.text, placeholder: "搜索域名、路径或内容")
                    PulseDivider()

                    List {
                        Section {
                            compactCaptureCard
                                .listRowInsets(EdgeInsets(top: 10, leading: PulseTheme.inset, bottom: 6, trailing: PulseTheme.inset))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)

                            quickFilterStrip
                                .listRowInsets(EdgeInsets(top: 2, leading: PulseTheme.inset, bottom: 6, trailing: PulseTheme.inset))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)

                            PulseDivider()
                                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)

                            if viewModel.flows.isEmpty {
                                emptyStateView
                                    .listRowInsets(rowInsets)
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(Color.clear)
                            } else {
                                let lastFlowId = viewModel.flows.last?.id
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
                    .refreshable {
                        vpnManager.refreshSystemProxySummary()
                        viewModel.reload()
                        viewModel.refreshCATrustStatus()
                    }
                }
                .background(PulseTheme.background)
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

                if let toast = viewModel.toastMessage {
                    ToastBanner(message: toast)
                        .padding(.bottom, 14)
                }
            }
            .navigationTitle("蓝猎手")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showNewComposer = true
                    } label: {
                        PulseToolbarLineIcon(systemName: "paperplane")
                    }
                    .accessibilityLabel("新建 / 重放请求")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        viewModel.isShowingFilterSheet = true
                    } label: {
                        PulseToolbarLineIcon(
                            systemName: "line.3.horizontal.decrease",
                            active: viewModel.query.hasActiveFilters
                        )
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

    // MARK: - 极简轻量抓包控制条（去掉厚重纯色大砖块，与 Sign 轻卡片+胶囊按钮风格统一）

    private var compactCaptureCard: some View {
        let running = vpnManager.isRunning
        let trusted = viewModel.caTrustStatus.isTrusted
        let stateColor: Color = running ? PulseTheme.live : PulseTheme.accent

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(stateColor.opacity(0.10))
                        .frame(width: 40, height: 40)

                    if vpnManager.isTransitioning {
                        ProgressView()
                            .tint(stateColor)
                            .controlSize(.small)
                    } else {
                        Image(systemName: running ? "waveform" : "power")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(stateColor)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(vpnManager.isTransitioning ? vpnManager.statusLabel : (running ? "正在抓包" : "抓包已就绪"))
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(PulseTheme.ink)

                        if running {
                            Circle()
                                .fill(PulseTheme.live)
                                .frame(width: 6, height: 6)
                        }
                    }

                    HStack(spacing: 6) {
                        if running, let start = vpnManager.connectedDate {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                let elapsed = max(0, Int(context.date.timeIntervalSince(start)))
                                Text("\(formatElapsed(elapsed)) · 捕获 \(viewModel.stats.total) · 解密 \(viewModel.stats.decrypted)")
                                    .font(.system(size: 12))
                                    .monospacedDigit()
                                    .foregroundStyle(PulseTheme.inkSecondary)
                                    .lineLimit(1)
                            }
                        } else {
                            Button {
                                showCertSetup = true
                            } label: {
                                HStack(spacing: 3) {
                                    Circle()
                                        .fill(trusted ? PulseTheme.live : Color.orange)
                                        .frame(width: 5.5, height: 5.5)
                                    Text(trusted ? "证书已信任" : "点击配置证书")
                                        .font(.system(size: 12))
                                        .foregroundStyle(trusted ? PulseTheme.inkSecondary : Color.orange)
                                    if viewModel.stats.total > 0 {
                                        Text("· 共 \(viewModel.stats.total) 条")
                                            .font(.system(size: 12))
                                            .monospacedDigit()
                                            .foregroundStyle(PulseTheme.inkTertiary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Spacer(minLength: 6)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Task { await vpnManager.toggle() }
                } label: {
                    Text(running ? "停止" : "启动")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(running ? PulseTheme.live : PulseTheme.accent)
                        .frame(width: 64, height: 31)
                        .background(
                            (running ? PulseTheme.live : PulseTheme.accent).opacity(0.12),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .disabled(vpnManager.isTransitioning)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(PulseTheme.hairline, lineWidth: 0.5)
            )

            if let proxyErr = vpnManager.diagnostics?.lastError ?? vpnManager.lastSyncError, vpnManager.isRunning {
                PulseNotice(systemImage: "exclamationmark.triangle", text: proxyErr, tint: .red)
            }

            if vpnManager.manualProxyMode {
                PulseNotice(
                    systemImage: "wifi",
                    text: "手动代理：设置 → 无线局域网 → ⓘ → 配置代理 → 手动 127.0.0.1:\(String(vpnManager.activeProxyPort))",
                    tint: .orange
                )
            }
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
                    .font(.system(size: 12))
                    .foregroundStyle(PulseTheme.inkSecondary)
                    .padding(.leading, 4)
                }
            }
        }
    }

    private func filterChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        PulseChip(title: title, active: active, action: action)
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        VStack(spacing: 10) {
            Image(systemName: "arrow.up.arrow.down.circle")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(PulseTheme.inkTertiary)

            Text(viewModel.query.hasActiveFilters ? "没有符合条件的请求" : "暂无抓包请求")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(PulseTheme.ink)

            Text(viewModel.query.hasActiveFilters
                 ? "修改关键词或清除筛选条件"
                 : "点击上方「启动」后切换到浏览器或目标应用")
                .font(.system(size: 13))
                .foregroundStyle(PulseTheme.inkSecondary)
                .multilineTextAlignment(.center)

            if !viewModel.query.hasActiveFilters {
                HStack(spacing: 20) {
                    Button("生成示例数据") { viewModel.seedSampleData() }
                    Button("发送测试请求") {
                        if vpnManager.isRunning {
                            viewModel.sendProxySelfTestRequest()
                        } else {
                            viewModel.sendLiveTestRequest()
                        }
                    }
                }
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(PulseTheme.accent)
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 64)
    }
}

private struct IdentifiableDraft: Identifiable {
    let id = UUID()
    let draft: ReplayRequestDraft
}

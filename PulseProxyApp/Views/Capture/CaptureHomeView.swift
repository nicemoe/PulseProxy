import SwiftUI
import UIKit

struct CaptureHomeView: View {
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
                        controlCard
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }

                    Section {
                        quickFilterStrip
                            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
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
                                Text("\(viewModel.flows.count) 条")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .searchable(text: $viewModel.query.text, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索域名、路径或内容…")
                .onChange(of: viewModel.query) { _, _ in
                    viewModel.reload()
                }
                .onChange(of: vpnManager.status) { _, _ in
                    viewModel.reload()
                }
                .refreshable {
                    viewModel.reload()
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
                        Image(systemName: "paperplane")
                    }
                    .accessibilityLabel("新建调试请求")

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
            .sheet(isPresented: $showCertSetup) {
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
                viewModel.reload()
            }
        }
    }

    // MARK: - Minimalist Capture Control Card

    private var controlCard: some View {
        MinimalistCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(vpnManager.isRunning ? Color.green : Color.secondary.opacity(0.35))
                            .frame(width: 10, height: 10)
                            .overlay {
                                if vpnManager.isRunning {
                                    Circle()
                                        .stroke(Color.green.opacity(0.35), lineWidth: 5)
                                }
                            }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(vpnManager.statusLabel)
                                .font(.headline)
                            Text(vpnManager.isRunning
                                 ? "本地代理 127.0.0.1:\(AppConfig.proxyPort) · HTTPS 解密已就绪"
                                 : "点击右侧按钮启动本机 HTTP / HTTPS 抓包")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    Button {
                        Task { await vpnManager.toggle() }
                    } label: {
                        HStack(spacing: 5) {
                            if vpnManager.isTransitioning {
                                ProgressView()
                                    .tint(.white)
                                    .controlSize(.mini)
                            } else {
                                Image(systemName: vpnManager.isRunning ? "stop.fill" : "play.fill")
                                    .font(.caption.weight(.bold))
                            }
                            Text(vpnManager.isRunning ? "停止" : "开始")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(
                            vpnManager.isRunning ? Color.red.opacity(0.9) : PulseTheme.accent,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(vpnManager.isTransitioning)
                }

                Divider()

                HStack(spacing: 14) {
                    metricItem(title: "已捕获", value: "\(viewModel.flows.count)")
                    metricItem(title: "HTTPS", value: "\(viewModel.flows.filter(\.isHTTPS).count)")
                    metricItem(title: "异常", value: "\(viewModel.flows.filter { ($0.statusCode ?? 0) >= 400 || $0.errorMessage != nil }.count)")
                    Spacer()
                    Button {
                        showCertSetup = true
                    } label: {
                        Label("HTTPS 证书", systemImage: "checkmark.shield")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(PulseTheme.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(PulseTheme.accent.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func metricItem(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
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
                        viewModel.query = FlowSearchQuery(limit: 250)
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

            Text(viewModel.query.hasActiveFilters ? "没有符合筛选条件的请求" : "暂无抓包记录")
                .font(.headline)

            Text(viewModel.query.hasActiveFilters
                 ? "尝试修改关键词或清除筛选条件"
                 : "开启上方抓包开关后切换至目标 App，或直接生成示例流量体验界面与重放功能。")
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
        .padding(.vertical, 44)
    }
}

private struct IdentifiableDraft: Identifiable {
    let id = UUID()
    let draft: ReplayRequestDraft
}

import SwiftUI

struct HistoryHomeView: View {
    @StateObject private var viewModel = HistoryViewModel()
    @State private var renamingSession: CaptureSession?
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Global Search Scope Picker (visible whenever user is searching or filtering)
                scopeHeader

                if viewModel.isSearchMode {
                    searchResultsList
                } else {
                    sessionsList
                }
            }
            .background(PulseTheme.background)
            .navigationTitle("历史抓包")
            .searchable(
                text: $viewModel.query.text,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: searchPlaceholder
            )
            .onChange(of: viewModel.query) { _, _ in
                viewModel.performSearch()
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        viewModel.isShowingFilterSheet = true
                    } label: {
                        Image(systemName: viewModel.query.hasActiveFilters
                              ? "line.3.horizontal.decrease.circle.fill"
                              : "line.3.horizontal.decrease.circle")
                    }
                }
            }
            .sheet(isPresented: $viewModel.isShowingFilterSheet) {
                FilterSheetView(query: $viewModel.query)
            }
            .navigationDestination(for: CaptureSession.self) { session in
                SessionDetailView(session: session)
            }
            .navigationDestination(for: String.self) { flowId in
                FlowDetailView(flowId: flowId)
            }
            .alert("重命名抓包会话", isPresented: Binding(
                get: { renamingSession != nil },
                set: { if !$0 { renamingSession = nil } }
            )) {
                TextField("会话名称", text: $renameText)
                Button("取消", role: .cancel) { renamingSession = nil }
                Button("保存") {
                    if let target = renamingSession {
                        viewModel.renameSession(target, newTitle: renameText)
                    }
                    renamingSession = nil
                }
            }
            .onAppear {
                viewModel.reloadSessions()
                if viewModel.isSearchMode {
                    viewModel.performSearch()
                }
            }
        }
    }

    private var searchPlaceholder: String {
        switch viewModel.query.scope {
        case .all: return "全局搜索域名、路径、请求/响应内容…"
        case .domain: return "按域名搜索（如 api.github.com）…"
        case .path: return "按接口路径或 Query 搜索…"
        case .content: return "按请求体 / 响应体内容搜索…"
        case .headers: return "按 Header 名称或值搜索…"
        }
    }

    private var scopeHeader: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchScope.allCases) { scope in
                    let active = viewModel.query.scope == scope
                    Button {
                        viewModel.query.scope = scope
                    } label: {
                        Text(scope.rawValue)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(active ? Color(.systemBackground) : Color.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                active ? Color.primary : PulseTheme.surface,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }

                if viewModel.query.hasActiveFilters {
                    Button("清除筛选") {
                        viewModel.query = FlowSearchQuery(limit: 400)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    // MARK: - Search Results View

    private var searchResultsList: some View {
        Group {
            if viewModel.isSearching && viewModel.searchResults.isEmpty {
                ProgressView("搜索历史记录中…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.searchResults.isEmpty {
                ContentUnavailableView.search(text: viewModel.query.text)
            } else {
                List {
                    Section {
                        ForEach(viewModel.searchResults) { flow in
                            NavigationLink(value: flow.id) {
                                FlowRowView(
                                    flow: flow,
                                    matchContext: viewModel.matchContext(for: flow)
                                )
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    viewModel.deleteFlow(flow)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text("匹配结果（跨全部历史会话）")
                            Spacer()
                            Text("\(viewModel.searchResults.count) 条")
                                .font(.system(.caption, design: .monospaced))
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }

    // MARK: - Sessions List View

    private var sessionsList: some View {
        Group {
            if viewModel.sessions.isEmpty {
                ContentUnavailableView(
                    "暂无历史抓包记录",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("每次开启抓包或重放请求都会自动归档到这里，并支持按域名、Header 和正文内容全文检索。")
                )
            } else {
                List {
                    ForEach(groupedSessions, id: \.title) { group in
                        Section(group.title) {
                            ForEach(group.items) { session in
                                NavigationLink(value: session) {
                                    SessionRowView(session: session)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        viewModel.deleteSession(session)
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                    Button {
                                        renameText = session.title
                                        renamingSession = session
                                    } label: {
                                        Label("重命名", systemImage: "pencil")
                                    }
                                    .tint(.indigo)
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .refreshable {
                    viewModel.reloadSessions()
                }
            }
        }
    }

    private var groupedSessions: [(title: String, items: [CaptureSession])] {
        let cal = Calendar.current
        var today: [CaptureSession] = []
        var yesterday: [CaptureSession] = []
        var earlier: [CaptureSession] = []

        for s in viewModel.sessions {
            if cal.isDateInToday(s.startedAt) {
                today.append(s)
            } else if cal.isDateInYesterday(s.startedAt) {
                yesterday.append(s)
            } else {
                earlier.append(s)
            }
        }

        var result: [(String, [CaptureSession])] = []
        if !today.isEmpty { result.append(("今天", today)) }
        if !yesterday.isEmpty { result.append(("昨天", yesterday)) }
        if !earlier.isEmpty { result.append(("更早", earlier)) }
        return result
    }
}

private struct SessionRowView: View {
    let session: CaptureSession

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if session.isActive {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 7, height: 7)
                }
                Text(session.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text("\(session.requestCount) 条")
                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                    .foregroundStyle(PulseTheme.accent)
            }

            HStack(spacing: 8) {
                Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: session.totalBytes, countStyle: .file))
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }

            if !session.sampleHosts.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(session.sampleHosts, id: \.self) { host in
                            TagPill(text: host)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

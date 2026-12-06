import SwiftUI

struct HistoryHomeView: View {
    @StateObject private var viewModel = HistoryViewModel()
    @State private var renamingSession: CaptureSession?
    @State private var renameText = ""

    private let rowInsets = EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20)

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isSearchMode {
                    searchResultsList
                } else {
                    sessionsList
                }
            }
            .background(PulseTheme.background)
            .navigationTitle("历史")
            .searchable(
                text: $viewModel.query.text,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: searchPlaceholder
            )
            .onChange(of: viewModel.query) { _, _ in
                viewModel.performSearch()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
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
            .sheet(isPresented: $viewModel.isShowingFilterSheet) {
                FilterSheetView(query: $viewModel.query)
            }
            .navigationDestination(for: CaptureSession.self) { session in
                SessionDetailView(session: session)
            }
            .navigationDestination(for: String.self) { flowId in
                FlowDetailView(flowId: flowId)
            }
            .alert("重命名", isPresented: Binding(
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
        case .all: return "搜索域名、路径或内容"
        case .domain: return "按域名搜索"
        case .path: return "按路径或 Query 搜索"
        case .content: return "按请求体 / 响应体搜索"
        case .headers: return "按 Header 搜索"
        }
    }

    // MARK: - Scope chips

    private var scopeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(SearchScope.allCases) { scope in
                    PulseChip(title: scope.rawValue, active: viewModel.query.scope == scope) {
                        viewModel.query.scope = scope
                    }
                }

                if viewModel.query.hasActiveFilters {
                    Button("清除") {
                        viewModel.query = FlowSearchQuery(limit: 400)
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                }
            }
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 8, trailing: 20))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    // MARK: - Search results

    private var searchResultsList: some View {
        List {
            scopeChips

            if viewModel.isSearching && viewModel.searchResults.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .padding(.vertical, 40)
                .listRowSeparator(.hidden)
            } else if viewModel.searchResults.isEmpty {
                emptyText(title: "没有匹配的请求", subtitle: "换个关键词，或切换搜索范围")
            } else {
                Section {
                    ForEach(Array(viewModel.searchResults.enumerated()), id: \.element.id) { idx, flow in
                        NavigationLink(value: flow.id) {
                            FlowRowView(flow: flow, matchContext: viewModel.matchContext(for: flow))
                        }
                        .pulseGroupedRow(
                            isFirst: idx == 0,
                            isLast: idx == viewModel.searchResults.count - 1
                        )
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                viewModel.deleteFlow(flow)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    sectionHeader("\(viewModel.searchResults.count) 条匹配")
                }
                .listSectionSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Sessions

    private var sessionsList: some View {
        List {
            scopeChips

            if viewModel.sessions.isEmpty {
                emptyText(title: "暂无记录", subtitle: "每次抓包都会自动保存在这里")
            } else {
                ForEach(groupedSessions, id: \.title) { group in
                    Section {
                        ForEach(Array(group.items.enumerated()), id: \.element.id) { idx, session in
                            NavigationLink(value: session) {
                                SessionRowView(session: session, compactTitle: group.compact)
                            }
                            .pulseGroupedRow(
                                isFirst: idx == 0,
                                isLast: idx == group.items.count - 1
                            )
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
                                .tint(.gray)
                            }
                        }
                    } header: {
                        sectionHeader(group.title)
                    }
                    .listSectionSeparator(.hidden)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable {
            viewModel.reloadSessions()
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        PulseSectionHeader(title: text)
            .padding(.horizontal, 4)
    }

    private func emptyText(title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(PulseTheme.ink)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(PulseTheme.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    /// `compact` = today / yesterday, where the time alone is enough.
    private var groupedSessions: [(title: String, compact: Bool, items: [CaptureSession])] {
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

        var result: [(String, Bool, [CaptureSession])] = []
        if !today.isEmpty { result.append(("今天", true, today)) }
        if !yesterday.isEmpty { result.append(("昨天", true, yesterday)) }
        if !earlier.isEmpty { result.append(("更早", false, earlier)) }
        return result
    }
}

// MARK: - Session row

private struct SessionRowView: View {
    let session: CaptureSession
    let compactTitle: Bool

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M月d日 HH:mm"
        return f
    }()

    /// Default (date-time) names are shortened to the time under 今天/昨天; custom names are kept.
    private var displayTitle: String {
        let isDefaultName = session.title == CaptureDatabase.sessionTitle(for: session.startedAt)
            || session.title.range(of: #"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}(:\d{2})?$"#, options: .regularExpression) != nil
            || session.title.range(of: #"^\d{2}-\d{2} \d{2}:\d{2}$"#, options: .regularExpression) != nil
        guard isDefaultName else { return session.title }
        return compactTitle
            ? Self.timeFormatter.string(from: session.startedAt)
            : Self.dateTimeFormatter.string(from: session.startedAt)
    }

    private var durationText: String? {
        guard let end = session.endedAt else { return nil }
        let s = max(0, Int(end.timeIntervalSince(session.startedAt)))
        if s < 60 { return "\(s) 秒" }
        if s < 3600 { return "\(s / 60) 分钟" }
        return String(format: "%d 小时 %d 分", s / 3600, (s % 3600) / 60)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(displayTitle)
                        .font(.body.weight(.medium))
                        .foregroundStyle(PulseTheme.ink)
                        .monospacedDigit()
                        .lineLimit(1)
                    if session.isActive {
                        Circle()
                            .fill(PulseTheme.live)
                            .frame(width: 6, height: 6)
                    }
                }

                Text(session.sampleHosts.isEmpty ? "无请求" : session.sampleHosts.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(PulseTheme.inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                Text("\(session.requestCount)")
                    .font(.body.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(PulseTheme.ink)
                Text([durationText, ByteCountFormatter.string(fromByteCount: session.totalBytes, countStyle: .file)]
                        .compactMap { $0 }
                        .joined(separator: " · "))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(PulseTheme.inkTertiary)
            }
        }
        .padding(.vertical, 2)
    }
}

import SwiftUI

struct SessionDetailView: View {
    let session: CaptureSession

    @State private var flows: [CapturedFlow] = []
    @State private var query: FlowSearchQuery
    @State private var showFilterSheet = false
    @State private var harExportURL: URL?

    init(session: CaptureSession) {
        self.session = session
        self._query = State(initialValue: FlowSearchQuery(sessionId: session.id, limit: 500))
    }

    var body: some View {
        VStack(spacing: 0) {
            PulseInlineSearchBar(text: $query.text, placeholder: "在本会话中搜索")
            PulseDivider()

            List {
                Section {
                    if flows.isEmpty {
                        VStack(spacing: 8) {
                            Text("没有匹配的请求")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(PulseTheme.ink)
                            Text("修改关键词或清除筛选条件")
                                .font(.system(size: 13))
                                .foregroundStyle(PulseTheme.inkSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 56)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    } else {
                        let lastFlowId = flows.last?.id
                        let sizeStr = ByteCountFormatter.string(fromByteCount: session.totalBytes, countStyle: .file)
                        let startStr = session.startedAt.formatted(date: .omitted, time: .shortened)
                        PulseSectionHeader(
                            title: "\(flows.count) 条请求 · \(sizeStr)",
                            trailing: "始于 \(startStr)"
                        )
                        .listRowInsets(EdgeInsets(top: 8, leading: PulseTheme.inset, bottom: 2, trailing: PulseTheme.inset))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)

                        ForEach(flows) { flow in
                            NavigationLink(value: flow.id) {
                                FlowRowView(flow: flow)
                            }
                            .pulseCleanRow(isLast: flow.id == lastFlowId)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    CaptureDatabase.shared.deleteFlow(id: flow.id)
                                    loadFlows()
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .listSectionSeparator(.hidden)
            }
            .listStyle(.plain)
            .listSectionSpacing(0)
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(PulseTheme.background)
        .navigationTitle(session.title)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: query) { _, _ in
            loadFlows()
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let harExportURL {
                    ShareLink(item: harExportURL) {
                        PulseToolbarLineIcon(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("导出 HAR")
                }

                Button {
                    showFilterSheet = true
                } label: {
                    PulseToolbarLineIcon(
                        systemName: "line.3.horizontal.decrease",
                        active: query.hasActiveFilters
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $showFilterSheet) {
            FilterSheetView(query: $query)
        }
        .onAppear {
            loadFlows()
            prepareHARExport()
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(PulseTheme.inkSecondary)

            TextField("在本会话中搜索", text: $query.text)
                .font(.subheadline)
                .foregroundStyle(PulseTheme.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)

            if !query.text.isEmpty {
                Button {
                    query.text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(PulseTheme.inkTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .pulseInput()
    }

    private func summaryItem(_ value: String, _ label: String) -> some View {
        VStack(alignment: .center, spacing: 2) {
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(PulseTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption)
                .foregroundStyle(PulseTheme.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func loadFlows() {
        let q = query
        Task.detached(priority: .userInitiated) {
            let fetched = CaptureDatabase.shared.searchFlows(q, includePayloads: false)
            await MainActor.run {
                self.flows = fetched
            }
        }
    }

    private func prepareHARExport() {
        let sessionId = session.id
        Task.detached(priority: .utility) {
            let allFlows = CaptureDatabase.shared.searchFlows(FlowSearchQuery(sessionId: sessionId, limit: 1000))
            guard let harData = CurlExporter.toHARData(flows: allFlows) else { return }
            let fileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("hound_\(sessionId.prefix(8)).har")
            try? harData.write(to: fileURL, options: .atomic)
            await MainActor.run {
                self.harExportURL = fileURL
            }
        }
    }
}

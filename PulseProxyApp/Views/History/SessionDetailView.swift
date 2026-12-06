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
        List {
            Section {
                PulseGroup(cornerRadius: 14) {
                    HStack(spacing: 0) {
                        summaryItem("\(session.requestCount)", "请求")
                        summaryItem(ByteCountFormatter.string(fromByteCount: session.totalBytes, countStyle: .file), "流量")
                        summaryItem(session.startedAt.formatted(date: .omitted, time: .shortened), "开始")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
                .listRowInsets(EdgeInsets(top: 6, leading: PulseTheme.inset, bottom: 14, trailing: PulseTheme.inset))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }

            if flows.isEmpty {
                VStack(spacing: 8) {
                    Text("没有匹配的请求")
                        .font(.headline)
                        .foregroundStyle(PulseTheme.ink)
                    Text("修改关键词或清除筛选条件")
                        .font(.subheadline)
                        .foregroundStyle(PulseTheme.inkSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 56)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(Array(flows.enumerated()), id: \.element.id) { idx, flow in
                        NavigationLink(value: flow.id) {
                            FlowRowView(flow: flow)
                        }
                        .pulseGroupedRow(
                            isFirst: idx == 0,
                            isLast: idx == flows.count - 1
                        )
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                CaptureDatabase.shared.deleteFlow(id: flow.id)
                                loadFlows()
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    PulseSectionHeader(title: "请求列表", trailing: "\(flows.count)")
                        .padding(.horizontal, 4)
                }
                .listSectionSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(PulseTheme.background)
        .navigationTitle(session.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query.text, prompt: "在本会话中搜索")
        .onChange(of: query) { _, _ in
            loadFlows()
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let harExportURL {
                    ShareLink(item: harExportURL) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("导出 HAR")
                }

                Button {
                    showFilterSheet = true
                } label: {
                    Image(systemName: query.hasActiveFilters
                          ? "line.3.horizontal.decrease.circle.fill"
                          : "line.3.horizontal.decrease.circle")
                }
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

    private func summaryItem(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func loadFlows() {
        let q = query
        Task.detached(priority: .userInitiated) {
            let fetched = CaptureDatabase.shared.searchFlows(q)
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
                .appendingPathComponent("pulse_\(sessionId.prefix(8)).har")
            try? harData.write(to: fileURL, options: .atomic)
            await MainActor.run {
                self.harExportURL = fileURL
            }
        }
    }
}

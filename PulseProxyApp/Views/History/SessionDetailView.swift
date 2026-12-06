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
                HStack(spacing: 16) {
                    summaryItem("\(session.requestCount)", "请求")
                    summaryItem(ByteCountFormatter.string(fromByteCount: session.totalBytes, countStyle: .file), "流量")
                    summaryItem(session.startedAt.formatted(date: .omitted, time: .shortened), "开始")
                    Spacer(minLength: 0)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 12, trailing: 20))
                .listRowSeparator(.hidden)
            }

            if flows.isEmpty {
                VStack(spacing: 8) {
                    Text("没有匹配的请求")
                        .font(.headline)
                    Text("修改关键词或清除筛选条件")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 56)
                .listRowSeparator(.hidden)
            } else {
                ForEach(flows) { flow in
                    NavigationLink(value: flow.id) {
                        FlowRowView(flow: flow)
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20))
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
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
                .lineLimit(1)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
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

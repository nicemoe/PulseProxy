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
            if flows.isEmpty {
                ContentUnavailableView(
                    "无匹配请求",
                    systemImage: "magnifyingglass",
                    description: Text("该会话中没有符合当前搜索或筛选条件的请求。")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(flows) { flow in
                    NavigationLink(value: flow.id) {
                        FlowRowView(flow: flow)
                    }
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
        .listStyle(.insetGrouped)
        .navigationTitle(session.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query.text, prompt: "在当前会话中搜索域名、路径或内容…")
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

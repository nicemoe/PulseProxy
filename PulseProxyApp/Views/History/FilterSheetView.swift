import SwiftUI

struct FilterSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var query: FlowSearchQuery

    private let methods = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS", "CONNECT"]
    private let chipColumns = [GridItem(.adaptive(minimum: 92), spacing: 6, alignment: .leading)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    PulseSection(title: "搜索范围") {
                        chipGrid {
                            ForEach(SearchScope.allCases) { scope in
                                PulseChip(title: scope.rawValue, active: query.scope == scope) {
                                    query.scope = scope
                                }
                            }
                        }
                    }

                    PulseSection(title: "方法") {
                        chipGrid {
                            PulseChip(title: "全部", active: query.method == nil) { query.method = nil }
                            ForEach(methods, id: \.self) { m in
                                PulseChip(title: m, active: query.method == m) { query.method = m }
                            }
                        }
                    }

                    PulseSection(title: "状态码") {
                        chipGrid {
                            ForEach(StatusFilter.allCases) { s in
                                PulseChip(title: s.rawValue, active: query.status == s) { query.status = s }
                            }
                        }
                    }

                    PulseSection(title: "内容类型") {
                        chipGrid {
                            ForEach(ContentTypeFilter.allCases) { ct in
                                PulseChip(title: ct.rawValue, active: query.contentType == ct) { query.contentType = ct }
                            }
                        }
                    }

                    PulseSection(title: "其他") {
                        PulseGroup {
                            Toggle("仅 HTTPS", isOn: $query.httpsOnly)
                                .foregroundStyle(PulseTheme.ink)
                                .tint(PulseTheme.live)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                            PulseDivider(leadingInset: 14)
                            Toggle("仅重放请求", isOn: $query.replayedOnly)
                                .foregroundStyle(PulseTheme.ink)
                                .tint(PulseTheme.live)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                        }
                    }

                    PulseLinkButton(title: "重置全部条件", color: .red) {
                        let keepSession = query.sessionId
                        query = FlowSearchQuery(sessionId: keepSession, limit: query.limit)
                    }
                }
                .padding(.horizontal, PulseTheme.inset)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .background(PulseTheme.background)
            .navigationTitle("筛选")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(PulseTheme.accent)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func chipGrid<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        LazyVGrid(columns: chipColumns, alignment: .leading, spacing: 8) {
            content()
        }
        .padding(.vertical, 4)
    }
}

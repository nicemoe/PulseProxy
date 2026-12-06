import SwiftUI

struct FilterSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var query: FlowSearchQuery

    private let methods = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS", "CONNECT"]

    var body: some View {
        NavigationStack {
            Form {
                Section("搜索范围") {
                    Picker("搜索字段", selection: $query.scope) {
                        ForEach(SearchScope.allCases) { scope in
                            Text(scope.rawValue).tag(scope)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("HTTP 方法") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76))], spacing: 8) {
                        methodButton(title: "全部", value: nil)
                        ForEach(methods, id: \.self) { m in
                            methodButton(title: m, value: m)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("状态码") {
                    Picker("响应状态", selection: $query.status) {
                        ForEach(StatusFilter.allCases) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                }

                Section("内容类型") {
                    Picker("Content-Type", selection: $query.contentType) {
                        ForEach(ContentTypeFilter.allCases) { ct in
                            Text(ct.rawValue).tag(ct)
                        }
                    }
                }

                Section("属性") {
                    Toggle("仅显示 HTTPS", isOn: $query.httpsOnly)
                    Toggle("仅显示重放请求", isOn: $query.replayedOnly)
                }

                Section {
                    Button("重置全部筛选条件", role: .destructive) {
                        let keepSession = query.sessionId
                        query = FlowSearchQuery(sessionId: keepSession, limit: query.limit)
                    }
                }
            }
            .navigationTitle("高级筛选")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func methodButton(title: String, value: String?) -> some View {
        let selected = query.method == value
        return Button {
            query.method = value
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .foregroundStyle(selected ? .white : .primary)
                .background(
                    selected ? PulseTheme.accent : Color(.tertiarySystemFill),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
        }
        .buttonStyle(.plain)
    }
}

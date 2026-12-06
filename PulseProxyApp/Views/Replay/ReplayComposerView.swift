import SwiftUI

struct ReplayComposerView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var draft: ReplayRequestDraft
    @State private var saveToHistory = true
    @State private var isSending = false
    @State private var resultFlow: CapturedFlow?
    @State private var errorBanner: String?
    @State private var activeTab: EditorTab = .headers

    let onCompleted: ((CapturedFlow) -> Void)?

    private let methods = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"]

    enum EditorTab: String, CaseIterable, Identifiable {
        case headers = "Headers"
        case body = "Body"
        case response = "响应"

        var id: String { rawValue }
    }

    init(initialDraft: ReplayRequestDraft, onCompleted: ((CapturedFlow) -> Void)? = nil) {
        self._draft = State(initialValue: initialDraft)
        self.onCompleted = onCompleted
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                requestBar
                    .padding(.horizontal, PulseTheme.inset)
                    .padding(.top, 8)
                    .padding(.bottom, 14)

                switch activeTab {
                case .headers:
                    headersEditor
                case .body:
                    bodyEditor
                case .response:
                    responsePreview
                }
            }
            .background(PulseTheme.background)
            .navigationTitle("重放")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                if let resultFlow {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("查看详情") {
                            onCompleted?(resultFlow)
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
            .tint(.primary)
        }
    }

    // MARK: - Request bar

    private var requestBar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Menu {
                    ForEach(methods, id: \.self) { m in
                        Button(m) { draft.method = m }
                    }
                } label: {
                    HStack(spacing: 4) {
                        MethodBadge(method: draft.method)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                TextField("https://api.example.com/v1", text: $draft.url)
                    .font(.system(size: 14, design: .monospaced))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .pulseInput()
            }

            HStack(spacing: 12) {
                Toggle(isOn: $saveToHistory) {
                    Text("保存到历史")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .tint(Color.green)
                .fixedSize()

                Spacer(minLength: 0)

                PulsePrimaryButton(title: isSending ? "发送中" : "发送", isLoading: isSending) {
                    sendRequest()
                }
                .disabled(isSending || draft.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let errorBanner {
                Text(errorBanner)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            HStack(spacing: 6) {
                ForEach(EditorTab.allCases) { tab in
                    PulseChip(title: tabLabel(tab), active: activeTab == tab) {
                        activeTab = tab
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func tabLabel(_ tab: EditorTab) -> String {
        switch tab {
        case .headers: return "Headers \(draft.headers.filter(\.isEnabled).count)"
        case .body: return "Body"
        case .response:
            if let code = resultFlow?.statusCode { return "响应 \(code)" }
            return "响应"
        }
    }

    // MARK: - Headers

    private var headersEditor: some View {
        List {
            ForEach($draft.headers) { $header in
                HStack(spacing: 12) {
                    Button {
                        header.isEnabled.toggle()
                    } label: {
                        Image(systemName: header.isEnabled ? "checkmark.circle.fill" : "circle")
                            .font(.body)
                            .foregroundStyle(header.isEnabled ? Color.primary : Color.secondary)
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 3) {
                        TextField("Name", text: $header.name)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Value", text: $header.value)
                            .font(.system(size: 14, design: .monospaced))
                            .foregroundStyle(header.isEnabled ? Color.primary : Color.secondary)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }
                .pulseListRow()
            }
            .onDelete { offsets in
                draft.headers.remove(atOffsets: offsets)
            }

            PulseLinkButton(title: "添加 Header", systemImage: "plus") {
                draft.headers.append(HTTPHeaderField(name: "", value: ""))
            }
            .pulseListRow(vertical: 14)
            .listRowSeparator(.hidden)
        }
        .pulseListStyle()
    }

    // MARK: - Body

    private var bodyEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 20) {
                PulseSectionHeader(title: "请求体")
                PulseLinkButton(title: "格式化") {
                    if let formatted = JSONFormatter.prettyPrint(draft.bodyText) {
                        draft.bodyText = formatted
                        errorBanner = nil
                    } else {
                        errorBanner = "不是合法的 JSON"
                    }
                }
                .disabled(draft.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                PulseLinkButton(title: "清空", color: .secondary) {
                    draft.bodyText = ""
                }
            }

            TextEditor(text: $draft.bodyText)
                .font(.system(size: 13, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .scrollContentBackground(.hidden)
                .pulseBlock(padding: 10)
        }
        .padding(.horizontal, PulseTheme.inset)
        .padding(.bottom, 16)
    }

    // MARK: - Response

    private var responsePreview: some View {
        Group {
            if let flow = resultFlow {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        HStack(alignment: .firstTextBaseline, spacing: 28) {
                            PulseMetric(
                                value: flow.statusCode.map(String.init) ?? "ERR",
                                label: flow.statusText ?? "状态",
                                color: PulseTheme.statusColor(flow.statusCode, hasError: flow.errorMessage != nil && flow.statusCode == nil)
                            )
                            PulseMetric(value: flow.formattedDuration, label: "耗时")
                            PulseMetric(value: flow.formattedResponseSize, label: "大小")
                            Spacer(minLength: 0)
                        }

                        if let err = flow.errorMessage {
                            PulseNotice(systemImage: "exclamationmark.triangle", text: err)
                        }

                        BodyViewerView(title: "响应体", data: flow.responseBody, contentType: flow.responseContentType)
                        HeadersTableView(title: "响应头", headers: flow.responseHeaders)
                    }
                    .padding(.horizontal, PulseTheme.inset)
                    .padding(.top, 4)
                    .padding(.bottom, 40)
                }
            } else {
                VStack(spacing: 8) {
                    Text("尚未发送")
                        .font(.headline)
                    Text("修改参数后点「发送」，结果显示在这里")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Execution

    private func sendRequest() {
        isSending = true
        errorBanner = nil
        Task {
            do {
                let flow = try await ReplayService.shared.execute(
                    draft: draft,
                    saveToHistory: saveToHistory
                )
                isSending = false
                resultFlow = flow
                activeTab = .response
                onCompleted?(flow)
            } catch {
                isSending = false
                errorBanner = error.localizedDescription
            }
        }
    }
}

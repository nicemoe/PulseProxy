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
        case response = "响应结果"

        var id: String { rawValue }
    }

    init(initialDraft: ReplayRequestDraft, onCompleted: ((CapturedFlow) -> Void)? = nil) {
        self._draft = State(initialValue: initialDraft)
        self.onCompleted = onCompleted
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Top Endpoint Bar
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Menu {
                            ForEach(methods, id: \.self) { m in
                                Button(m) { draft.method = m }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                MethodBadge(method: draft.method)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 6)
                            .padding(.horizontal, 6)
                            .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }

                        TextField("https://api.example.com/v1/resource", text: $draft.url)
                            .font(.system(size: 13, design: .monospaced))
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    HStack {
                        Toggle("保存到历史记录", isOn: $saveToHistory)
                            .font(.caption)
                            .tint(PulseTheme.accent)
                            .fixedSize()
                        Spacer()
                        Button {
                            sendRequest()
                        } label: {
                            HStack(spacing: 6) {
                                if isSending {
                                    ProgressView()
                                        .tint(.white)
                                        .controlSize(.mini)
                                } else {
                                    Image(systemName: "paperplane.fill")
                                        .font(.caption)
                                }
                                Text(isSending ? "发送中…" : "发送请求")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(PulseTheme.accent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isSending || draft.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if let errorBanner {
                        Text(errorBanner)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Picker("编辑区", selection: $activeTab) {
                        ForEach(EditorTab.allCases) { tab in
                            Text(tabLabel(tab)).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(14)
                .background(PulseTheme.background)

                Divider()

                // Tab Body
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
            .navigationTitle("重放与编辑")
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
        }
    }

    private func tabLabel(_ tab: EditorTab) -> String {
        switch tab {
        case .headers: return "Headers (\(draft.headers.filter(\.isEnabled).count))"
        case .body: return "Body"
        case .response:
            if let code = resultFlow?.statusCode {
                return "响应 (\(code))"
            }
            return "响应结果"
        }
    }

    // MARK: - Headers Editor

    private var headersEditor: some View {
        List {
            ForEach($draft.headers) { $header in
                HStack(spacing: 8) {
                    Button {
                        header.isEnabled.toggle()
                    } label: {
                        Image(systemName: header.isEnabled ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(header.isEnabled ? PulseTheme.accent : .secondary)
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 4) {
                        TextField("Header Name", text: $header.name)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .foregroundStyle(header.isEnabled ? PulseTheme.accent : .secondary)

                        TextField("Value", text: $header.value)
                            .font(.system(size: 12, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .foregroundStyle(header.isEnabled ? .primary : .secondary)
                    }
                }
                .padding(.vertical, 2)
            }
            .onDelete { offsets in
                draft.headers.remove(atOffsets: offsets)
            }

            Button {
                draft.headers.append(HTTPHeaderField(name: "", value: ""))
            } label: {
                Label("添加 Header", systemImage: "plus.circle")
                    .font(.subheadline.weight(.medium))
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: - Body Editor

    private var bodyEditor: some View {
        VStack(spacing: 10) {
            HStack {
                Text("请求体内容")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("格式化 JSON") {
                    if let formatted = JSONFormatter.prettyPrint(draft.bodyText) {
                        draft.bodyText = formatted
                        errorBanner = nil
                    } else {
                        errorBanner = "当前 Body 不是合法的 JSON 格式"
                    }
                }
                .font(.caption.weight(.medium))
                .disabled(draft.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button("清空") {
                    draft.bodyText = ""
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.leading, 8)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            TextEditor(text: $draft.bodyText)
                .font(.system(size: 12.5, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
        }
    }

    // MARK: - Live Response Preview

    private var responsePreview: some View {
        Group {
            if let flow = resultFlow {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        MinimalistCard {
                            HStack(spacing: 8) {
                                StatusBadge(code: flow.statusCode, errorMessage: flow.errorMessage)
                                if let text = flow.statusText {
                                    Text(text)
                                        .font(.subheadline.weight(.medium))
                                }
                                Spacer()
                                Text(flow.formattedDuration)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(flow.formattedResponseSize)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                        }

                        if let err = flow.errorMessage {
                            Text(err)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        }

                        BodyViewerView(
                            title: "响应体",
                            data: flow.responseBody,
                            contentType: flow.responseContentType
                        )

                        HeadersTableView(title: "响应头", headers: flow.responseHeaders)
                    }
                    .padding(16)
                }
            } else {
                ContentUnavailableView(
                    "尚未发送请求",
                    systemImage: "paperplane",
                    description: Text("修改参数后点击上方「发送请求」，响应结果会实时显示在这里。")
                )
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

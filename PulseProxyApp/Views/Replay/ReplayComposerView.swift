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
        case headers = "请求头"
        case body = "请求体"
        case response = "响应"

        var id: String { rawValue }
    }

    init(initialDraft: ReplayRequestDraft, onCompleted: ((CapturedFlow) -> Void)? = nil) {
        self._draft = State(initialValue: initialDraft)
        self.onCompleted = onCompleted
    }

    private var canSend: Bool {
        !isSending && !draft.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                urlComposerCard
                    .padding(.horizontal, PulseTheme.inset)
                    .padding(.top, 10)
                    .padding(.bottom, 14)

                if let errorBanner {
                    PulseNotice(systemImage: "exclamationmark.triangle", text: errorBanner, tint: .red)
                        .padding(.horizontal, PulseTheme.inset)
                        .padding(.bottom, 12)
                }

                tabBar

                Group {
                    switch activeTab {
                    case .headers:
                        headersEditor
                    case .body:
                        bodyEditor
                    case .response:
                        responsePreview
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .background(PulseTheme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomActionBar
            }
            .navigationTitle("重放请求")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(.secondary)
                }
                if let resultFlow {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("查看详情") {
                            onCompleted?(resultFlow)
                            dismiss()
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(PulseTheme.accent)
                    }
                }
            }
            .tint(PulseTheme.accent)
        }
    }

    // MARK: - Unified Method + URL Composer

    private var urlComposerCard: some View {
        PulseGroup(cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Menu {
                        ForEach(methods, id: \.self) { m in
                            Button {
                                draft.method = m
                            } label: {
                                HStack {
                                    Text(m)
                                    if draft.method == m {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(draft.method.uppercased())
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .foregroundStyle(PulseTheme.methodColor(draft.method))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            PulseTheme.methodColor(draft.method).opacity(0.12),
                            in: Capsule()
                        )
                    }

                    Spacer(minLength: 0)

                    if !draft.url.isEmpty {
                        Button {
                            draft.url = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清空地址")
                    }
                }

                TextField("https://api.example.com/v1", text: $draft.url, axis: .vertical)
                    .font(.system(size: 14, design: .monospaced))
                    .lineLimit(1...4)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .padding(14)
        }
    }

    // MARK: - Underline Tab Bar

    private var tabBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(EditorTab.allCases) { tab in
                    let active = activeTab == tab
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            activeTab = tab
                        }
                    } label: {
                        VStack(spacing: 9) {
                            HStack(spacing: 5) {
                                Text(tab.rawValue)
                                    .font(.subheadline.weight(active ? .semibold : .regular))
                                    .foregroundStyle(active ? PulseTheme.accent : PulseTheme.inkSecondary)

                                if let badge = tabBadge(tab) {
                                    Text(badge)
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                        .foregroundStyle(tabBadgeColor(tab, active: active))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(
                                            tabBadgeColor(tab, active: active).opacity(0.12),
                                            in: Capsule()
                                        )
                                }
                            }
                            Rectangle()
                                .fill(active ? PulseTheme.accent : Color.clear)
                                .frame(height: 1.5)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, PulseTheme.inset)

            PulseDivider()
        }
    }

    private func tabBadge(_ tab: EditorTab) -> String? {
        switch tab {
        case .headers:
            let count = draft.headers.filter(\.isEnabled).count
            return count > 0 ? "\(count)" : nil
        case .body:
            return draft.bodyText.isEmpty ? nil : "•"
        case .response:
            if let code = resultFlow?.statusCode { return "\(code)" }
            if resultFlow?.errorMessage != nil { return "ERR" }
            return nil
        }
    }

    private func tabBadgeColor(_ tab: EditorTab, active: Bool) -> Color {
        if tab == .response, let flow = resultFlow {
            return PulseTheme.statusColor(flow.statusCode, hasError: flow.errorMessage != nil && flow.statusCode == nil)
        }
        return active ? PulseTheme.accent : PulseTheme.inkSecondary
    }

    // MARK: - Headers Tab

    private var headersEditor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if draft.headers.isEmpty {
                    VStack(spacing: 6) {
                        Text("暂无请求头")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text("点击下方按钮添加自定义 Header")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                } else {
                    PulseGroup(cornerRadius: 14) {
                        ForEach($draft.headers) { $header in
                            let isLast = header.id == draft.headers.last?.id
                            headerRow($header)
                            if !isLast {
                                PulseDivider(leadingInset: 44)
                            }
                        }
                    }
                }

                Button {
                    draft.headers.append(HTTPHeaderField(name: "", value: ""))
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .semibold))
                        Text("添加请求头")
                            .font(.subheadline.weight(.medium))
                    }
                    .foregroundStyle(PulseTheme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, PulseTheme.inset)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func headerRow(_ header: Binding<HTTPHeaderField>) -> some View {
        let enabled = header.wrappedValue.isEnabled
        let id = header.wrappedValue.id

        return HStack(alignment: .center, spacing: 12) {
            Button {
                header.wrappedValue.isEnabled.toggle()
            } label: {
                Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(enabled ? PulseTheme.live : Color(.tertiaryLabel))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 4) {
                TextField("Header 名称", text: header.name)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(enabled ? PulseTheme.inkSecondary : PulseTheme.inkTertiary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                TextField("值", text: header.value)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(enabled ? PulseTheme.ink : PulseTheme.inkTertiary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Button {
                draft.headers.removeAll { $0.id == id }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("删除请求头")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - Body Tab

    private var bodyEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                let bytes = draft.bodyText.utf8.count
                Text(bytes > 0 ? "正文 · \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))" : "正文")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                Spacer(minLength: 0)

                PulseLinkButton(title: "格式化 JSON") {
                    if let formatted = JSONFormatter.prettyPrint(draft.bodyText) {
                        draft.bodyText = formatted
                        errorBanner = nil
                    } else {
                        errorBanner = "当前请求体不是合法的 JSON"
                    }
                }
                .disabled(draft.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if !draft.bodyText.isEmpty {
                    PulseLinkButton(title: "清空", color: .secondary) {
                        draft.bodyText = ""
                    }
                }
            }

            if ["GET", "HEAD"].contains(draft.method.uppercased()) {
                Text("\(draft.method.uppercased()) 请求发送时会忽略请求体，可切换为 POST / PUT")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $draft.bodyText)
                    .font(.system(size: 13, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .scrollContentBackground(.hidden)
                    .padding(10)

                if draft.bodyText.isEmpty {
                    Text("输入 JSON、表单或纯文本请求体…")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 18)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(.horizontal, PulseTheme.inset)
        .padding(.top, 14)
        .padding(.bottom, 16)
    }

    // MARK: - Response Tab

    private var responsePreview: some View {
        Group {
            if let flow = resultFlow {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        PulseGroup(cornerRadius: 14) {
                            HStack(spacing: 0) {
                                responseMetric(
                                    value: flow.statusCode.map(String.init) ?? "ERR",
                                    label: flow.statusText ?? "状态",
                                    color: PulseTheme.statusColor(
                                        flow.statusCode,
                                        hasError: flow.errorMessage != nil && flow.statusCode == nil
                                    )
                                )
                                responseMetric(value: flow.formattedDuration, label: "耗时", color: PulseTheme.ink)
                                responseMetric(value: flow.formattedResponseSize, label: "大小", color: PulseTheme.ink)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                        }

                        if let err = flow.errorMessage {
                            PulseNotice(systemImage: "exclamationmark.triangle", text: err)
                        }

                        BodyViewerView(title: "响应体", data: flow.responseBody, contentType: flow.responseContentType)
                        HeadersTableView(title: "响应头", headers: flow.responseHeaders)
                    }
                    .padding(.horizontal, PulseTheme.inset)
                    .padding(.top, 16)
                    .padding(.bottom, 28)
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "paperplane")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(.secondary)
                        .frame(width: 52, height: 52)
                        .background(PulseTheme.surface, in: Circle())

                    Text("尚未发送请求")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(PulseTheme.ink)

                    Text("调整方法、地址或参数后，点击下方「发送请求」")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func responseMetric(value: String, label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Sticky Bottom Action Bar

    private var bottomActionBar: some View {
        VStack(spacing: 0) {
            PulseDivider()
            HStack(spacing: 12) {
                Button {
                    saveToHistory.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: saveToHistory ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 16))
                            .foregroundStyle(saveToHistory ? PulseTheme.live : PulseTheme.inkSecondary)
                        Text("存入历史")
                            .font(.subheadline)
                            .foregroundStyle(saveToHistory ? PulseTheme.ink : PulseTheme.inkSecondary)
                    }
                }
                .buttonStyle(.plain)

                Spacer(minLength: 8)

                PulsePrimaryButton(
                    title: isSending ? "发送中" : "发送请求",
                    systemImage: "paperplane.fill",
                    isLoading: isSending
                ) {
                    sendRequest()
                }
                .disabled(!canSend)
                .opacity(canSend ? 1 : 0.45)
            }
            .padding(.horizontal, PulseTheme.inset)
            .padding(.vertical, 12)
        }
        .background(PulseTheme.background)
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

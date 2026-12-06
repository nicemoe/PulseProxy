import SwiftUI
import UIKit

struct FlowDetailView: View {
    let flowId: String

    @State private var flow: CapturedFlow?
    @State private var selectedSection: DetailSection = .response
    @State private var selectedRawPart: RawPart = .request
    @State private var showReplayComposer = false
    @State private var isQuickReplaying = false
    @State private var toastMessage: String?
    @State private var pushedReplayFlowId: String?

    enum DetailSection: String, CaseIterable, Identifiable {
        case overview = "概览"
        case request = "请求"
        case response = "响应"
        case raw = "原始"

        var id: String { rawValue }
    }

    enum RawPart: String, CaseIterable, Identifiable {
        case request = "请求"
        case response = "响应"

        var id: String { rawValue }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let flow {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        header(flow)

                        HStack(spacing: 6) {
                            ForEach(DetailSection.allCases) { sec in
                                PulseChip(title: sec.rawValue, active: selectedSection == sec) {
                                    selectedSection = sec
                                }
                            }
                            Spacer(minLength: 0)
                        }

                        switch selectedSection {
                        case .overview:
                            overviewSection(flow)
                        case .request:
                            requestSection(flow)
                        case .response:
                            responseSection(flow)
                        case .raw:
                            rawSection(flow)
                        }
                    }
                    .padding(.horizontal, PulseTheme.inset)
                    .padding(.top, 8)
                    .padding(.bottom, 40)
                }
                .background(PulseTheme.background)
            } else {
                Text("未找到该请求")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if let toastMessage {
                ToastBanner(message: toastMessage)
                    .padding(.bottom, 16)
            }
        }
        .navigationTitle(flow?.host ?? "请求详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let flow {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            UIPasteboard.general.string = flow.url
                            showToast("已复制 URL")
                        } label: {
                            Label("复制 URL", systemImage: "link")
                        }

                        if flow.isHTTPS {
                            Button {
                                addToBypass(flow.host)
                            } label: {
                                Label("跳过该域名的 HTTPS 解密", systemImage: "shield.slash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .sheet(isPresented: $showReplayComposer) {
            if let flow {
                ReplayComposerView(initialDraft: ReplayRequestDraft(from: flow)) { replayed in
                    pushedReplayFlowId = replayed.id
                }
            }
        }
        .navigationDestination(item: $pushedReplayFlowId) { id in
            FlowDetailView(flowId: id)
        }
        .onAppear {
            let loaded = CaptureDatabase.shared.fetchFlow(id: flowId)
            flow = loaded
            if let loaded, loaded.statusCode == nil && loaded.errorMessage != nil {
                selectedSection = .overview
            }
        }
    }

    // MARK: - Header

    private func header(_ flow: CapturedFlow) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                MethodBadge(method: flow.method)
                if let code = flow.statusCode {
                    StatusBadge(code: code, errorMessage: nil)
                }
                if flow.isHTTPS {
                    TagPill(text: flow.isDecrypted ? "已解密" : "直通")
                }
                if flow.isReplayed {
                    TagPill(text: "重放", color: PulseTheme.accent)
                }
                if flow.isPinningFailure {
                    TagPill(text: "证书锁定", color: .orange)
                }
                Spacer(minLength: 0)
                Text(flow.formattedDuration)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Text(flow.url)
                .font(.system(size: 15, design: .monospaced))
                .foregroundStyle(PulseTheme.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 20) {
                if isQuickReplaying {
                    ProgressView().controlSize(.small)
                } else {
                    PulseLinkButton(title: "重放", systemImage: "arrow.clockwise") {
                        quickReplay(flow)
                    }
                }
                PulseLinkButton(title: "编辑重放", systemImage: "square.and.pencil") {
                    showReplayComposer = true
                }
                PulseLinkButton(title: "复制 cURL", systemImage: "terminal") {
                    UIPasteboard.general.string = CurlExporter.toCurl(flow)
                    showToast("已复制 cURL")
                }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: - Sections

    private func overviewSection(_ flow: CapturedFlow) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            if let error = flow.errorMessage {
                errorNotice(flow, error: error)
            }

            PulseSection(title: "信息") {
                PulseKeyValueList(pairs: [
                    ("主机", "\(flow.host):\(flow.port)"),
                    ("协议", "\(flow.scheme.uppercased()) · \(flow.protocolVersion)"),
                    ("状态", statusText(flow)),
                    ("耗时", flow.formattedDuration),
                    ("请求体", ByteCountFormatter.string(fromByteCount: Int64(flow.requestBodySize), countStyle: .file)),
                    ("响应体", flow.formattedResponseSize),
                    ("时间", flow.createdAt.formatted(date: .abbreviated, time: .standard))
                ])
            }
        }
    }

    private func errorNotice(_ flow: CapturedFlow, error: String) -> some View {
        let parts = error.split(separator: "\n", maxSplits: 1).map(String.init)
        let summary = parts.first ?? error
        let detail = parts.count > 1 ? parts[1] : nil
        let pinning = flow.isPinningFailure

        return PulseNotice(
            systemImage: pinning ? "lock.shield" : "exclamationmark.triangle",
            text: summary,
            tint: pinning ? .orange : .red
        ) {
            if pinning {
                Text("这类 App 内置了自己的证书校验，任何抓包工具都无法解密它的 HTTPS。加入直通后 App 可正常联网（只记录连接，不解密内容）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                PulseLinkButton(title: "将该域名加入直通", systemImage: "shield.slash", color: .orange) {
                    addToBypass(flow.host)
                }
            }
            if let detail {
                Text(detail)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func statusText(_ flow: CapturedFlow) -> String {
        if let code = flow.statusCode {
            return "\(code) \(flow.statusText ?? "")"
        }
        if flow.isPinningFailure { return "证书锁定" }
        if flow.method == "CONNECT" && flow.errorMessage != nil { return "握手失败" }
        return "无响应"
    }

    private func requestSection(_ flow: CapturedFlow) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            QueryParamsTableView(items: flow.queryItems)
            HeadersTableView(title: "请求头", headers: flow.requestHeaders) { msg in
                showToast(msg)
            }
            BodyViewerView(title: "请求体", data: flow.requestBody, contentType: flow.requestContentType) { msg in
                showToast(msg)
            }
        }
    }

    private func responseSection(_ flow: CapturedFlow) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            HeadersTableView(title: "响应头", headers: flow.responseHeaders) { msg in
                showToast(msg)
            }
            BodyViewerView(title: "响应体", data: flow.responseBody, contentType: flow.responseContentType) { msg in
                showToast(msg)
            }
        }
    }

    private func rawSection(_ flow: CapturedFlow) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(spacing: 0) {
                HStack(alignment: .bottom, spacing: 20) {
                    ForEach(RawPart.allCases) { part in
                        let active = selectedRawPart == part
                        Button {
                            selectedRawPart = part
                        } label: {
                            VStack(spacing: 8) {
                                Text(part.rawValue)
                                    .font(.subheadline.weight(active ? .semibold : .regular))
                                    .foregroundStyle(active ? PulseTheme.accent : PulseTheme.inkSecondary)
                                Rectangle()
                                    .fill(active ? PulseTheme.accent : Color.clear)
                                    .frame(height: 1.5)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 8)

                    PulseLinkButton(title: "复制完整报文") {
                        let full = selectedRawPart == .request ? flow.rawRequestString : flow.rawResponseString
                        UIPasteboard.general.string = full
                        showToast("已复制完整\(selectedRawPart.rawValue)报文")
                    }
                    .padding(.bottom, 8)
                }
                PulseDivider()
            }

            switch selectedRawPart {
            case .request:
                rawBlock(title: "请求头", content: flow.rawRequestHeadString)
                rawOptionalBlock(
                    title: "请求体",
                    content: flow.rawRequestBodyString,
                    trailing: flow.requestBodySize > 0
                        ? ByteCountFormatter.string(fromByteCount: Int64(flow.requestBodySize), countStyle: .file)
                        : nil,
                    emptyText: "无请求体"
                )
            case .response:
                rawOptionalBlock(
                    title: "响应头",
                    content: (flow.statusCode != nil || !flow.responseHeaders.isEmpty)
                        ? flow.rawResponseHeadString
                        : nil,
                    emptyText: "无响应头"
                )
                rawOptionalBlock(
                    title: "响应结果",
                    content: flow.rawResponseBodyString,
                    trailing: flow.responseBodySize > 0 ? flow.formattedResponseSize : nil,
                    emptyText: "无响应内容"
                )
            }
        }
    }

    private func rawBlock(title: String, content: String, trailing: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                PulseSectionHeader(title: title, trailing: trailing)
                PulseLinkButton(title: "复制") {
                    UIPasteboard.general.string = content
                    showToast("已复制\(title)")
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(content)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .pulseBlock()
        }
    }

    @ViewBuilder
    private func rawOptionalBlock(title: String, content: String?, trailing: String? = nil, emptyText: String) -> some View {
        if let content, !content.isEmpty {
            rawBlock(title: title, content: content, trailing: trailing)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                PulseSectionHeader(title: title)
                Text(emptyText)
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 11)
            }
        }
    }

    // MARK: - Actions

    private func addToBypass(_ host: String) {
        var settings = ProxySettings.load()
        let h = host.lowercased()
        if !settings.bypassHosts.contains(h) {
            settings.bypassHosts.append(h)
            settings.save()
            VPNManager.shared.pushSettingsToTunnel(settings)
        }
        showToast("已将 \(host) 加入直通")
    }

    private func quickReplay(_ flow: CapturedFlow) {
        isQuickReplaying = true
        Task {
            do {
                let replayed = try await ReplayService.shared.execute(
                    draft: ReplayRequestDraft(from: flow),
                    saveToHistory: true
                )
                isQuickReplaying = false
                pushedReplayFlowId = replayed.id
            } catch {
                isQuickReplaying = false
                showToast(error.localizedDescription)
            }
        }
    }

    private func showToast(_ msg: String) {
        toastMessage = msg
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if toastMessage == msg { toastMessage = nil }
        }
    }
}

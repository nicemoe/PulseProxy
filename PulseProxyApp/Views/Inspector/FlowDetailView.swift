import SwiftUI
import UIKit

struct FlowDetailView: View {
    let flowId: String

    @State private var flow: CapturedFlow?
    @State private var selectedSection: DetailSection = .response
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

    var body: some View {
        ZStack(alignment: .bottom) {
            if let flow {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        summaryHeader(flow)

                        Picker("详情标签", selection: $selectedSection) {
                            ForEach(DetailSection.allCases) { sec in
                                Text(sec.rawValue).tag(sec)
                            }
                        }
                        .pickerStyle(.segmented)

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
                    .padding(16)
                }
                .background(PulseTheme.background)
            } else {
                ContentUnavailableView("未找到抓包记录", systemImage: "doc.questionmark")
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
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        quickReplay(flow)
                    } label: {
                        if isQuickReplaying {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(isQuickReplaying)
                    .accessibilityLabel("快速重放")

                    Menu {
                        Button {
                            showReplayComposer = true
                        } label: {
                            Label("编辑并重放", systemImage: "slider.horizontal.below.rectangle")
                        }

                        Button {
                            UIPasteboard.general.string = CurlExporter.toCurl(flow)
                            showToast("已复制 cURL")
                        } label: {
                            Label("复制 cURL", systemImage: "terminal")
                        }

                        Button {
                            UIPasteboard.general.string = flow.url
                            showToast("已复制 URL")
                        } label: {
                            Label("复制 URL", systemImage: "link")
                        }

                        if flow.isHTTPS {
                            Divider()
                            Button {
                                var settings = ProxySettings.load()
                                if !settings.bypassHosts.contains(flow.host.lowercased()) {
                                    settings.bypassHosts.append(flow.host.lowercased())
                                    settings.save()
                                }
                                showToast("已将 \(flow.host) 加入 HTTPS 直通白名单")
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
            flow = CaptureDatabase.shared.fetchFlow(id: flowId)
        }
    }

    // MARK: - Header Summary

    private func summaryHeader(_ flow: CapturedFlow) -> some View {
        MinimalistCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    MethodBadge(method: flow.method)
                    StatusBadge(code: flow.statusCode, errorMessage: flow.errorMessage)
                    if flow.isHTTPS {
                        TagPill(
                            text: flow.isDecrypted ? "HTTPS 已解密" : "HTTPS 直通",
                            color: flow.isDecrypted ? .green : .secondary
                        )
                    }
                    if flow.isReplayed {
                        TagPill(text: "重放", color: PulseTheme.accent)
                    }
                    if flow.isPinningFailure {
                        TagPill(text: "证书锁定", color: .orange)
                    }
                    Spacer()
                    Text(flow.formattedDuration)
                        .font(.system(.caption, design: .monospaced).weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Text(flow.url)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .onTapGesture {
                        UIPasteboard.general.string = flow.url
                        showToast("已复制完整 URL")
                    }

                HStack(spacing: 10) {
                    Button {
                        quickReplay(flow)
                    } label: {
                        Label("一键重放", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(PulseTheme.accent, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(isQuickReplaying)

                    Button {
                        showReplayComposer = true
                    } label: {
                        Label("编辑重放", systemImage: "square.and.pencil")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(PulseTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .foregroundStyle(PulseTheme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Sections

    private func overviewSection(_ flow: CapturedFlow) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let error = flow.errorMessage {
                let parts = error.split(separator: "\n", maxSplits: 1).map(String.init)
                let summary = parts.first ?? error
                let detail = parts.count > 1 ? parts[1] : nil
                let tint: Color = flow.isPinningFailure ? .orange : .red

                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: flow.isPinningFailure ? "lock.shield.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(tint)
                        Text(summary)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(tint)
                    }
                    if flow.isPinningFailure {
                        Text("这类 App 内置了自己的证书校验，任何抓包工具都无法解密它的 HTTPS。可以将该域名加入直通，保证 App 正常联网（只记录连接，不解密内容）。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button {
                            var settings = ProxySettings.load()
                            let h = flow.host.lowercased()
                            if !settings.bypassHosts.contains(h) {
                                settings.bypassHosts.append(h)
                                settings.save()
                                VPNManager.shared.pushSettingsToTunnel(settings)
                            }
                            showToast("已将 \(flow.host) 加入直通白名单")
                        } label: {
                            Label("将该域名加入直通白名单", systemImage: "shield.slash")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.orange.opacity(0.15), in: Capsule())
                                .foregroundStyle(.orange)
                        }
                        .buttonStyle(.plain)
                    }
                    if let detail {
                        Text(detail)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            VStack(spacing: 0) {
                metaRow("主机", "\(flow.host):\(flow.port)")
                Divider().padding(.leading, 12)
                metaRow("协议", "\(flow.scheme.uppercased()) · \(flow.protocolVersion)")
                Divider().padding(.leading, 12)
                metaRow("状态", flow.statusCode.map { "\($0) \(flow.statusText ?? "")" }
                    ?? (flow.isPinningFailure ? "证书锁定，握手被 App 拒绝"
                        : (flow.method == "CONNECT" && flow.errorMessage != nil ? "握手失败" : "无响应")))
                Divider().padding(.leading, 12)
                metaRow("耗时", flow.formattedDuration)
                Divider().padding(.leading, 12)
                metaRow("请求体大小", ByteCountFormatter.string(fromByteCount: Int64(flow.requestBodySize), countStyle: .file))
                Divider().padding(.leading, 12)
                metaRow("响应体大小", flow.formattedResponseSize)
                Divider().padding(.leading, 12)
                metaRow("时间", flow.createdAt.formatted(date: .abbreviated, time: .standard))
            }
            .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func requestSection(_ flow: CapturedFlow) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            QueryParamsTableView(items: flow.queryItems)
            HeadersTableView(title: "请求头 (Request Headers)", headers: flow.requestHeaders) { msg in
                showToast(msg)
            }
            BodyViewerView(
                title: "请求体 (Request Body)",
                data: flow.requestBody,
                contentType: flow.requestContentType
            ) { msg in
                showToast(msg)
            }
        }
    }

    private func responseSection(_ flow: CapturedFlow) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HeadersTableView(title: "响应头 (Response Headers)", headers: flow.responseHeaders) { msg in
                showToast(msg)
            }
            BodyViewerView(
                title: "响应体 (Response Body)",
                data: flow.responseBody,
                contentType: flow.responseContentType
            ) { msg in
                showToast(msg)
            }
        }
    }

    private func rawSection(_ flow: CapturedFlow) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            rawBlock(title: "RAW REQUEST", content: flow.rawRequestString)
            rawBlock(title: "RAW RESPONSE", content: flow.rawResponseString)
        }
    }

    private func rawBlock(title: String, content: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("复制") {
                    UIPasteboard.general.string = content
                    showToast("已复制 \(title)")
                }
                .font(.caption)
            }
            ScrollView(.horizontal) {
                Text(content)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(12)
            }
            .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func metaRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: - Actions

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

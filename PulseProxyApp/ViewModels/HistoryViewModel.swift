import Combine
import Foundation

@MainActor
final class HistoryViewModel: ObservableObject {
    @Published var sessions: [CaptureSession] = []
    @Published var searchResults: [CapturedFlow] = []
    @Published var query = FlowSearchQuery(limit: 400)
    @Published var isSearching = false
    @Published var isShowingFilterSheet = false

    private var searchTask: Task<Void, Never>?

    var isSearchMode: Bool {
        query.hasActiveFilters
    }

    func reloadSessions() {
        Task.detached(priority: .userInitiated) {
            let fetched = CaptureDatabase.shared.fetchAllSessions()
            await MainActor.run { [weak self] in
                self?.sessions = fetched
            }
        }
    }

    func performSearch() {
        guard isSearchMode else {
            searchResults = []
            isSearching = false
            return
        }

        isSearching = true
        let currentQuery = query
        searchTask?.cancel()
        searchTask = Task.detached(priority: .userInitiated) {
            // Subtle debounce for smooth typing
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            let results = CaptureDatabase.shared.searchFlows(currentQuery)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                self?.searchResults = results
                self?.isSearching = false
            }
        }
    }

    func deleteSession(_ session: CaptureSession) {
        CaptureDatabase.shared.deleteSession(id: session.id)
        sessions.removeAll { $0.id == session.id }
        if isSearchMode {
            performSearch()
        }
    }

    func renameSession(_ session: CaptureSession, newTitle: String) {
        CaptureDatabase.shared.renameSession(id: session.id, title: newTitle)
        reloadSessions()
    }

    func deleteFlow(_ flow: CapturedFlow) {
        CaptureDatabase.shared.deleteFlow(id: flow.id)
        searchResults.removeAll { $0.id == flow.id }
        reloadSessions()
    }

    /// Computes a concise highlighted preview explaining where the search text matched in a flow.
    func matchContext(for flow: CapturedFlow) -> (label: String, snippet: String)? {
        let trimmed = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let firstKeyword = trimmed.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? trimmed

        switch query.scope {
        case .domain:
            return ("域名", flow.host)
        case .path:
            return ("路径", flow.displayPath)
        case .headers:
            let allHeaders = (flow.requestHeaders + flow.responseHeaders).map { "\($0.name): \($0.value)" }.joined(separator: " · ")
            if let snippet = JSONFormatter.matchSnippet(in: allHeaders, keyword: firstKeyword) {
                return ("请求头", snippet)
            }
            return nil
        case .content:
            if let res = flow.responseBodyText, let s = JSONFormatter.matchSnippet(in: res, keyword: firstKeyword) {
                return ("响应体", s)
            }
            if let req = flow.requestBodyText, let s = JSONFormatter.matchSnippet(in: req, keyword: firstKeyword) {
                return ("请求体", s)
            }
            return nil
        case .all:
            if flow.host.localizedCaseInsensitiveContains(firstKeyword) {
                return nil // already prominent in row header
            }
            if let res = flow.responseBodyText, let s = JSONFormatter.matchSnippet(in: res, keyword: firstKeyword) {
                return ("响应体命中", s)
            }
            if let req = flow.requestBodyText, let s = JSONFormatter.matchSnippet(in: req, keyword: firstKeyword) {
                return ("请求体命中", s)
            }
            let allHeaders = (flow.requestHeaders + flow.responseHeaders).map { "\($0.name): \($0.value)" }.joined(separator: " · ")
            if let s = JSONFormatter.matchSnippet(in: allHeaders, keyword: firstKeyword) {
                return ("Header 命中", s)
            }
            return nil
        }
    }
}

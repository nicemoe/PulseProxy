import Foundation
import SQLite3

/// Thread-safe SQLite3 storage engine shared between the Main App and PacketTunnelExtension.
/// Uses WAL mode + busy timeout for safe cross-process concurrent read/write access, and supports
/// rich multi-field searching across domain, path, headers, and request/response body content.
public final class CaptureDatabase: @unchecked Sendable {
    public static let shared = CaptureDatabase()

    private let queue = DispatchQueue(label: "cn.nicemoe.hound.database", qos: .userInitiated)
    private var db: OpaquePointer?
    private let dbURL: URL
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(url: URL = AppConfig.databaseURL) {
        self.dbURL = url
        queue.sync {
            openAndMigrate()
        }
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    // MARK: - Setup & Migration

    private func openAndMigrate() {
        let dir = dbURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(dbURL.path, &db, flags, nil) == SQLITE_OK else {
            return
        }

        execute("PRAGMA journal_mode = WAL;")
        execute("PRAGMA synchronous = NORMAL;")
        execute("PRAGMA busy_timeout = 5000;")
        execute("PRAGMA foreign_keys = ON;")

        execute("""
        CREATE TABLE IF NOT EXISTS capture_sessions (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            started_at REAL NOT NULL,
            ended_at REAL
        );
        """)

        execute("""
        CREATE TABLE IF NOT EXISTS captured_flows (
            id TEXT PRIMARY KEY,
            session_id TEXT NOT NULL,
            created_at REAL NOT NULL,
            completed_at REAL,
            duration_ms INTEGER,
            method TEXT NOT NULL,
            scheme TEXT NOT NULL,
            host TEXT NOT NULL,
            port INTEGER NOT NULL,
            path TEXT NOT NULL,
            query TEXT,
            url TEXT NOT NULL,
            status_code INTEGER,
            status_text TEXT,
            protocol_version TEXT NOT NULL,
            request_headers_json TEXT NOT NULL,
            request_headers_text TEXT NOT NULL,
            request_body BLOB,
            request_body_text TEXT,
            request_body_size INTEGER NOT NULL,
            request_content_type TEXT,
            response_headers_json TEXT NOT NULL,
            response_headers_text TEXT NOT NULL,
            response_body BLOB,
            response_body_text TEXT,
            response_body_size INTEGER NOT NULL,
            response_content_type TEXT,
            is_https INTEGER NOT NULL DEFAULT 0,
            is_decrypted INTEGER NOT NULL DEFAULT 0,
            is_replayed INTEGER NOT NULL DEFAULT 0,
            parent_flow_id TEXT,
            error_message TEXT,
            FOREIGN KEY(session_id) REFERENCES capture_sessions(id) ON DELETE CASCADE
        );
        """)

        execute("CREATE INDEX IF NOT EXISTS idx_flows_session_time ON captured_flows(session_id, created_at DESC);")
        execute("CREATE INDEX IF NOT EXISTS idx_flows_created ON captured_flows(created_at DESC);")
        execute("CREATE INDEX IF NOT EXISTS idx_flows_host ON captured_flows(host);")
        execute("CREATE INDEX IF NOT EXISTS idx_flows_status ON captured_flows(status_code);")
        execute("CREATE INDEX IF NOT EXISTS idx_flows_method ON captured_flows(method);")
    }

    @discardableResult
    private func execute(_ sql: String) -> Bool {
        guard let db else { return false }
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if let errMsg { sqlite3_free(errMsg) }
        return rc == SQLITE_OK
    }

    // MARK: - Sessions

    @discardableResult
    public func createSession(title: String? = nil, id: String = UUID().uuidString) -> CaptureSession {
        let now = Date()
        let resolvedTitle = title ?? Self.sessionTitle(for: now)
        let session = CaptureSession(id: id, title: resolvedTitle, startedAt: now)

        queue.sync {
            guard let db else { return }
            let sql = "INSERT OR REPLACE INTO capture_sessions (id, title, started_at, ended_at) VALUES (?, ?, ?, ?);"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }

            bindText(stmt, 1, session.id)
            bindText(stmt, 2, session.title)
            sqlite3_bind_double(stmt, 3, session.startedAt.timeIntervalSince1970)
            sqlite3_bind_null(stmt, 4)
            sqlite3_step(stmt)
        }
        return session
    }

    /// Session name is just the start date + time, e.g. "2026-12-06 19:13:05".
    static func sessionTitle(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: date)
    }

    public func ensureSessionExists(id: String, title: String? = nil) -> CaptureSession {
        if let existing = fetchSession(id: id) {
            return existing
        }
        return createSession(title: title, id: id)
    }

    public func endSession(id: String) {
        queue.sync {
            guard let db else { return }
            let sql = "UPDATE capture_sessions SET ended_at = ? WHERE id = ? AND ended_at IS NULL;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }

            sqlite3_bind_double(stmt, 1, Date().timeIntervalSince1970)
            bindText(stmt, 2, id)
            sqlite3_step(stmt)
        }
    }

    public func renameSession(id: String, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        queue.sync {
            guard let db else { return }
            let sql = "UPDATE capture_sessions SET title = ? WHERE id = ?;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, trimmed)
            bindText(stmt, 2, id)
            sqlite3_step(stmt)
        }
    }

    public func deleteSession(id: String) {
        queue.sync {
            guard let db else { return }
            let sql = "DELETE FROM capture_sessions WHERE id = ?;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, id)
            sqlite3_step(stmt)
        }
    }

    public func fetchSession(id: String) -> CaptureSession? {
        queue.sync {
            guard let db else { return nil }
            let sql = """
            SELECT s.id, s.title, s.started_at, s.ended_at,
                   COUNT(f.id) AS req_count,
                   COALESCE(SUM(f.request_body_size + f.response_body_size), 0) AS total_bytes
            FROM capture_sessions s
            LEFT JOIN captured_flows f ON f.session_id = s.id
            WHERE s.id = ?
            GROUP BY s.id;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, id)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            return readSession(stmt: stmt, includeHosts: true)
        }
    }

    public func fetchAllSessions() -> [CaptureSession] {
        queue.sync {
            guard let db else { return [] }
            let sql = """
            SELECT s.id, s.title, s.started_at, s.ended_at,
                   COUNT(f.id) AS req_count,
                   COALESCE(SUM(f.request_body_size + f.response_body_size), 0) AS total_bytes
            FROM capture_sessions s
            LEFT JOIN captured_flows f ON f.session_id = s.id
            GROUP BY s.id
            ORDER BY s.started_at DESC;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

            var sessions: [CaptureSession] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                sessions.append(readSession(stmt: stmt, includeHosts: true))
            }
            return sessions
        }
    }

    private func fetchTopHosts(sessionId: String, limit: Int = 4) -> [String] {
        guard let db else { return [] }
        let sql = """
        SELECT host, COUNT(*) AS cnt
        FROM captured_flows
        WHERE session_id = ? AND host != ''
        GROUP BY host
        ORDER BY cnt DESC
        LIMIT ?;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, sessionId)
        sqlite3_bind_int(stmt, 2, Int32(limit))

        var hosts: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            hosts.append(columnText(stmt, 0))
        }
        return hosts
    }

    private func readSession(stmt: OpaquePointer?, includeHosts: Bool) -> CaptureSession {
        let id = columnText(stmt, 0)
        var title = columnText(stmt, 1)
        // Legacy sessions were named "抓包会话 MM-dd HH:mm"; show only the date/time part.
        for prefix in ["抓包会话 ", "默认抓包会话"] where title.hasPrefix(prefix) {
            let rest = title.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            title = rest.isEmpty ? title : rest
        }
        let startedAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2))
        let endedAt: Date? = sqlite3_column_type(stmt, 3) == SQLITE_NULL
            ? nil
            : Date(timeIntervalSince1970: sqlite3_column_double(stmt, 3))
        let count = Int(sqlite3_column_int64(stmt, 4))
        let totalBytes = sqlite3_column_int64(stmt, 5)
        let hosts = includeHosts ? fetchTopHosts(sessionId: id) : []
        return CaptureSession(
            id: id,
            title: title,
            startedAt: startedAt,
            endedAt: endedAt,
            requestCount: count,
            totalBytes: totalBytes,
            sampleHosts: hosts
        )
    }

    // MARK: - Flows CRUD

    public func upsertFlow(_ flow: CapturedFlow) {
        queue.sync {
            guard let db else { return }

            // Ensure parent session exists to satisfy foreign key constraint
            let ensureSQL = "INSERT OR IGNORE INTO capture_sessions (id, title, started_at) VALUES (?, ?, ?);"
            var ensureStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, ensureSQL, -1, &ensureStmt, nil) == SQLITE_OK {
                bindText(ensureStmt, 1, flow.sessionId)
                bindText(ensureStmt, 2, Self.sessionTitle(for: flow.createdAt))
                sqlite3_bind_double(ensureStmt, 3, flow.createdAt.timeIntervalSince1970)
                sqlite3_step(ensureStmt)
                sqlite3_finalize(ensureStmt)
            }

            let sql = """
            INSERT OR REPLACE INTO captured_flows (
                id, session_id, created_at, completed_at, duration_ms,
                method, scheme, host, port, path, query, url,
                status_code, status_text, protocol_version,
                request_headers_json, request_headers_text, request_body, request_body_text, request_body_size, request_content_type,
                response_headers_json, response_headers_text, response_body, response_body_text, response_body_size, response_content_type,
                is_https, is_decrypted, is_replayed, parent_flow_id, error_message
            ) VALUES (
                ?, ?, ?, ?, ?,
                ?, ?, ?, ?, ?, ?, ?,
                ?, ?, ?,
                ?, ?, ?, ?, ?, ?,
                ?, ?, ?, ?, ?, ?,
                ?, ?, ?, ?, ?
            );
            """

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }

            let reqHeadersJSON = encodeHeaders(flow.requestHeaders)
            let reqHeadersText = flattenHeaders(flow.requestHeaders)
            let resHeadersJSON = encodeHeaders(flow.responseHeaders)
            let resHeadersText = flattenHeaders(flow.responseHeaders)
            let reqBodyText = extractSearchableText(data: flow.requestBody, contentType: flow.requestContentType)
            let resBodyText = extractSearchableText(data: flow.responseBody, contentType: flow.responseContentType)

            bindText(stmt, 1, flow.id)
            bindText(stmt, 2, flow.sessionId)
            sqlite3_bind_double(stmt, 3, flow.createdAt.timeIntervalSince1970)
            bindOptionalDouble(stmt, 4, flow.completedAt?.timeIntervalSince1970)
            bindOptionalInt(stmt, 5, flow.durationMs)

            bindText(stmt, 6, flow.method)
            bindText(stmt, 7, flow.scheme)
            bindText(stmt, 8, flow.host)
            sqlite3_bind_int(stmt, 9, Int32(flow.port))
            bindText(stmt, 10, flow.path)
            bindOptionalText(stmt, 11, flow.query)
            bindText(stmt, 12, flow.url)

            bindOptionalInt(stmt, 13, flow.statusCode)
            bindOptionalText(stmt, 14, flow.statusText)
            bindText(stmt, 15, flow.protocolVersion)

            bindText(stmt, 16, reqHeadersJSON)
            bindText(stmt, 17, reqHeadersText)
            bindOptionalBlob(stmt, 18, flow.requestBody)
            bindOptionalText(stmt, 19, reqBodyText)
            sqlite3_bind_int(stmt, 20, Int32(flow.requestBodySize))
            bindOptionalText(stmt, 21, flow.requestContentType)

            bindText(stmt, 22, resHeadersJSON)
            bindText(stmt, 23, resHeadersText)
            bindOptionalBlob(stmt, 24, flow.responseBody)
            bindOptionalText(stmt, 25, resBodyText)
            sqlite3_bind_int(stmt, 26, Int32(flow.responseBodySize))
            bindOptionalText(stmt, 27, flow.responseContentType)

            sqlite3_bind_int(stmt, 28, flow.isHTTPS ? 1 : 0)
            sqlite3_bind_int(stmt, 29, flow.isDecrypted ? 1 : 0)
            sqlite3_bind_int(stmt, 30, flow.isReplayed ? 1 : 0)
            bindOptionalText(stmt, 31, flow.parentFlowId)
            bindOptionalText(stmt, 32, flow.errorMessage)

            sqlite3_step(stmt)
        }
    }

    public func deleteFlow(id: String) {
        queue.sync {
            guard let db else { return }
            let sql = "DELETE FROM captured_flows WHERE id = ?;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, id)
            sqlite3_step(stmt)
        }
    }

    public func deleteAllData() {
        queue.sync {
            execute("DELETE FROM captured_flows;")
            execute("DELETE FROM capture_sessions;")
            execute("VACUUM;")
        }
    }

    public func fetchFlow(id: String) -> CapturedFlow? {
        queue.sync {
            guard let db else { return nil }
            let sql = "SELECT \(flowSelectColumns) FROM captured_flows WHERE id = ? LIMIT 1;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, id)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            return readFlow(stmt)
        }
    }

    // MARK: - Search & Query

    /// Searches captured flows across all sessions or a specific session with support for
    /// multi-keyword AND matching across domain, path, headers, and request/response body content.
    public func searchFlows(_ query: FlowSearchQuery, includePayloads: Bool = true) -> [CapturedFlow] {
        queue.sync {
            guard let db else { return [] }

            var conditions: [String] = []
            var bindings: [Any] = []

            if let sessionId = query.sessionId {
                conditions.append("session_id = ?")
                bindings.append(sessionId)
            }

            if let method = query.method, !method.isEmpty {
                conditions.append("UPPER(method) = ?")
                bindings.append(method.uppercased())
            }

            switch query.status {
            case .all:
                break
            case .success:
                conditions.append("status_code >= 200 AND status_code < 300")
            case .redirect:
                conditions.append("status_code >= 300 AND status_code < 400")
            case .clientError:
                conditions.append("status_code >= 400 AND status_code < 500")
            case .serverError:
                conditions.append("status_code >= 500 AND status_code < 600")
            case .failed:
                conditions.append("(error_message IS NOT NULL AND error_message != '')")
            }

            switch query.contentType {
            case .all:
                break
            case .json:
                conditions.append("(LOWER(COALESCE(response_content_type, '')) LIKE '%json%' OR LOWER(COALESCE(request_content_type, '')) LIKE '%json%')")
            case .html:
                conditions.append("LOWER(COALESCE(response_content_type, '')) LIKE '%html%'")
            case .image:
                conditions.append("LOWER(COALESCE(response_content_type, '')) LIKE 'image/%'")
            case .form:
                conditions.append("(LOWER(COALESCE(request_content_type, '')) LIKE '%form%' OR LOWER(COALESCE(request_content_type, '')) LIKE '%multipart%')")
            case .text:
                conditions.append("LOWER(COALESCE(response_content_type, '')) LIKE 'text/%'")
            }

            if query.httpsOnly {
                conditions.append("is_https = 1")
            }

            if query.replayedOnly {
                conditions.append("is_replayed = 1")
            }

            // Multi-keyword space-separated AND search
            let keywords = query.text
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .split(whereSeparator: { $0.isWhitespace })
                .map { String($0).lowercased() }

            for keyword in keywords {
                let pattern = "%\(escapeLike(keyword))%"
                switch query.scope {
                case .all:
                    conditions.append("""
                    (LOWER(host) LIKE ? ESCAPE '\\'
                     OR LOWER(path) LIKE ? ESCAPE '\\'
                     OR LOWER(COALESCE(query, '')) LIKE ? ESCAPE '\\'
                     OR LOWER(url) LIKE ? ESCAPE '\\'
                     OR LOWER(request_headers_text) LIKE ? ESCAPE '\\'
                     OR LOWER(response_headers_text) LIKE ? ESCAPE '\\'
                     OR LOWER(COALESCE(request_body_text, '')) LIKE ? ESCAPE '\\'
                     OR LOWER(COALESCE(response_body_text, '')) LIKE ? ESCAPE '\\')
                    """)
                    for _ in 0..<8 { bindings.append(pattern) }
                case .domain:
                    conditions.append("LOWER(host) LIKE ? ESCAPE '\\'")
                    bindings.append(pattern)
                case .path:
                    conditions.append("(LOWER(path) LIKE ? ESCAPE '\\' OR LOWER(COALESCE(query, '')) LIKE ? ESCAPE '\\')")
                    bindings.append(pattern)
                    bindings.append(pattern)
                case .content:
                    conditions.append("(LOWER(COALESCE(request_body_text, '')) LIKE ? ESCAPE '\\' OR LOWER(COALESCE(response_body_text, '')) LIKE ? ESCAPE '\\')")
                    bindings.append(pattern)
                    bindings.append(pattern)
                case .headers:
                    conditions.append("(LOWER(request_headers_text) LIKE ? ESCAPE '\\' OR LOWER(response_headers_text) LIKE ? ESCAPE '\\')")
                    bindings.append(pattern)
                    bindings.append(pattern)
                }
            }

            let columns = includePayloads ? flowSelectColumns : flowSummaryColumns
            var sql = "SELECT \(columns) FROM captured_flows"
            if !conditions.isEmpty {
                sql += " WHERE " + conditions.joined(separator: " AND ")
            }
            sql += " ORDER BY created_at DESC LIMIT ?;"

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }

            for (idx, value) in bindings.enumerated() {
                let paramIndex = Int32(idx + 1)
                if let str = value as? String {
                    bindText(stmt, paramIndex, str)
                } else if let intVal = value as? Int {
                    sqlite3_bind_int(stmt, paramIndex, Int32(intVal))
                }
            }
            sqlite3_bind_int(stmt, Int32(bindings.count + 1), Int32(query.limit))

            var results: [CapturedFlow] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                results.append(includePayloads ? readFlow(stmt) : readFlowSummary(stmt))
            }
            return results
        }
    }

    /// Exact (uncapped) counters for one session, used by the home screen metrics.
    public func sessionStats(sessionId: String) -> (total: Int, decrypted: Int, errors: Int) {
        queue.sync {
            guard let db else { return (0, 0, 0) }
            let sql = """
            SELECT COUNT(*),
                   COALESCE(SUM(CASE WHEN is_decrypted = 1 THEN 1 ELSE 0 END), 0),
                   COALESCE(SUM(CASE WHEN COALESCE(status_code, 0) >= 400
                                     THEN 1 ELSE 0 END), 0)
            FROM captured_flows WHERE session_id = ?;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return (0, 0, 0) }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, sessionId)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return (0, 0, 0) }
            return (Int(sqlite3_column_int64(stmt, 0)),
                    Int(sqlite3_column_int64(stmt, 1)),
                    Int(sqlite3_column_int64(stmt, 2)))
        }
    }

    public func fetchStats() -> (sessionCount: Int, flowCount: Int, dbSizeBytes: Int64) {
        queue.sync {
            guard let db else { return (0, 0, 0) }
            let sessionCount = scalarInt(db, "SELECT COUNT(*) FROM capture_sessions;")
            let flowCount = scalarInt(db, "SELECT COUNT(*) FROM captured_flows;")
            let size = (try? FileManager.default.attributesOfItem(atPath: dbURL.path)[.size] as? Int64) ?? 0
            return (sessionCount, flowCount, size)
        }
    }

    private func scalarInt(_ db: OpaquePointer, _ sql: String) -> Int {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    // MARK: - Column Mapping

    private let flowSummaryColumns = """
    id, session_id, created_at, completed_at, duration_ms,
    method, scheme, host, port, path, query, url,
    status_code, status_text, protocol_version,
    request_body_size, request_content_type,
    response_body_size, response_content_type,
    is_https, is_decrypted, is_replayed, parent_flow_id, error_message
    """

    private func readFlowSummary(_ stmt: OpaquePointer?) -> CapturedFlow {
        CapturedFlow(
            id: columnText(stmt, 0),
            sessionId: columnText(stmt, 1),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2)),
            completedAt: columnOptionalDouble(stmt, 3).map { Date(timeIntervalSince1970: $0) },
            durationMs: columnOptionalInt(stmt, 4),
            method: columnText(stmt, 5),
            scheme: columnText(stmt, 6),
            host: columnText(stmt, 7),
            port: Int(sqlite3_column_int(stmt, 8)),
            path: columnText(stmt, 9),
            query: columnOptionalText(stmt, 10),
            url: columnText(stmt, 11),
            statusCode: columnOptionalInt(stmt, 12),
            statusText: columnOptionalText(stmt, 13),
            protocolVersion: columnText(stmt, 14),
            requestHeaders: [],
            requestBody: nil,
            requestBodySize: Int(sqlite3_column_int(stmt, 15)),
            requestContentType: columnOptionalText(stmt, 16),
            responseHeaders: [],
            responseBody: nil,
            responseBodySize: Int(sqlite3_column_int(stmt, 17)),
            responseContentType: columnOptionalText(stmt, 18),
            isHTTPS: sqlite3_column_int(stmt, 19) != 0,
            isDecrypted: sqlite3_column_int(stmt, 20) != 0,
            isReplayed: sqlite3_column_int(stmt, 21) != 0,
            parentFlowId: columnOptionalText(stmt, 22),
            errorMessage: columnOptionalText(stmt, 23)
        )
    }

    private let flowSelectColumns = """
    id, session_id, created_at, completed_at, duration_ms,
    method, scheme, host, port, path, query, url,
    status_code, status_text, protocol_version,
    request_headers_json, request_body, request_body_size, request_content_type,
    response_headers_json, response_body, response_body_size, response_content_type,
    is_https, is_decrypted, is_replayed, parent_flow_id, error_message
    """

    private func readFlow(_ stmt: OpaquePointer?) -> CapturedFlow {
        CapturedFlow(
            id: columnText(stmt, 0),
            sessionId: columnText(stmt, 1),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2)),
            completedAt: columnOptionalDouble(stmt, 3).map { Date(timeIntervalSince1970: $0) },
            durationMs: columnOptionalInt(stmt, 4),
            method: columnText(stmt, 5),
            scheme: columnText(stmt, 6),
            host: columnText(stmt, 7),
            port: Int(sqlite3_column_int(stmt, 8)),
            path: columnText(stmt, 9),
            query: columnOptionalText(stmt, 10),
            url: columnText(stmt, 11),
            statusCode: columnOptionalInt(stmt, 12),
            statusText: columnOptionalText(stmt, 13),
            protocolVersion: columnText(stmt, 14),
            requestHeaders: decodeHeaders(columnText(stmt, 15)),
            requestBody: columnOptionalBlob(stmt, 16),
            requestBodySize: Int(sqlite3_column_int(stmt, 17)),
            requestContentType: columnOptionalText(stmt, 18),
            responseHeaders: decodeHeaders(columnText(stmt, 19)),
            responseBody: columnOptionalBlob(stmt, 20),
            responseBodySize: Int(sqlite3_column_int(stmt, 21)),
            responseContentType: columnOptionalText(stmt, 22),
            isHTTPS: sqlite3_column_int(stmt, 23) != 0,
            isDecrypted: sqlite3_column_int(stmt, 24) != 0,
            isReplayed: sqlite3_column_int(stmt, 25) != 0,
            parentFlowId: columnOptionalText(stmt, 26),
            errorMessage: columnOptionalText(stmt, 27)
        )
    }

    // MARK: - Helpers

    private func encodeHeaders(_ headers: [HTTPHeaderField]) -> String {
        guard let data = try? JSONEncoder().encode(headers),
              let json = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return json
    }

    private func decodeHeaders(_ json: String) -> [HTTPHeaderField] {
        guard let data = json.data(using: .utf8),
              let headers = try? JSONDecoder().decode([HTTPHeaderField].self, from: data) else {
            return []
        }
        return headers
    }

    private func flattenHeaders(_ headers: [HTTPHeaderField]) -> String {
        headers.map { "\($0.name): \($0.value)" }.joined(separator: "\n")
    }

    private func extractSearchableText(data: Data?, contentType: String?) -> String? {
        guard let data, !data.isEmpty else { return nil }
        if let ct = contentType?.lowercased(),
           ct.hasPrefix("image/") || ct.hasPrefix("video/") || ct.hasPrefix("audio/") || ct.contains("octet-stream") {
            return nil
        }
        // Limit searchable text slice to 256 KB per body for snappy SQLite queries
        let slice = data.prefix(262_144)
        return String(data: slice, encoding: .utf8)
    }

    private func escapeLike(_ input: String) -> String {
        input
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    private func bindText(_ stmt: OpaquePointer?, _ idx: Int32, _ value: String) {
        sqlite3_bind_text(stmt, idx, value, -1, transient)
    }

    private func bindOptionalText(_ stmt: OpaquePointer?, _ idx: Int32, _ value: String?) {
        if let value {
            sqlite3_bind_text(stmt, idx, value, -1, transient)
        } else {
            sqlite3_bind_null(stmt, idx)
        }
    }

    private func bindOptionalInt(_ stmt: OpaquePointer?, _ idx: Int32, _ value: Int?) {
        if let value {
            sqlite3_bind_int(stmt, idx, Int32(value))
        } else {
            sqlite3_bind_null(stmt, idx)
        }
    }

    private func bindOptionalDouble(_ stmt: OpaquePointer?, _ idx: Int32, _ value: Double?) {
        if let value {
            sqlite3_bind_double(stmt, idx, value)
        } else {
            sqlite3_bind_null(stmt, idx)
        }
    }

    private func bindOptionalBlob(_ stmt: OpaquePointer?, _ idx: Int32, _ value: Data?) {
        if let value, !value.isEmpty {
            _ = value.withUnsafeBytes { rawBuf in
                sqlite3_bind_blob(stmt, idx, rawBuf.baseAddress, Int32(value.count), transient)
            }
        } else {
            sqlite3_bind_null(stmt, idx)
        }
    }

    private func columnText(_ stmt: OpaquePointer?, _ idx: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: cStr)
    }

    private func columnOptionalText(_ stmt: OpaquePointer?, _ idx: Int32) -> String? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL,
              let cStr = sqlite3_column_text(stmt, idx) else { return nil }
        return String(cString: cStr)
    }

    private func columnOptionalInt(_ stmt: OpaquePointer?, _ idx: Int32) -> Int? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL else { return nil }
        return Int(sqlite3_column_int64(stmt, idx))
    }

    private func columnOptionalDouble(_ stmt: OpaquePointer?, _ idx: Int32) -> Double? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(stmt, idx)
    }

    private func columnOptionalBlob(_ stmt: OpaquePointer?, _ idx: Int32) -> Data? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL,
              let bytes = sqlite3_column_blob(stmt, idx) else { return nil }
        let count = Int(sqlite3_column_bytes(stmt, idx))
        return Data(bytes: bytes, count: count)
    }
}

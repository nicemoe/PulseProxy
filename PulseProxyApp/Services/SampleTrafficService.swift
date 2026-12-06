import Foundation

/// Seeds realistic developer API traffic for immediate exploration in iOS Simulator
/// or on-device preview without requiring an external app to trigger requests first.
enum SampleTrafficService {
    @discardableResult
    static func seedSampleSession(into targetSessionId: String? = nil) -> String {
        let createdSession = targetSessionId == nil
            ? CaptureDatabase.shared.createSession(title: "开发联调示例会话")
            : nil
        let sid = targetSessionId ?? createdSession!.id
        let now = Date()

        let flows: [CapturedFlow] = [
            CapturedFlow(
                sessionId: sid,
                createdAt: now.addingTimeInterval(-180),
                completedAt: now.addingTimeInterval(-179.72),
                durationMs: 280,
                method: "POST",
                scheme: "https",
                host: "api.acme-dev.io",
                port: 443,
                path: "/v2/auth/token",
                url: "https://api.acme-dev.io/v2/auth/token",
                statusCode: 200,
                statusText: "OK",
                requestHeaders: [
                    HTTPHeaderField(name: "Host", value: "api.acme-dev.io"),
                    HTTPHeaderField(name: "Content-Type", value: "application/json"),
                    HTTPHeaderField(name: "X-Client-Platform", value: "iOS 18.2"),
                    HTTPHeaderField(name: "X-Request-Id", value: "req_01J9M8X2")
                ],
                requestBody: Data("""
                {"grant_type":"refresh_token","client_id":"ios_app_prod","scope":"read write"}
                """.utf8),
                requestBodySize: 78,
                requestContentType: "application/json",
                responseHeaders: [
                    HTTPHeaderField(name: "Content-Type", value: "application/json; charset=utf-8"),
                    HTTPHeaderField(name: "Cache-Control", value: "no-store"),
                    HTTPHeaderField(name: "X-Trace-Id", value: "trc_9821fa0c")
                ],
                responseBody: Data("""
                {"access_token":"eyJhbGciOiJIUzI1NiJ9.demo_payload.sig","token_type":"Bearer","expires_in":3600,"user":{"id":1042,"role":"developer","region":"cn-east"}}
                """.utf8),
                responseBodySize: 158,
                responseContentType: "application/json; charset=utf-8",
                isHTTPS: true,
                isDecrypted: true
            ),
            CapturedFlow(
                sessionId: sid,
                createdAt: now.addingTimeInterval(-120),
                completedAt: now.addingTimeInterval(-119.86),
                durationMs: 142,
                method: "GET",
                scheme: "https",
                host: "api.github.com",
                port: 443,
                path: "/repos/apple/swift",
                query: "per_page=10&sort=updated",
                url: "https://api.github.com/repos/apple/swift?per_page=10&sort=updated",
                statusCode: 200,
                statusText: "OK",
                requestHeaders: [
                    HTTPHeaderField(name: "Host", value: "api.github.com"),
                    HTTPHeaderField(name: "Accept", value: "application/vnd.github+json"),
                    HTTPHeaderField(name: "User-Agent", value: "Hound/1.0")
                ],
                responseHeaders: [
                    HTTPHeaderField(name: "Content-Type", value: "application/json; charset=utf-8"),
                    HTTPHeaderField(name: "X-RateLimit-Remaining", value: "58"),
                    HTTPHeaderField(name: "ETag", value: "W/\"a4c19f2\"")
                ],
                responseBody: Data("""
                {"id":44838949,"full_name":"swiftlang/swift","language":"C++","stargazers_count":67840,"default_branch":"main","topics":["swift","compiler","ios","macos"]}
                """.utf8),
                responseBodySize: 155,
                responseContentType: "application/json; charset=utf-8",
                isHTTPS: true,
                isDecrypted: true
            ),
            CapturedFlow(
                sessionId: sid,
                createdAt: now.addingTimeInterval(-75),
                completedAt: now.addingTimeInterval(-74.61),
                durationMs: 390,
                method: "PUT",
                scheme: "https",
                host: "api.acme-dev.io",
                port: 443,
                path: "/v2/orders/ORD-20260418",
                url: "https://api.acme-dev.io/v2/orders/ORD-20260418",
                statusCode: 422,
                statusText: "Unprocessable Entity",
                requestHeaders: [
                    HTTPHeaderField(name: "Authorization", value: "Bearer eyJhbGciOi..."),
                    HTTPHeaderField(name: "Content-Type", value: "application/json")
                ],
                requestBody: Data("""
                {"status":"confirmed","coupon_code":"SPRING2026","items":[{"sku":"IP16PRO","qty":1}]}
                """.utf8),
                requestBodySize: 85,
                requestContentType: "application/json",
                responseHeaders: [
                    HTTPHeaderField(name: "Content-Type", value: "application/json"),
                    HTTPHeaderField(name: "X-Request-Id", value: "req_01J9M91A")
                ],
                responseBody: Data("""
                {"error":{"code":"COUPON_EXPIRED","message":"优惠券 SPRING2026 已过期","field":"coupon_code"}}
                """.utf8),
                responseBodySize: 96,
                responseContentType: "application/json",
                isHTTPS: true,
                isDecrypted: true
            ),
            CapturedFlow(
                sessionId: sid,
                createdAt: now.addingTimeInterval(-30),
                completedAt: now.addingTimeInterval(-29.91),
                durationMs: 88,
                method: "GET",
                scheme: "https",
                host: "httpbin.org",
                port: 443,
                path: "/get",
                query: "env=staging&debug=true",
                url: "https://httpbin.org/get?env=staging&debug=true",
                statusCode: 200,
                statusText: "OK",
                requestHeaders: [
                    HTTPHeaderField(name: "Accept", value: "application/json"),
                    HTTPHeaderField(name: "User-Agent", value: "Hound/1.0")
                ],
                responseHeaders: [
                    HTTPHeaderField(name: "Content-Type", value: "application/json"),
                    HTTPHeaderField(name: "Server", value: "gunicorn/19.9.0")
                ],
                responseBody: Data("""
                {"args":{"debug":"true","env":"staging"},"headers":{"Accept":"application/json","Host":"httpbin.org"},"url":"https://httpbin.org/get?env=staging&debug=true"}
                """.utf8),
                responseBodySize: 162,
                responseContentType: "application/json",
                isHTTPS: true,
                isDecrypted: true
            ),
            CapturedFlow(
                sessionId: sid,
                createdAt: now.addingTimeInterval(-10),
                completedAt: now.addingTimeInterval(-9.42),
                durationMs: 580,
                method: "DELETE",
                scheme: "https",
                host: "staging.payment-gateway.internal",
                port: 443,
                path: "/v1/webhooks/wh_9921",
                url: "https://staging.payment-gateway.internal/v1/webhooks/wh_9921",
                statusCode: 502,
                statusText: "Bad Gateway",
                requestHeaders: [
                    HTTPHeaderField(name: "Authorization", value: "Bearer sk_test_demo"),
                    HTTPHeaderField(name: "X-Idempotency-Key", value: "idem_88291")
                ],
                responseHeaders: [
                    HTTPHeaderField(name: "Content-Type", value: "application/json")
                ],
                responseBody: Data("""
                {"error":"upstream_timeout","upstream":"webhook-worker-03","retryable":true}
                """.utf8),
                responseBodySize: 76,
                responseContentType: "application/json",
                isHTTPS: true,
                isDecrypted: true
            )
        ]

        for flow in flows {
            CaptureDatabase.shared.upsertFlow(flow)
        }
        if let createdSession {
            CaptureDatabase.shared.endSession(id: createdSession.id)
        }
        NotificationCenter.default.post(name: .pulseFlowDidUpdate, object: nil)
        return sid
    }
}

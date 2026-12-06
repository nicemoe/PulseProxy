import Foundation
import Network

/// Tiny local HTTP server on `127.0.0.1:8899` used strictly to serve the locally generated
/// Root CA `.mobileconfig` profile to Safari for 1-tap iOS installation.
final class LocalCertServer: @unchecked Sendable {
    static let shared = LocalCertServer()

    private let queue = DispatchQueue(label: "cn.nicemoe.hound.certserver")
    private var listener: NWListener?

    var installProfileURL: URL {
        URL(string: "http://127.0.0.1:\(AppConfig.certServerPort)/hound-ca.mobileconfig")!
    }

    func start() throws {
        if listener != nil { return }
        guard let port = NWEndpoint.Port(rawValue: AppConfig.certServerPort) else { return }

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: port)

        let listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] conn in
            self?.handle(conn)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
            guard let data, let requestText = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }

            let firstLine = requestText.components(separatedBy: "\r\n").first ?? ""
            let path = firstLine.split(separator: " ").dropFirst().first.map(String.init) ?? "/"

            if path.contains("mobileconfig") {
                if let profile = try? CertificateAuthority.shared.buildMobileConfigProfile() {
                    self.send(
                        status: "200 OK",
                        contentType: "application/x-apple-aspen-config",
                        filename: "HoundRootCA.mobileconfig",
                        body: profile,
                        on: conn
                    )
                    return
                }
            } else if path.contains(".cer") {
                if let der = try? CertificateAuthority.shared.rootCACertificateDER() {
                    self.send(
                        status: "200 OK",
                        contentType: "application/x-x509-ca-cert",
                        filename: "HoundRootCA.cer",
                        body: der,
                        on: conn
                    )
                    return
                }
            }

            let html = """
            <!doctype html>
            <html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
            <title>Hound CA 证书安装</title>
            <style>body{font-family:-apple-system,sans-serif;padding:32px;background:#f8fafc;color:#2e3545;text-align:center}
            a{display:inline-block;margin-top:20px;padding:12px 24px;background:#3b6ef5;color:#fff;border-radius:10px;text-decoration:none;font-weight:600}</style>
            </head><body><h2>Hound 本地根证书</h2><p>点击下方按钮下载并安装 HTTPS 抓包描述文件。</p>
            <a href="/hound-ca.mobileconfig">安装描述文件</a></body></html>
            """
            self.send(status: "200 OK", contentType: "text/html; charset=utf-8", filename: nil, body: Data(html.utf8), on: conn)
        }
    }

    private func send(status: String, contentType: String, filename: String?, body: Data, on conn: NWConnection) {
        var headerLines = [
            "HTTP/1.1 \(status)",
            "Content-Type: \(contentType)",
            "Content-Length: \(body.count)",
            "Cache-Control: no-store",
            "Connection: close"
        ]
        if let filename {
            headerLines.append("Content-Disposition: attachment; filename=\"\(filename)\"")
        }
        var response = Data((headerLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        response.append(body)
        conn.send(content: response, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }
}

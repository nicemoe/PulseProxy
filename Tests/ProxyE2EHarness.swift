import Foundation

/// End-to-end verification harness executed on macOS in GitHub Actions CI.
/// Spins up the real `MITMProxyServer`, exports the generated Root CA PEM,
/// runs real `curl` HTTP & HTTPS MITM requests through the proxy, and asserts
/// that both succeed and are recorded with decrypted bodies in `CaptureDatabase`.
@main
struct ProxyE2EHarness {
    static func main() {
        let workDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("pulse-e2e-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)

        let caDir = workDir.appendingPathComponent("ca", isDirectory: true)
        let dbURL = workDir.appendingPathComponent("e2e.sqlite")
        let caPEMPath = workDir.appendingPathComponent("root_ca.pem").path

        let ca = CertificateAuthority(directory: caDir)
        let db = CaptureDatabase(url: dbURL)

        // Ensure shared singleton points to our test CA directory?
        // MITMProxyServer uses CertificateAuthority.shared, so ensure root CA on shared and export its PEM!
        let pem = try! CertificateAuthority.shared.rootCACertificatePEM()
        try! pem.write(toFile: caPEMPath, atomically: true, encoding: .utf8)
        _ = ca

        let session = db.createSession(title: "CI E2E Session")
        let settings = ProxySettings(enableHTTPSDecryption: true, allowInsecureUpstreamTLS: false, bypassHosts: [])
        let recorder = FlowRecorder(sessionId: session.id, initialSettings: settings, database: db)
        let server = MITMProxyServer(preferredPort: 19090, recorder: recorder)

        let readySem = DispatchSemaphore(value: 0)
        var boundPort: UInt16 = 0
        var startError: Error?
        server.start { result in
            switch result {
            case .success(let port):
                boundPort = port
            case .failure(let err):
                startError = err
            }
            readySem.signal()
        }

        if readySem.wait(timeout: .now() + 5) == .timedOut || startError != nil || boundPort == 0 {
            fputs("FAIL: MITMProxyServer failed to start: \(String(describing: startError))\n", stderr)
            exit(1)
        }
        print("OK: MITMProxyServer listening on 127.0.0.1:\(boundPort)")
        guard boundPort == 19090 else {
            fputs("FAIL: expected port 19090 (system proxy loop test depends on it), got \(boundPort)\n", stderr)
            exit(1)
        }

        // Test 1: Plain HTTP request through proxy
        let httpOut = runCurl([
            "-fsS", "--max-time", "15",
            "-x", "http://127.0.0.1:\(boundPort)",
            "http://example.com/"
        ])
        guard httpOut.exitCode == 0 && httpOut.stdout.contains("Example Domain") else {
            fputs("FAIL: Plain HTTP proxy failed (code=\(httpOut.exitCode)): \(httpOut.stderr)\n", stderr)
            exit(1)
        }
        print("OK: Plain HTTP proxy returned Example Domain")

        // Test 2: HTTPS MITM Decrypted request through proxy (verifying dynamic leaf cert + TLS + HTTP/1.1!)
        let httpsOut = runCurl([
            "-fsS", "--max-time", "15",
            "--cacert", caPEMPath,
            "-x", "http://127.0.0.1:\(boundPort)",
            "https://example.com/"
        ])
        guard httpsOut.exitCode == 0 && httpsOut.stdout.contains("Example Domain") else {
            fputs("FAIL: HTTPS MITM proxy failed (code=\(httpsOut.exitCode)): \(httpsOut.stderr)\n", stderr)
            exit(1)
        }
        print("OK: HTTPS MITM proxy decrypted and returned Example Domain")

        // Test 3: socket leak regression. Each HTTPS MITM request used to leak several sockets,
        // which on iOS (soft limit ~256 fds) quickly led to EMFILE "Too many open files".
        func openFDCount() -> Int {
            // Count only sockets, so harness pipes/files can't be mistaken for proxy leaks.
            guard let entries = try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd") else { return -1 }
            var sockets = 0
            for e in entries {
                guard let fd = Int32(e) else { continue }
                var st = stat()
                if fstat(fd, &st) == 0 && (st.st_mode & S_IFMT) == S_IFSOCK { sockets += 1 }
            }
            return sockets
        }
        Thread.sleep(forTimeInterval: 1.0)
        let fdBefore = openFDCount()
        for _ in 0..<40 {
            _ = runCurl(["-fsS", "--max-time", "15", "--cacert", caPEMPath,
                         "-x", "http://127.0.0.1:\(boundPort)", "https://example.com/"])
        }
        // Graceful TCP/TLS closes can take a moment; poll up to 15s for fds to return to baseline.
        var fdAfter = openFDCount()
        for i in 0..<15 {
            Thread.sleep(forTimeInterval: 1.0)
            fdAfter = openFDCount()
            print("  t+\(i + 1)s fds=\(fdAfter) \(server.debugLiveObjects)")
            if fdAfter - fdBefore < 10 { break }
        }
        print("FD count before=\(fdBefore) after 40 HTTPS requests=\(fdAfter)")
        guard fdAfter - fdBefore < 20 else {
            fputs("FAIL: socket leak detected (\(fdAfter - fdBefore) fds not released after 40 requests)\n", stderr)
            exit(1)
        }
        print("OK: no socket leak")

        // Give SQLite recorder a brief moment to flush
        Thread.sleep(forTimeInterval: 0.4)

        let flows = db.searchFlows(FlowSearchQuery(sessionId: session.id, limit: 500))
        print("Recorded flows count: \(flows.count)")
        for f in flows.prefix(8) {
            print("  - \(f.method) \(f.url) status=\(f.statusCode ?? -1) https=\(f.isHTTPS) decrypted=\(f.isDecrypted) bodyBytes=\(f.responseBodySize) err=\(f.errorMessage ?? "none")")
        }

        let hasHTTP = flows.contains { !$0.isHTTPS && $0.host == "example.com" && $0.statusCode == 200 }
        let hasDecryptedHTTPS = flows.contains {
            $0.isHTTPS && $0.isDecrypted && $0.host == "example.com" && $0.statusCode == 200
                && ($0.responseBodyText?.contains("Example Domain") == true)
        }

        server.stop()

        guard hasHTTP else {
            fputs("FAIL: Plain HTTP flow was not recorded in SQLite!\n", stderr)
            exit(1)
        }
        guard hasDecryptedHTTPS else {
            fputs("FAIL: Decrypted HTTPS flow with body was not recorded in SQLite!\n", stderr)
            exit(1)
        }

        print("ALL E2E PROXY TESTS PASSED!")
        exit(0)
    }

    static func runCurl(_ args: [String]) -> (exitCode: Int32, stdout: String, stderr: String) {
        // autoreleasepool + explicit close: otherwise the harness itself leaks the 2 pipe read
        // handles per curl invocation (no run loop drains autoreleased FileHandles here),
        // which would be mis-reported as a proxy socket leak.
        autoreleasepool {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
            proc.arguments = args
            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe
            try! proc.run()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            try? outPipe.fileHandleForReading.close()
            try? errPipe.fileHandleForReading.close()
            try? outPipe.fileHandleForWriting.close()
            try? errPipe.fileHandleForWriting.close()
            let out = String(data: outData, encoding: .utf8) ?? ""
            let err = String(data: errData, encoding: .utf8) ?? ""
            return (proc.terminationStatus, out, err)
        }
    }
}

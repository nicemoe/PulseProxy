import CommonCrypto
import CryptoKit
import Darwin
import Foundation
import Security

public enum CertificateError: LocalizedError {
    case keyGenerationFailed(String)
    case keyExportFailed
    case keyImportFailed
    case signingFailed(String)
    case certificateCreationFailed
    case identityCreationFailed(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .keyGenerationFailed(let msg): return "密钥生成失败: \(msg)"
        case .keyExportFailed: return "密钥导出失败"
        case .keyImportFailed: return "密钥导入失败"
        case .signingFailed(let msg): return "证书签名失败: \(msg)"
        case .certificateCreationFailed: return "无法构建 X.509 证书"
        case .identityCreationFailed(let status): return "无法创建 TLS Identity (OSStatus \(status))"
        }
    }
}

public enum CATrustStatus: Equatable, Sendable {
    case notGenerated
    case installedAndTrusted
    case notTrusted(reason: String?)

    public var isTrusted: Bool {
        if case .installedAndTrusted = self { return true }
        return false
    }
}

public struct RootCAInfo: Equatable, Sendable {
    public let commonName: String
    public let sha256Fingerprint: String
    public let createdAt: Date
    public let expiresAt: Date
    public let isInstalledAndReady: Bool
}

/// Manages the local self-signed Root CA and dynamically issues per-host TLS leaf
/// `SecIdentity` objects for HTTPS MITM inspection. Shared across Main App and Extension
/// via the App Group container.
public final class CertificateAuthority: @unchecked Sendable {
    public static let shared = CertificateAuthority()

    private let lock = NSLock()
    private let caCertURL: URL
    private let caKeyURL: URL
    private let leafKeyURL: URL
    private let caMetaURL: URL

    private var cachedCAKey: SecKey?
    private var cachedCACertDER: Data?
    private var cachedCASubjectKeyID: Data?
    private var cachedLeafPrivateKey: SecKey?
    private var cachedLeafPrivateKeyPKCS1: Data?
    private var cachedLeafPublicKeyPKCS1: Data?

    /// In-memory LRU-like cache of per-host TLS identities (capped to stay lean in NetworkExtension).
    private var identityCache: [String: SecIdentity] = [:]
    private var identityOrder: [String] = []
    private let maxCachedIdentities = 40

    private static let leafKeyTag = "cn.nicemoe.hound.leaf.privatekey".data(using: .utf8)!

    private struct CAMetadata: Codable {
        let commonName: String
        let createdAt: Date
        let expiresAt: Date
        let sha256Fingerprint: String
    }

    public init(directory: URL = AppConfig.caDirectoryURL) {
        self.caCertURL = directory.appendingPathComponent("pulse_root_ca.cer")
        self.caKeyURL = directory.appendingPathComponent("pulse_root_ca.key")
        self.leafKeyURL = directory.appendingPathComponent("pulse_leaf.key")
        self.caMetaURL = directory.appendingPathComponent("pulse_root_ca.meta.json")
    }

    // MARK: - Root CA Lifecycle

    public var hasRootCA: Bool {
        FileManager.default.fileExists(atPath: caCertURL.path)
            && FileManager.default.fileExists(atPath: caKeyURL.path)
    }

    public func rootCAInfo() -> RootCAInfo? {
        guard hasRootCA,
              let data = try? Data(contentsOf: caMetaURL),
              let meta = try? JSONDecoder().decode(CAMetadata.self, from: data) else {
            return nil
        }
        return RootCAInfo(
            commonName: meta.commonName,
            sha256Fingerprint: meta.sha256Fingerprint,
            createdAt: meta.createdAt,
            expiresAt: meta.expiresAt,
            isInstalledAndReady: true
        )
    }

    /// Ensures a Root CA and shared Leaf RSA key exist on disk, generating them if absent.
    public func ensureRootCA() throws -> Data {
        lock.lock()
        defer { lock.unlock() }

        if let existing = try? loadExistingCACertDERLocked() {
            return existing
        }
        return try generateNewRootCALocked()
    }

    /// Regenerates a brand new Root CA (invalidates previously installed profiles).
    @discardableResult
    public func regenerateRootCA() throws -> Data {
        lock.lock()
        defer { lock.unlock() }

        cachedCAKey = nil
        cachedCACertDER = nil
        cachedCASubjectKeyID = nil
        cachedLeafPrivateKey = nil
        cachedLeafPrivateKeyPKCS1 = nil
        cachedLeafPublicKeyPKCS1 = nil
        identityCache.removeAll()
        identityOrder.removeAll()
        cleanupLeafKeychainItems()

        try? FileManager.default.removeItem(at: caCertURL)
        try? FileManager.default.removeItem(at: caKeyURL)
        try? FileManager.default.removeItem(at: leafKeyURL)
        try? FileManager.default.removeItem(at: caMetaURL)

        return try generateNewRootCALocked()
    }

    /// Returns the Root CA certificate in DER (`.cer`) format.
    public func rootCACertificateDER() throws -> Data {
        try ensureRootCA()
    }

    /// Returns the Root CA certificate in PEM format.
    public func rootCACertificatePEM() throws -> String {
        let der = try ensureRootCA()
        let b64 = der.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        return "-----BEGIN CERTIFICATE-----\n\(b64)\n-----END CERTIFICATE-----\n"
    }

    /// Builds an Apple `.mobileconfig` Configuration Profile for 1-tap Safari installation on iOS.
    public func buildMobileConfigProfile() throws -> Data {
        let der = try ensureRootCA()
        let certBase64 = der.base64EncodedString()
        let rootUUID = UUID().uuidString.uppercased()
        let payloadUUID = UUID().uuidString.uppercased()

        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>PayloadContent</key>
            <array>
                <dict>
                    <key>PayloadCertificateFileName</key>
                    <string>PulseRootCA.cer</string>
                    <key>PayloadContent</key>
                    <data>\(certBase64)</data>
                    <key>PayloadDescription</key>
                    <string>用于本机 HTTPS 开发调试抓包的本地根证书（私钥仅存储在本机）</string>
                    <key>PayloadDisplayName</key>
                    <string>\(AppConfig.caCommonName)</string>
                    <key>PayloadIdentifier</key>
                    <string>\(AppConfig.appBundleIdentifier).rootca.\(payloadUUID)</string>
                    <key>PayloadType</key>
                    <string>com.apple.security.root</string>
                    <key>PayloadUUID</key>
                    <string>\(payloadUUID)</string>
                    <key>PayloadVersion</key>
                    <integer>1</integer>
                </dict>
            </array>
            <key>PayloadDescription</key>
            <string>安装后请前往“设置 → 通用 → 关于本机 → 证书信任设置”开启完全信任以解密 HTTPS 流量。</string>
            <key>PayloadDisplayName</key>
            <string>\(AppConfig.caCommonName)</string>
            <key>PayloadIdentifier</key>
            <string>\(AppConfig.appBundleIdentifier).profile</string>
            <key>PayloadOrganization</key>
            <string>\(AppConfig.caOrganization)</string>
            <key>PayloadRemovalDisallowed</key>
            <false/>
            <key>PayloadType</key>
            <string>Configuration</string>
            <key>PayloadUUID</key>
            <string>\(rootUUID)</string>
            <key>PayloadVersion</key>
            <integer>1</integer>
        </dict>
        </plist>
        """
        return Data(xml.utf8)
    }

    /// Evaluates whether the local Root CA is actually installed AND enabled for full TLS
    /// trust in iOS Settings → General → About → Certificate Trust Settings.
    public func evaluateSystemTrust() -> CATrustStatus {
        lock.lock()
        defer { lock.unlock() }

        guard hasRootCA else { return .notGenerated }
        do {
            let caDER = try loadOrGenerateMaterialsLocked()
            guard let caKey = cachedCAKey,
                  let caSKI = cachedCASubjectKeyID,
                  let leafPubPKCS1 = cachedLeafPublicKeyPKCS1 else {
                return .notTrusted(reason: "本地根证书密钥未就绪")
            }

            let probeHost = "pulse-trust-check.example.com"
            let now = Date()
            let probeDER = try signLeafCertificate(
                host: probeHost,
                leafPublicKeyPKCS1: leafPubPKCS1,
                caPrivateKey: caKey,
                caSubjectKeyID: caSKI,
                notBefore: now.addingTimeInterval(-3600),
                notAfter: now.addingTimeInterval(30 * 86_400)
            )

            guard let probeCert = SecCertificateCreateWithData(nil, probeDER as CFData),
                  let rootCert = SecCertificateCreateWithData(nil, caDER as CFData) else {
                return .notTrusted(reason: "证书解析失败")
            }

            let policy = SecPolicyCreateSSL(true, probeHost as CFString)
            var trust: SecTrust?
            let status = SecTrustCreateWithCertificates([probeCert, rootCert] as CFArray, policy, &trust)
            guard status == errSecSuccess, let trust else {
                return .notTrusted(reason: "无法创建系统信任评估对象")
            }

            var cfError: CFError?
            if SecTrustEvaluateWithError(trust, &cfError) {
                return .installedAndTrusted
            } else {
                let reason = (cfError as Error?)?.localizedDescription
                return .notTrusted(reason: reason)
            }
        } catch {
            return .notTrusted(reason: error.localizedDescription)
        }
    }

    /// Exports CA materials for syncing into `NETunnelProviderProtocol.providerConfiguration`
    /// as a resilient fallback if App Group containers are unavailable under custom re-signing.
    public func exportSharedMaterials() -> [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        var dict: [String: Any] = [:]
        if let cert = try? Data(contentsOf: caCertURL) { dict["pulse_ca_cert"] = cert }
        if let key = try? Data(contentsOf: caKeyURL) { dict["pulse_ca_key"] = key }
        if let leaf = try? Data(contentsOf: leafKeyURL) { dict["pulse_leaf_key"] = leaf }
        return dict
    }

    /// Imports CA materials provided by the Main App into the extension's certificate directory.
    public func importSharedMaterialsIfNeeded(from config: [String: Any]) {
        lock.lock()
        defer { lock.unlock() }
        guard let cert = config["pulse_ca_cert"] as? Data,
              let key = config["pulse_ca_key"] as? Data,
              let leaf = config["pulse_leaf_key"] as? Data else {
            return
        }
        // Only overwrite if missing or different from the Main App's CA
        let currentCert = try? Data(contentsOf: caCertURL)
        if currentCert != cert {
            try? writeProtected(cert, to: caCertURL)
            try? writeProtected(key, to: caKeyURL)
            try? writeProtected(leaf, to: leafKeyURL)
            cachedCAKey = nil
            cachedCACertDER = nil
            cachedCASubjectKeyID = nil
            cachedLeafPrivateKey = nil
            cachedLeafPrivateKeyPKCS1 = nil
            cachedLeafPublicKeyPKCS1 = nil
            identityCache.removeAll()
            identityOrder.removeAll()
        }
    }

    // MARK: - Dynamic Leaf Certificate Issuance

    /// Returns a `SecIdentity` signed by our local Root CA for the requested `host`
    /// (supports DNS hostnames as well as IPv4 / IPv6 literals).
    public func identity(forHost rawHost: String) throws -> SecIdentity {
        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[] "))

        lock.lock()
        defer { lock.unlock() }

        if let cached = identityCache[host] {
            return cached
        }

        _ = try loadOrGenerateMaterialsLocked()
        guard let caPrivateKey = cachedCAKey,
              let caSKI = cachedCASubjectKeyID,
              let leafPrivPKCS1 = cachedLeafPrivateKeyPKCS1,
              let leafPubPKCS1 = cachedLeafPublicKeyPKCS1 else {
            throw CertificateError.keyImportFailed
        }

        // Issue leaf certificate valid for 365 days (strictly <= Apple's 398-day TLS leaf limit)
        let now = Date()
        let notBefore = now.addingTimeInterval(-86_400)
        let notAfter = now.addingTimeInterval(365 * 86_400)

        let leafDER = try signLeafCertificate(
            host: host,
            leafPublicKeyPKCS1: leafPubPKCS1,
            caPrivateKey: caPrivateKey,
            caSubjectKeyID: caSKI,
            notBefore: notBefore,
            notAfter: notAfter
        )

        guard SecCertificateCreateWithData(nil, leafDER as CFData) != nil else {
            throw CertificateError.certificateCreationFailed
        }

        let identity = try makeIdentityViaPKCS12(
            certificateDER: leafDER,
            privateKeyPKCS1: leafPrivPKCS1,
            publicKeyPKCS1: leafPubPKCS1
        )

        // Update bounded in-memory cache
        identityCache[host] = identity
        identityOrder.append(host)
        if identityOrder.count > maxCachedIdentities {
            let evicted = identityOrder.removeFirst()
            identityCache.removeValue(forKey: evicted)
        }

        return identity
    }

    // MARK: - Internal Crypto & Keychain Helpers

    private func loadExistingCACertDERLocked() throws -> Data? {
        guard hasRootCA else { return nil }
        if let cached = cachedCACertDER { return cached }
        let der = try Data(contentsOf: caCertURL)
        cachedCACertDER = der
        return der
    }

    private func loadOrGenerateMaterialsLocked() throws -> Data {
        if cachedCAKey != nil, cachedCACertDER != nil, cachedLeafPrivateKey != nil,
           cachedLeafPrivateKeyPKCS1 != nil, cachedLeafPublicKeyPKCS1 != nil {
            return cachedCACertDER!
        }

        if hasRootCA,
           let certDER = try? Data(contentsOf: caCertURL),
           let caKeyDER = try? Data(contentsOf: caKeyURL),
           let caKey = importRSAPrivateKey(from: caKeyDER),
           let caPub = SecKeyCopyPublicKey(caKey),
           let caPubDER = exportKeyData(caPub) {
            cachedCACertDER = certDER
            cachedCAKey = caKey
            cachedCASubjectKeyID = sha1(caPubDER)

            // Load or create shared leaf key
            if let leafKeyDER = try? Data(contentsOf: leafKeyURL),
               let leafKey = importRSAPrivateKey(from: leafKeyDER),
               let leafPub = SecKeyCopyPublicKey(leafKey),
               let leafPubDER = exportKeyData(leafPub) {
                cachedLeafPrivateKey = leafKey
                cachedLeafPrivateKeyPKCS1 = leafKeyDER
                cachedLeafPublicKeyPKCS1 = leafPubDER
            } else {
                let leafKey = try generateRSAPrivateKey(bits: 2048)
                guard let leafKeyDER = exportKeyData(leafKey),
                      let leafPub = SecKeyCopyPublicKey(leafKey),
                      let leafPubDER = exportKeyData(leafPub) else {
                    throw CertificateError.keyExportFailed
                }
                try writeProtected(leafKeyDER, to: leafKeyURL)
                cachedLeafPrivateKey = leafKey
                cachedLeafPrivateKeyPKCS1 = leafKeyDER
                cachedLeafPublicKeyPKCS1 = leafPubDER
            }
            return certDER
        }

        return try generateNewRootCALocked()
    }

    private func generateNewRootCALocked() throws -> Data {
        let caKey = try generateRSAPrivateKey(bits: 2048)
        let leafKey = try generateRSAPrivateKey(bits: 2048)

        guard let caKeyDER = exportKeyData(caKey),
              let caPub = SecKeyCopyPublicKey(caKey),
              let caPubPKCS1 = exportKeyData(caPub),
              let leafKeyDER = exportKeyData(leafKey),
              let leafPub = SecKeyCopyPublicKey(leafKey),
              let leafPubPKCS1 = exportKeyData(leafPub) else {
            throw CertificateError.keyExportFailed
        }

        let now = Date()
        let notBefore = now.addingTimeInterval(-86_400)
        // 820 days stays safely within Apple's 825-day validity window
        let notAfter = now.addingTimeInterval(820 * 86_400)
        let ski = sha1(caPubPKCS1)

        let caCertDER = try signRootCACertificate(
            caPublicKeyPKCS1: caPubPKCS1,
            caPrivateKey: caKey,
            subjectKeyID: ski,
            notBefore: notBefore,
            notAfter: notAfter
        )

        try writeProtected(caCertDER, to: caCertURL)
        try writeProtected(caKeyDER, to: caKeyURL)
        try writeProtected(leafKeyDER, to: leafKeyURL)

        let fingerprint = SHA256.hash(data: caCertDER)
            .map { String(format: "%02X", $0) }
            .joined(separator: ":")
        let meta = CAMetadata(
            commonName: AppConfig.caCommonName,
            createdAt: now,
            expiresAt: notAfter,
            sha256Fingerprint: fingerprint
        )
        if let metaData = try? JSONEncoder().encode(meta) {
            try? writeProtected(metaData, to: caMetaURL)
        }

        cachedCAKey = caKey
        cachedCACertDER = caCertDER
        cachedCASubjectKeyID = ski
        cachedLeafPrivateKey = leafKey
        cachedLeafPrivateKeyPKCS1 = leafKeyDER
        cachedLeafPublicKeyPKCS1 = leafPubPKCS1

        return caCertDER
    }

    private func signRootCACertificate(
        caPublicKeyPKCS1: Data,
        caPrivateKey: SecKey,
        subjectKeyID: Data,
        notBefore: Date,
        notAfter: Date
    ) throws -> Data {
        let dn = ASN1DER.distinguishedName(commonName: AppConfig.caCommonName, organization: AppConfig.caOrganization)

        // BasicConstraints: CA = TRUE (critical)
        let basicConstraints = ASN1DER.x509Extension(
            oid: [2, 5, 29, 19],
            critical: true,
            value: ASN1DER.sequence([ASN1DER.boolean(true)])
        )
        // KeyUsage: digitalSignature (bit 0) | keyCertSign (bit 5) | cRLSign (bit 6) = 0x86, 1 unused bit
        let keyUsage = ASN1DER.x509Extension(
            oid: [2, 5, 29, 15],
            critical: true,
            value: ASN1DER.bitString(Data([0x86]), unusedBits: 1)
        )
        // SubjectKeyIdentifier
        let skiExt = ASN1DER.x509Extension(
            oid: [2, 5, 29, 14],
            critical: false,
            value: ASN1DER.octetString(subjectKeyID)
        )

        let extensions = ASN1DER.explicitContext(
            tagNumber: 3,
            content: ASN1DER.sequence([basicConstraints, keyUsage, skiExt])
        )

        let tbs = ASN1DER.sequence([
            ASN1DER.explicitContext(tagNumber: 0, content: ASN1DER.integer(2)), // v3
            ASN1DER.positiveInteger(randomSerial()),
            ASN1DER.algorithmIdentifierRSAWithSHA256(),
            dn,
            ASN1DER.sequence([ASN1DER.time(notBefore), ASN1DER.time(notAfter)]),
            dn,
            ASN1DER.subjectPublicKeyInfo(rsaPublicKeyPKCS1: caPublicKeyPKCS1),
            extensions
        ])

        let signature = try rsaSignSHA256(tbs, privateKey: caPrivateKey)
        return ASN1DER.sequence([
            tbs,
            ASN1DER.algorithmIdentifierRSAWithSHA256(),
            ASN1DER.bitString(signature, unusedBits: 0)
        ])
    }

    private func signLeafCertificate(
        host: String,
        leafPublicKeyPKCS1: Data,
        caPrivateKey: SecKey,
        caSubjectKeyID: Data,
        notBefore: Date,
        notAfter: Date
    ) throws -> Data {
        let issuerDN = ASN1DER.distinguishedName(commonName: AppConfig.caCommonName, organization: AppConfig.caOrganization)
        let subjectDN = ASN1DER.distinguishedName(commonName: host, organization: AppConfig.caOrganization)

        // BasicConstraints: CA = FALSE (critical)
        let basicConstraints = ASN1DER.x509Extension(
            oid: [2, 5, 29, 19],
            critical: true,
            value: ASN1DER.sequence([])
        )
        // KeyUsage: digitalSignature (bit 0) | keyEncipherment (bit 2) = 0xA0, 5 unused bits
        let keyUsage = ASN1DER.x509Extension(
            oid: [2, 5, 29, 15],
            critical: true,
            value: ASN1DER.bitString(Data([0xA0]), unusedBits: 5)
        )
        // ExtendedKeyUsage: id-kp-serverAuth
        let extKeyUsage = ASN1DER.x509Extension(
            oid: [2, 5, 29, 37],
            critical: false,
            value: ASN1DER.sequence([ASN1DER.oid([1, 3, 6, 1, 5, 5, 7, 3, 1])])
        )
        // SubjectAltName: iPAddress [7] if literal IP, else dNSName [2]
        let sanEntry: Data
        if let ipBytes = parseIPAddressBytes(host) {
            sanEntry = ASN1DER.implicitContext(tagNumber: 7, content: ipBytes)
        } else {
            sanEntry = ASN1DER.implicitContext(tagNumber: 2, content: Data(host.utf8))
        }
        let sanExt = ASN1DER.x509Extension(
            oid: [2, 5, 29, 17],
            critical: false,
            value: ASN1DER.sequence([sanEntry])
        )
        // AuthorityKeyIdentifier: keyIdentifier [0]
        let akiExt = ASN1DER.x509Extension(
            oid: [2, 5, 29, 35],
            critical: false,
            value: ASN1DER.sequence([ASN1DER.implicitContext(tagNumber: 0, content: caSubjectKeyID)])
        )

        let extensions = ASN1DER.explicitContext(
            tagNumber: 3,
            content: ASN1DER.sequence([basicConstraints, keyUsage, extKeyUsage, sanExt, akiExt])
        )

        let tbs = ASN1DER.sequence([
            ASN1DER.explicitContext(tagNumber: 0, content: ASN1DER.integer(2)), // v3
            ASN1DER.positiveInteger(randomSerial()),
            ASN1DER.algorithmIdentifierRSAWithSHA256(),
            issuerDN,
            ASN1DER.sequence([ASN1DER.time(notBefore), ASN1DER.time(notAfter)]),
            subjectDN,
            ASN1DER.subjectPublicKeyInfo(rsaPublicKeyPKCS1: leafPublicKeyPKCS1),
            extensions
        ])

        let signature = try rsaSignSHA256(tbs, privateKey: caPrivateKey)
        return ASN1DER.sequence([
            tbs,
            ASN1DER.algorithmIdentifierRSAWithSHA256(),
            ASN1DER.bitString(signature, unusedBits: 0)
        ])
    }

    /// Creates an in-memory `SecIdentity` via standard RFC 7292 PKCS#12 (`pkcs8ShroudedKeyBag`
    /// with `pbeWithSHAAnd3-KeyTripleDES-CBC` + `certBag` + `HMAC-SHA1` MacData) imported via
    /// Apple's `SecPKCS12Import`. Works 100% identically on iOS and macOS with ZERO Keychain issues!
    private func makeIdentityViaPKCS12(
        certificateDER: Data,
        privateKeyPKCS1: Data,
        publicKeyPKCS1: Data
    ) throws -> SecIdentity {
        let passphrase = "pulse"
        var passwordBMP = Data()
        for scalar in passphrase.utf16 {
            passwordBMP.append(UInt8((scalar >> 8) & 0xFF))
            passwordBMP.append(UInt8(scalar & 0xFF))
        }
        passwordBMP.append(contentsOf: [0x00, 0x00]) // RFC 7292 null-terminated BMPString

        let salt = Data([0x50, 0x75, 0x6C, 0x73, 0x65, 0x43, 0x41, 0x31])
        let iterations = 1

        let localKeyId = sha1(publicKeyPKCS1)
        let localKeyIdAttr = ASN1DER.sequence([
            ASN1DER.oid([1, 2, 840, 113549, 1, 9, 21]), // localKeyID
            ASN1DER.set([ASN1DER.octetString(localKeyId)])
        ])
        let bagAttrs = ASN1DER.set([localKeyIdAttr])

        // PKCS#8 PrivateKeyInfo wrapping PKCS#1 RSAPrivateKey
        let rsaAlgId = ASN1DER.sequence([
            ASN1DER.oid([1, 2, 840, 113549, 1, 1, 1]),
            ASN1DER.null()
        ])
        let privateKeyInfo = ASN1DER.sequence([
            ASN1DER.integer(0),
            rsaAlgId,
            ASN1DER.octetString(privateKeyPKCS1)
        ])

        // Encrypt PrivateKeyInfo with pbeWithSHAAnd3-KeyTripleDES-CBC (1.2.840.113549.1.12.1.3)
        let desKey = pkcs12DeriveSHA1(idByte: 1, salt: salt, passwordBMP: passwordBMP, iterations: iterations, desiredBytes: 24)
        let desIV = pkcs12DeriveSHA1(idByte: 2, salt: salt, passwordBMP: passwordBMP, iterations: iterations, desiredBytes: 8)
        let encryptedKeyBytes = try encrypt3DESCBC(privateKeyInfo, key: desKey, iv: desIV)

        let pbeAlgId = ASN1DER.sequence([
            ASN1DER.oid([1, 2, 840, 113549, 1, 12, 1, 3]), // pbeWithSHAAnd3-KeyTripleDES-CBC
            ASN1DER.sequence([
                ASN1DER.octetString(salt),
                ASN1DER.integer(iterations)
            ])
        ])
        let encryptedPrivateKeyInfo = ASN1DER.sequence([
            pbeAlgId,
            ASN1DER.octetString(encryptedKeyBytes)
        ])

        // SafeBag 1: pkcs8ShroudedKeyBag (1.2.840.113549.1.12.10.1.2)
        let shroudedKeyBag = ASN1DER.sequence([
            ASN1DER.oid([1, 2, 840, 113549, 1, 12, 10, 1, 2]),
            ASN1DER.explicitContext(tagNumber: 0, content: encryptedPrivateKeyInfo),
            bagAttrs
        ])

        // SafeBag 2: certBag (1.2.840.113549.1.12.10.1.3) -> x509Certificate (1.2.840.113549.1.9.22.1)
        let certBagValue = ASN1DER.sequence([
            ASN1DER.oid([1, 2, 840, 113549, 1, 9, 22, 1]),
            ASN1DER.explicitContext(tagNumber: 0, content: ASN1DER.octetString(certificateDER))
        ])
        let certBag = ASN1DER.sequence([
            ASN1DER.oid([1, 2, 840, 113549, 1, 12, 10, 1, 3]),
            ASN1DER.explicitContext(tagNumber: 0, content: certBagValue),
            bagAttrs
        ])

        let safeContents = ASN1DER.sequence([shroudedKeyBag, certBag])
        let safeContentInfo = ASN1DER.sequence([
            ASN1DER.oid([1, 2, 840, 113549, 1, 7, 1]), // pkcs7-data
            ASN1DER.explicitContext(tagNumber: 0, content: ASN1DER.octetString(safeContents))
        ])
        let authenticatedSafe = ASN1DER.sequence([safeContentInfo])

        let authSafeContentInfo = ASN1DER.sequence([
            ASN1DER.oid([1, 2, 840, 113549, 1, 7, 1]), // pkcs7-data
            ASN1DER.explicitContext(tagNumber: 0, content: ASN1DER.octetString(authenticatedSafe))
        ])

        // RFC 7292 Appendix B.2 HMAC-SHA1 MacData
        let macKey = pkcs12DeriveSHA1(idByte: 3, salt: salt, passwordBMP: passwordBMP, iterations: iterations, desiredBytes: 20)
        let hmac = Data(HMAC<Insecure.SHA1>.authenticationCode(for: authenticatedSafe, using: SymmetricKey(data: macKey)))

        let sha1AlgId = ASN1DER.sequence([
            ASN1DER.oid([1, 3, 14, 3, 2, 26]), // id-sha1
            ASN1DER.null()
        ])
        let digestInfo = ASN1DER.sequence([
            sha1AlgId,
            ASN1DER.octetString(hmac)
        ])
        let macData = ASN1DER.sequence([
            digestInfo,
            ASN1DER.octetString(salt),
            ASN1DER.integer(iterations)
        ])

        let pfx = ASN1DER.sequence([
            ASN1DER.integer(3),
            authSafeContentInfo,
            macData
        ])

        let options: [String: Any] = [
            kSecImportExportPassphrase as String: passphrase
        ]
        var rawItems: CFArray?
        let status = SecPKCS12Import(pfx as CFData, options as CFDictionary, &rawItems)
        guard status == errSecSuccess,
              let items = rawItems as? [[String: Any]],
              let first = items.first,
              let identityRef = first[kSecImportItemIdentity as String] else {
            throw CertificateError.identityCreationFailed(status)
        }
        return (identityRef as! SecIdentity)
    }

    private func encrypt3DESCBC(_ plaintext: Data, key: Data, iv: Data) throws -> Data {
        var outBytes = [UInt8](repeating: 0, count: plaintext.count + kCCBlockSize3DES)
        var outLength: Int = 0
        let status = plaintext.withUnsafeBytes { ptPtr in
            key.withUnsafeBytes { keyPtr in
                iv.withUnsafeBytes { ivPtr in
                    CCCrypt(
                        CCOperation(kCCEncrypt),
                        CCAlgorithm(kCCAlgorithm3DES),
                        CCOptions(kCCOptionPKCS7Padding),
                        keyPtr.baseAddress,
                        kCCKeySize3DES,
                        ivPtr.baseAddress,
                        ptPtr.baseAddress,
                        plaintext.count,
                        &outBytes,
                        outBytes.count,
                        &outLength
                    )
                }
            }
        }
        guard status == kCCSuccess else {
            throw CertificateError.identityCreationFailed(OSStatus(status))
        }
        return Data(outBytes.prefix(outLength))
    }

    /// Full RFC 7292 Appendix B.2 PKCS#12 SHA-1 key derivation supporting multi-block outputs (e.g. 24-byte 3DES).
    private func pkcs12DeriveSHA1(
        idByte: UInt8,
        salt: Data,
        passwordBMP: Data,
        iterations: Int,
        desiredBytes: Int
    ) -> Data {
        let u = 20 // SHA-1 digest size
        let v = 64 // SHA-1 block size
        let d = [UInt8](repeating: idByte, count: v)

        func pad(_ input: Data) -> [UInt8] {
            guard !input.isEmpty else { return [] }
            let targetLen = v * ((input.count + v - 1) / v)
            var out = [UInt8](repeating: 0, count: targetLen)
            for i in 0..<targetLen {
                out[i] = input[i % input.count]
            }
            return out
        }

        var iBuf = pad(salt) + pad(passwordBMP)
        let blockCount = (desiredBytes + u - 1) / u
        var result = Data(capacity: blockCount * u)

        for blockIndex in 0..<blockCount {
            var a = Array(Insecure.SHA1.hash(data: d + iBuf))
            if iterations > 1 {
                for _ in 1..<iterations {
                    a = Array(Insecure.SHA1.hash(data: a))
                }
            }
            result.append(contentsOf: a)

            if blockIndex + 1 < blockCount {
                var b = [UInt8](repeating: 0, count: v)
                for k in 0..<v { b[k] = a[k % a.count] }
                // For each v-byte chunk of iBuf: I_j = (I_j + B + 1) mod 2^(8*v)
                for chunkStart in stride(from: 0, to: iBuf.count, by: v) {
                    var carry = 1
                    for offset in stride(from: v - 1, through: 0, by: -1) {
                        let sum = Int(iBuf[chunkStart + offset]) + Int(b[offset]) + carry
                        iBuf[chunkStart + offset] = UInt8(sum & 0xFF)
                        carry = sum >> 8
                    }
                }
            }
        }

        return result.prefix(desiredBytes)
    }

    private func makeIdentityInLocalKeychain(
        certificate: SecCertificate,
        certificateDER: Data,
        privateKey: SecKey,
        host: String
    ) throws -> SecIdentity {
        // 1. Ensure the shared leaf private key is present in this process's Keychain
        let addKeyQuery: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecValueRef as String: privateKey,
            kSecAttrApplicationTag as String: Self.leafKeyTag,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let keyStatus = SecItemAdd(addKeyQuery as CFDictionary, nil)
        if keyStatus != errSecSuccess && keyStatus != errSecDuplicateItem {
            throw CertificateError.identityCreationFailed(keyStatus)
        }

        // 2. Replace any previous leaf certificate with the same host label
        let certLabel = "cn.nicemoe.hound.leaf.cert.\(host)"
        let deleteCertQuery: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecAttrLabel as String: certLabel
        ]
        SecItemDelete(deleteCertQuery as CFDictionary)

        let addCertQuery: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecValueRef as String: certificate,
            kSecAttrLabel as String: certLabel,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let certStatus = SecItemAdd(addCertQuery as CFDictionary, nil)
        if certStatus != errSecSuccess && certStatus != errSecDuplicateItem {
            throw CertificateError.identityCreationFailed(certStatus)
        }

        // 3. Query SecIdentity matching the exact certificate DER
        let identityQuery: [String: Any] = [
            kSecClass as String: kSecClassIdentity,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnRef as String: true
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(identityQuery as CFDictionary, &result)
        guard status == errSecSuccess, let identities = result as? [SecIdentity] else {
            throw CertificateError.identityCreationFailed(status)
        }

        for identity in identities {
            var certRef: SecCertificate?
            if SecIdentityCopyCertificate(identity, &certRef) == errSecSuccess,
               let certRef,
               (SecCertificateCopyData(certRef) as Data) == certificateDER {
                return identity
            }
        }

        throw CertificateError.identityCreationFailed(errSecItemNotFound)
    }

    private func cleanupLeafKeychainItems() {
        let keyQuery: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: Self.leafKeyTag
        ]
        SecItemDelete(keyQuery as CFDictionary)
    }

    private func generateRSAPrivateKey(bits: Int) throws -> SecKey {
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: bits
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attrs as CFDictionary, &error) else {
            let msg = error?.takeRetainedValue().localizedDescription ?? "Unknown error"
            throw CertificateError.keyGenerationFailed(msg)
        }
        return key
    }

    private func exportKeyData(_ key: SecKey) -> Data? {
        var error: Unmanaged<CFError>?
        return SecKeyCopyExternalRepresentation(key, &error) as Data?
    }

    private func importRSAPrivateKey(from data: Data) -> SecKey? {
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecAttrKeySizeInBits as String: 2048
        ]
        var error: Unmanaged<CFError>?
        return SecKeyCreateWithData(data as CFData, attrs as CFDictionary, &error)
    }

    private func rsaSignSHA256(_ data: Data, privateKey: SecKey) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            privateKey,
            .rsaSignatureMessagePKCS1v15SHA256,
            data as CFData,
            &error
        ) as Data? else {
            let msg = error?.takeRetainedValue().localizedDescription ?? "Unknown signing error"
            throw CertificateError.signingFailed(msg)
        }
        return signature
    }

    private func randomSerial() -> Data {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        bytes[0] &= 0x7F // guarantee positive non-zero
        if bytes[0] == 0 { bytes[0] = 0x01 }
        return Data(bytes)
    }

    private func sha1(_ data: Data) -> Data {
        Data(Insecure.SHA1.hash(data: data))
    }

    private func parseIPAddressBytes(_ host: String) -> Data? {
        var ipv4 = in_addr()
        if inet_pton(AF_INET, host, &ipv4) == 1 {
            return withUnsafeBytes(of: &ipv4) { Data($0) }
        }
        var ipv6 = in6_addr()
        if inet_pton(AF_INET6, host, &ipv6) == 1 {
            return withUnsafeBytes(of: &ipv6) { Data($0) }
        }
        return nil
    }

    private func writeProtected(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: [.atomic])
        #endif
    }
}

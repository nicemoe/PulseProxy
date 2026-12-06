import Foundation

/// Minimal, RFC 5280 compliant ASN.1 DER encoder for generating X.509 v3 Root CA
/// and per-domain TLS leaf certificates natively on iOS without external libraries.
public enum ASN1DER {
    public static func encodeLength(_ length: Int) -> Data {
        if length < 0x80 {
            return Data([UInt8(length)])
        }
        var len = length
        var bytes: [UInt8] = []
        while len > 0 {
            bytes.insert(UInt8(len & 0xFF), at: 0)
            len >>= 8
        }
        var result = Data([0x80 | UInt8(bytes.count)])
        result.append(contentsOf: bytes)
        return result
    }

    public static func tlv(tag: UInt8, content: Data) -> Data {
        var out = Data([tag])
        out.append(encodeLength(content.count))
        out.append(content)
        return out
    }

    public static func sequence(_ items: [Data]) -> Data {
        var body = Data()
        for item in items { body.append(item) }
        return tlv(tag: 0x30, content: body)
    }

    public static func set(_ items: [Data]) -> Data {
        var body = Data()
        for item in items { body.append(item) }
        return tlv(tag: 0x31, content: body)
    }

    public static func boolean(_ value: Bool) -> Data {
        tlv(tag: 0x01, content: Data([value ? 0xFF : 0x00]))
    }

    public static func integer(_ value: Int) -> Data {
        var v = value
        if v == 0 {
            return tlv(tag: 0x02, content: Data([0x00]))
        }
        var bytes: [UInt8] = []
        while v > 0 {
            bytes.insert(UInt8(v & 0xFF), at: 0)
            v >>= 8
        }
        return positiveInteger(Data(bytes))
    }

    public static func positiveInteger(_ rawBytes: Data) -> Data {
        var bytes = [UInt8](rawBytes)
        while bytes.count > 1 && bytes.first == 0x00 {
            bytes.removeFirst()
        }
        if bytes.isEmpty {
            bytes = [0x00]
        }
        if let first = bytes.first, (first & 0x80) != 0 {
            bytes.insert(0x00, at: 0)
        }
        return tlv(tag: 0x02, content: Data(bytes))
    }

    public static func bitString(_ data: Data, unusedBits: UInt8 = 0) -> Data {
        var content = Data([unusedBits])
        content.append(data)
        return tlv(tag: 0x03, content: content)
    }

    public static func octetString(_ data: Data) -> Data {
        tlv(tag: 0x04, content: data)
    }

    public static func null() -> Data {
        Data([0x05, 0x00])
    }

    public static func oid(_ components: [UInt64]) -> Data {
        precondition(components.count >= 2)
        var bytes: [UInt8] = [UInt8(components[0] * 40 + components[1])]
        for component in components.dropFirst(2) {
            if component == 0 {
                bytes.append(0)
                continue
            }
            var encoded: [UInt8] = []
            var value = component
            while value > 0 {
                encoded.insert(UInt8(value & 0x7F), at: 0)
                value >>= 7
            }
            for i in 0..<(encoded.count - 1) {
                encoded[i] |= 0x80
            }
            bytes.append(contentsOf: encoded)
        }
        return tlv(tag: 0x06, content: Data(bytes))
    }

    public static func utf8String(_ value: String) -> Data {
        tlv(tag: 0x0C, content: Data(value.utf8))
    }

    public static func printableString(_ value: String) -> Data {
        tlv(tag: 0x13, content: Data(value.utf8))
    }

    public static func ia5String(_ value: String) -> Data {
        tlv(tag: 0x16, content: Data(value.utf8))
    }

    /// Context-specific explicit constructed tag: `[tagNumber] EXPLICIT content`
    public static func explicitContext(tagNumber: UInt8, content: Data) -> Data {
        tlv(tag: 0xA0 | tagNumber, content: content)
    }

    /// Context-specific implicit primitive tag: `[tagNumber] IMPLICIT content`
    public static func implicitContext(tagNumber: UInt8, content: Data) -> Data {
        tlv(tag: 0x80 | tagNumber, content: content)
    }

    /// Encodes a Date as UTCTime (< 2050) or GeneralizedTime (>= 2050) per RFC 5280.
    public static func time(_ date: Date) -> Data {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let year = calendar.component(.year, from: date)

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)

        if year < 2050 {
            formatter.dateFormat = "yyMMddHHmmss'Z'"
            return tlv(tag: 0x17, content: Data(formatter.string(from: date).utf8))
        } else {
            formatter.dateFormat = "yyyyMMddHHmmss'Z'"
            return tlv(tag: 0x18, content: Data(formatter.string(from: date).utf8))
        }
    }

    public static func distinguishedName(commonName: String, organization: String? = nil) -> Data {
        var rdns: [Data] = []
        if let org = organization {
            rdns.append(set([
                sequence([oid([2, 5, 4, 10]), utf8String(org)])
            ]))
        }
        rdns.append(set([
            sequence([oid([2, 5, 4, 3]), utf8String(commonName)])
        ]))
        return sequence(rdns)
    }

    public static func algorithmIdentifierRSAWithSHA256() -> Data {
        sequence([oid([1, 2, 840, 113549, 1, 1, 11]), null()])
    }

    public static func subjectPublicKeyInfo(rsaPublicKeyPKCS1: Data) -> Data {
        let algorithm = sequence([oid([1, 2, 840, 113549, 1, 1, 1]), null()])
        return sequence([algorithm, bitString(rsaPublicKeyPKCS1, unusedBits: 0)])
    }

    public static func x509Extension(oid: [UInt64], critical: Bool = false, value: Data) -> Data {
        var parts: [Data] = [Self.oid(oid)]
        if critical {
            parts.append(boolean(true))
        }
        parts.append(octetString(value))
        return sequence(parts)
    }
}

import Compression
import Foundation

/// Native gzip, deflate, and brotli (`br`) decompression using Apple's built-in
/// `Compression` framework (zero C/libz linker configuration needed).
public enum CompressionHelper {
    public static func decompressIfNeeded(_ data: Data, contentEncoding: String?) -> Data {
        guard !data.isEmpty, let encoding = contentEncoding?.lowercased() else {
            return data
        }

        if encoding.contains("br") {
            return decodeStream(data, algorithm: COMPRESSION_BROTLI) ?? data
        }

        if encoding.contains("gzip") {
            guard let rawDeflate = stripGzipWrapper(data) else { return data }
            return decodeStream(rawDeflate, algorithm: COMPRESSION_ZLIB) ?? data
        }

        if encoding.contains("deflate") {
            // Try raw deflate first; if wrapped in RFC 1950 zlib header (2 bytes + 4 byte adler32), strip header.
            if let decoded = decodeStream(data, algorithm: COMPRESSION_ZLIB) {
                return decoded
            }
            if data.count > 6 {
                let stripped = data.subdata(in: 2..<(data.count - 4))
                if let decoded = decodeStream(stripped, algorithm: COMPRESSION_ZLIB) {
                    return decoded
                }
            }
            return data
        }

        return data
    }

    /// Strips the RFC 1952 gzip header and 8-byte trailer to expose the raw RFC 1951 deflate stream.
    private static func stripGzipWrapper(_ data: Data) -> Data? {
        guard data.count >= 18 else { return nil }
        let bytes = [UInt8](data)
        guard bytes[0] == 0x1F, bytes[1] == 0x8B, bytes[2] == 0x08 else { return nil }

        let flg = bytes[3]
        var offset = 10

        // FEXTRA
        if (flg & 0x04) != 0 {
            guard offset + 2 <= bytes.count else { return nil }
            let xlen = Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
            offset += 2 + xlen
        }
        // FNAME (zero-terminated)
        if (flg & 0x08) != 0 {
            while offset < bytes.count && bytes[offset] != 0 { offset += 1 }
            offset += 1
        }
        // FCOMMENT (zero-terminated)
        if (flg & 0x10) != 0 {
            while offset < bytes.count && bytes[offset] != 0 { offset += 1 }
            offset += 1
        }
        // FHCRC
        if (flg & 0x02) != 0 {
            offset += 2
        }

        let endOffset = bytes.count - 8
        guard offset < endOffset else { return nil }
        return data.subdata(in: offset..<endOffset)
    }

    private static func decodeStream(_ input: Data, algorithm: compression_algorithm) -> Data? {
        guard !input.isEmpty else { return nil }

        let streamPtr = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { streamPtr.deallocate() }

        var status = compression_stream_init(streamPtr, COMPRESSION_STREAM_DECODE, algorithm)
        guard status != COMPRESSION_STATUS_ERROR else { return nil }
        defer { compression_stream_destroy(streamPtr) }

        let dstBufferSize = 32_768
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: dstBufferSize)
        defer { dstBuffer.deallocate() }

        let maxOutputBytes = 8 * 1024 * 1024 // 8 MB zip-bomb safety cap
        var output = Data(capacity: min(input.count * 4, 1_048_576))

        return input.withUnsafeBytes { rawInput -> Data? in
            guard let srcBase = rawInput.bindMemory(to: UInt8.self).baseAddress else { return nil }
            streamPtr.pointee.src_ptr = srcBase
            streamPtr.pointee.src_size = input.count

            repeat {
                streamPtr.pointee.dst_ptr = dstBuffer
                streamPtr.pointee.dst_size = dstBufferSize

                status = compression_stream_process(streamPtr, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                switch status {
                case COMPRESSION_STATUS_OK, COMPRESSION_STATUS_END:
                    let written = dstBufferSize - streamPtr.pointee.dst_size
                    if written > 0 {
                        if output.count + written > maxOutputBytes {
                            return nil
                        }
                        output.append(dstBuffer, count: written)
                    }
                default:
                    return nil
                }
            } while status == COMPRESSION_STATUS_OK

            return output
        }
    }
}

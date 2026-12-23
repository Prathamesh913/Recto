import Foundation

/// File identity hashing:
/// - `partialMD5`: KOReader-style partial MD5 used as stable content identity
///   (`content_hash`). Large files sample 1024-byte chunks at offsets
///   `1024 * 4^i` (plus the beginning of the file) instead of reading the
///   entire archive; tiny files hash their full contents.
/// - `sha256`: full streaming SHA-256 stored alongside for integrity.
///
/// Implemented in pure Swift so the same code runs on the Linux test host and
/// inside the iOS app without platform crypto frameworks.
public struct ContentHashResult: Equatable, Sendable {
    public let partialMD5: String
    public let sha256: String

    public init(partialMD5: String, sha256: String) {
        self.partialMD5 = partialMD5
        self.sha256 = sha256
    }
}

public enum ContentHasher {
    public static let partialChunkSize = 1024
    public static let tinyFileThreshold: UInt64 = 64 * 1024
    public static let maxPartialChunks = 32

    public static func hash(fileAt url: URL) throws -> ContentHashResult {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
        let partial = try partialMD5(fileAt: url, fileSize: size)
        let sha = try sha256(fileAt: url)
        return ContentHashResult(partialMD5: partial, sha256: sha)
    }

    public static func partialMD5(fileAt url: URL) throws -> String {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
        return try partialMD5(fileAt: url, fileSize: size)
    }

    public static func sha256(fileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256Hasher()
        while true {
            let chunk = try handle.read(upToCount: 64 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(chunk)
        }
        return hasher.finalize().hexString
    }

    public static func partialMD5(data: Data) -> String {
        var hasher = MD5Hasher()
        hasher.update(data)
        return hasher.finalize().hexString
    }

    public static func sha256(data: Data) -> String {
        var hasher = SHA256Hasher()
        hasher.update(data)
        return hasher.finalize().hexString
    }

    private static func partialMD5(fileAt url: URL, fileSize: UInt64) throws -> String {
        if fileSize <= tinyFileThreshold {
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            return partialMD5(data: data)
        }

        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = MD5Hasher()
        let offsets = sampleOffsets(fileSize: fileSize)
        for offset in offsets {
            try handle.seek(toOffset: offset)
            let chunk = try handle.read(upToCount: partialChunkSize) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(chunk)
        }
        return hasher.finalize().hexString
    }

    /// Offsets sampled for a large file: the beginning, then `1024 * 4^i`.
    public static func sampleOffsets(fileSize: UInt64) -> [UInt64] {
        var offsets: [UInt64] = [0]
        var offset: UInt64 = UInt64(partialChunkSize)
        while offset < fileSize, offsets.count < maxPartialChunks {
            offsets.append(offset)
            let (next, overflow) = offset.multipliedReportingOverflow(by: 4)
            if overflow { break }
            offset = next
        }
        return offsets
    }
}

// MARK: - Hex

extension Sequence where Element == UInt8 {
    var hexString: String {
        let digits = Array("0123456789abcdef".utf8)
        var output = [UInt8]()
        output.reserveCapacity(underestimatedCount * 2)
        for byte in self {
            output.append(digits[Int(byte >> 4)])
            output.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: output, as: UTF8.self)
    }
}

// MARK: - MD5

private struct MD5Hasher {
    private var a: UInt32 = 0x67452301
    private var b: UInt32 = 0xefcdab89
    private var c: UInt32 = 0x98badcfe
    private var d: UInt32 = 0x10325476
    private var buffer: [UInt8] = []
    private var totalBytes: UInt64 = 0

    private static let shifts: [UInt32] = [
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
        5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
        4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
        6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
    ]

    private static let constants: [UInt32] = [
        0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee,
        0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
        0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be,
        0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
        0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa,
        0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
        0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed,
        0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
        0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c,
        0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
        0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05,
        0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
        0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039,
        0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
        0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1,
        0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
    ]

    mutating func update(_ data: Data) {
        totalBytes &+= UInt64(data.count)
        buffer.append(contentsOf: data)
        while buffer.count >= 64 {
            let block = Array(buffer[0..<64])
            buffer.removeFirst(64)
            process(block)
        }
    }

    mutating func finalize() -> [UInt8] {
        let bitLength = totalBytes &* 8
        buffer.append(0x80)
        while buffer.count % 64 != 56 {
            buffer.append(0)
        }
        for i in 0..<8 {
            buffer.append(UInt8((bitLength >> (8 * UInt64(i))) & 0xFF))
        }
        while buffer.count >= 64 {
            let block = Array(buffer[0..<64])
            buffer.removeFirst(64)
            process(block)
        }
        var output = [UInt8]()
        output.reserveCapacity(16)
        for value in [a, b, c, d] {
            output.append(UInt8(value & 0xFF))
            output.append(UInt8((value >> 8) & 0xFF))
            output.append(UInt8((value >> 16) & 0xFF))
            output.append(UInt8((value >> 24) & 0xFF))
        }
        return output
    }

    private mutating func process(_ block: [UInt8]) {
        var message = [UInt32](repeating: 0, count: 16)
        for i in 0..<16 {
            let j = i * 4
            message[i] = UInt32(block[j])
                | (UInt32(block[j + 1]) << 8)
                | (UInt32(block[j + 2]) << 16)
                | (UInt32(block[j + 3]) << 24)
        }

        var aa = a
        var bb = b
        var cc = c
        var dd = d

        for i in 0..<64 {
            let f: UInt32
            let g: Int
            switch i {
            case 0..<16:
                f = (bb & cc) | (~bb & dd)
                g = i
            case 16..<32:
                f = (dd & bb) | (~dd & cc)
                g = (5 * i + 1) % 16
            case 32..<48:
                f = bb ^ cc ^ dd
                g = (3 * i + 5) % 16
            default:
                f = cc ^ (bb | ~dd)
                g = (7 * i) % 16
            }
            let rotated = rotateLeft(aa &+ f &+ Self.constants[i] &+ message[g], by: Self.shifts[i])
            aa = dd
            dd = cc
            cc = bb
            bb = bb &+ rotated
        }

        a = a &+ aa
        b = b &+ bb
        c = c &+ cc
        d = d &+ dd
    }

    private func rotateLeft(_ value: UInt32, by count: UInt32) -> UInt32 {
        (value << count) | (value >> (32 - count))
    }
}

// MARK: - SHA-256

private struct SHA256Hasher {
    private var state: [UInt32] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    ]
    private var buffer: [UInt8] = []
    private var totalBytes: UInt64 = 0

    private static let constants: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    mutating func update(_ data: Data) {
        totalBytes &+= UInt64(data.count)
        buffer.append(contentsOf: data)
        while buffer.count >= 64 {
            let block = Array(buffer[0..<64])
            buffer.removeFirst(64)
            process(block)
        }
    }

    mutating func finalize() -> [UInt8] {
        let bitLength = totalBytes &* 8
        buffer.append(0x80)
        while buffer.count % 64 != 56 {
            buffer.append(0)
        }
        for i in stride(from: 7, through: 0, by: -1) {
            buffer.append(UInt8((bitLength >> (8 * UInt64(i))) & 0xFF))
        }
        while buffer.count >= 64 {
            let block = Array(buffer[0..<64])
            buffer.removeFirst(64)
            process(block)
        }
        var output = [UInt8]()
        output.reserveCapacity(32)
        for word in state {
            output.append(UInt8((word >> 24) & 0xFF))
            output.append(UInt8((word >> 16) & 0xFF))
            output.append(UInt8((word >> 8) & 0xFF))
            output.append(UInt8(word & 0xFF))
        }
        return output
    }

    private mutating func process(_ block: [UInt8]) {
        var w = [UInt32](repeating: 0, count: 64)
        for i in 0..<16 {
            let j = i * 4
            w[i] = (UInt32(block[j]) << 24)
                | (UInt32(block[j + 1]) << 16)
                | (UInt32(block[j + 2]) << 8)
                | UInt32(block[j + 3])
        }
        for i in 16..<64 {
            let s0 = rotateRight(w[i - 15], 7) ^ rotateRight(w[i - 15], 18) ^ (w[i - 15] >> 3)
            let s1 = rotateRight(w[i - 2], 17) ^ rotateRight(w[i - 2], 19) ^ (w[i - 2] >> 10)
            w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
        }

        var a = state[0]
        var b = state[1]
        var c = state[2]
        var d = state[3]
        var e = state[4]
        var f = state[5]
        var g = state[6]
        var h = state[7]

        for i in 0..<64 {
            let s1 = rotateRight(e, 6) ^ rotateRight(e, 11) ^ rotateRight(e, 25)
            let ch = (e & f) ^ (~e & g)
            let temp1 = h &+ s1 &+ ch &+ Self.constants[i] &+ w[i]
            let s0 = rotateRight(a, 2) ^ rotateRight(a, 13) ^ rotateRight(a, 22)
            let maj = (a & b) ^ (a & c) ^ (b & c)
            let temp2 = s0 &+ maj

            h = g
            g = f
            f = e
            e = d &+ temp1
            d = c
            c = b
            b = a
            a = temp1 &+ temp2
        }

        state[0] = state[0] &+ a
        state[1] = state[1] &+ b
        state[2] = state[2] &+ c
        state[3] = state[3] &+ d
        state[4] = state[4] &+ e
        state[5] = state[5] &+ f
        state[6] = state[6] &+ g
        state[7] = state[7] &+ h
    }

    private func rotateRight(_ value: UInt32, _ count: UInt32) -> UInt32 {
        (value >> count) | (value << (32 - count))
    }
}

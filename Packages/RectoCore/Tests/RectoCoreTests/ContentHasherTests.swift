import Foundation
import Testing
@testable import RectoCore

@Suite("Content hashing")
struct ContentHasherTests {
    @Test("MD5 and SHA-256 match standard vectors")
    func standardVectors() {
        #expect(ContentHasher.partialMD5(data: Data()) == "d41d8cd98f00b204e9800998ecf8427e")
        #expect(ContentHasher.partialMD5(data: Data("abc".utf8)) == "900150983cd24fb0d6963f7d28e17f72")
        #expect(ContentHasher.partialMD5(data: Data("The quick brown fox jumps over the lazy dog".utf8)) == "9e107d9d372bb6826bd81d3542a419d6")
        #expect(ContentHasher.sha256(data: Data()) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        #expect(ContentHasher.sha256(data: Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test("Large file hashing is deterministic, rename-stable and sample-based")
    func largeFileIdentity() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("recto-hash-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        var bytes = Data(count: 200_000)
        for index in bytes.indices {
            bytes[index] = UInt8((index * 31 + 7) & 0xFF)
        }
        let first = directory.appendingPathComponent("one.epub")
        let renamed = directory.appendingPathComponent("renamed-copy.epub")
        try bytes.write(to: first)
        try bytes.write(to: renamed)

        let hashA = try ContentHasher.hash(fileAt: first)
        let hashB = try ContentHasher.hash(fileAt: renamed)
        #expect(hashA == hashB)
        #expect(hashA.partialMD5.count == 32)
        #expect(hashA.sha256.count == 64)

        // Modifying bytes far away from every sampled chunk leaves partial MD5
        // stable while SHA-256 changes.
        var mutated = bytes
        mutated[120_000] = mutated[120_000] &+ 1
        let mutatedURL = directory.appendingPathComponent("mutated.epub")
        try mutated.write(to: mutatedURL)
        let mutatedHash = try ContentHasher.hash(fileAt: mutatedURL)
        #expect(mutatedHash.partialMD5 == hashA.partialMD5)
        #expect(mutatedHash.sha256 != hashA.sha256)
    }

    @Test("Sample offsets follow powers of four and include the start")
    func sampleOffsets() {
        let offsets = ContentHasher.sampleOffsets(fileSize: 10_000_000)
        #expect(offsets.first == 0)
        #expect(offsets.dropFirst().prefix(5) == [1024, 4096, 16384, 65536, 262144])
        #expect(offsets.count < ContentHasher.maxPartialChunks + 1)
    }

    @Test("Tiny file falls back to full MD5")
    func tinyFallback() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("recto-tiny-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let data = Data("tiny epub placeholder".utf8)
        let url = directory.appendingPathComponent("tiny.epub")
        try data.write(to: url)
        #expect(try ContentHasher.partialMD5(fileAt: url) == ContentHasher.partialMD5(data: data))
    }
}

// Part of westernwand's Paintbrush.
// SPDX-License-Identifier: GPL-3.0-or-later

import Compression
import Foundation

/// The small part of the Zip format that OpenRaster needs: files up to 4 GB,
/// stored or deflated, without encryption.
struct ZipArchive {
    private struct Entry {
        var method: UInt16
        var isEncrypted: Bool
        var checksum: UInt32
        var compressedSize: Int
        var size: Int
        var headerOffset: Int
    }

    private let data: Data
    private var entries: [String: Entry] = [:]

    // MARK: Reading

    init(_ data: Data) throws {
        // Start indices at zero, even if this is a slice.
        self.data = data.startIndex == 0 ? data : Data(data)
        let end = try Self.findEnd(self.data)
        let count = Int(try self.data.uint16(at: end + 10))
        var offset = Int(try self.data.uint32(at: end + 16))
        for _ in 0..<count {
            guard try self.data.uint32(at: offset) == 0x0201_4b50 else { throw Self.damaged }
            let nameLength = Int(try self.data.uint16(at: offset + 28))
            let extraLength = Int(try self.data.uint16(at: offset + 30))
            let commentLength = Int(try self.data.uint16(at: offset + 32))
            let name = String(decoding: try self.data.bytes(at: offset + 46, count: nameLength), as: UTF8.self)
            entries[name] = Entry(
                method: try self.data.uint16(at: offset + 10),
                isEncrypted: try self.data.uint16(at: offset + 8) & 1 != 0,
                checksum: try self.data.uint32(at: offset + 16),
                compressedSize: Int(try self.data.uint32(at: offset + 20)),
                size: Int(try self.data.uint32(at: offset + 24)),
                headerOffset: Int(try self.data.uint32(at: offset + 42)))
            offset += 46 + nameLength + extraLength + commentLength
        }
    }

    /// A file's contents, or nil if there is no file with that name.
    func contents(of name: String) throws -> Data? {
        guard let entry = entries[name] else { return nil }
        let header = entry.headerOffset
        guard try data.uint32(at: header) == 0x0403_4b50, !entry.isEncrypted else { throw Self.damaged }
        let start = header + 30 + Int(try data.uint16(at: header + 26)) + Int(try data.uint16(at: header + 28))
        let compressed = try data.bytes(at: start, count: entry.compressedSize)

        let result: Data
        switch entry.method {
        case 0:
            result = Data(compressed)
        case 8:
            // Deflate can't shrink data by more than about 1032 to 1, so a bigger claim
            // is false. Checking first avoids reserving a huge amount of memory for it.
            guard entry.size <= compressed.count * 1032 + 1024 else { throw Self.damaged }
            result = try Self.inflate(compressed, size: entry.size)
        default:
            throw Self.damaged
        }
        guard result.count == entry.size, Self.checksum(result) == entry.checksum else { throw Self.damaged }
        return result
    }

    private static let damaged = FileError.damaged("the archive")

    /// Finds the record at the end of the file, which may be followed by a comment.
    private static func findEnd(_ data: Data) throws -> Int {
        var offset = data.count - 22
        let earliest = max(0, offset - 0xffff)
        while offset >= earliest {
            if try data.uint32(at: offset) == 0x0605_4b50 { return offset }
            offset -= 1
        }
        throw FileError.wrongFormat
    }

    private static func inflate(_ compressed: Data, size: Int) throws -> Data {
        if size == 0 { return Data() }
        var result = Data(count: size)
        let written = result.withUnsafeMutableBytes { output in
            compressed.withUnsafeBytes { input -> Int in
                guard let source = input.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(
                    output.bindMemory(to: UInt8.self).baseAddress!, size, source, input.count, nil,
                    COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw damaged }
        return result
    }

    // MARK: Writing

    /// Makes an archive without compressing, which PNG files wouldn't gain from.
    static func make(_ files: [(name: String, contents: Data)]) throws -> Data {
        var archive = Data(), directory = Data()
        for (name, contents) in files {
            guard archive.count + contents.count < 0xffff_0000 else { throw FileError.tooLarge }
            let nameBytes = Data(name.utf8)
            var shared = Data()
            shared.append(uint16: 20)  // Version needed: 2.0
            shared.append(uint16: 1 << 11)  // The name is UTF-8
            shared.append(uint16: 0)  // Stored
            shared.append(uint16: 0)  // Midnight
            shared.append(uint16: 0x21)  // 1 January 1980, so that equal images give equal files
            shared.append(uint32: checksum(contents))
            shared.append(uint32: UInt32(contents.count))
            shared.append(uint32: UInt32(contents.count))
            shared.append(uint16: UInt16(nameBytes.count))
            shared.append(uint16: 0)  // No extra field

            directory.append(uint32: 0x0201_4b50)
            directory.append(uint16: 20)
            directory.append(shared)
            directory.append(Data(count: 10))  // No comment or attributes
            directory.append(uint32: UInt32(archive.count))
            directory.append(nameBytes)

            archive.append(uint32: 0x0403_4b50)
            archive.append(shared)
            archive.append(nameBytes)
            archive.append(contents)
        }
        let directoryOffset = UInt32(archive.count)
        archive.append(directory)
        archive.append(uint32: 0x0605_4b50)
        archive.append(uint32: 0)
        archive.append(uint16: UInt16(files.count))
        archive.append(uint16: UInt16(files.count))
        archive.append(uint32: UInt32(directory.count))
        archive.append(uint32: directoryOffset)
        archive.append(uint16: 0)
        return archive
    }

    /// The CRC-32 that Zip uses.
    static func checksum(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { bytes in
            ~bytes.reduce(~UInt32(0)) { crc, byte in
                (crc >> 8) ^ checksumTable[Int(UInt8(truncatingIfNeeded: crc) ^ byte)]
            }
        }
    }

    private static let checksumTable: [UInt32] = (0..<256).map { i in
        (0..<8).reduce(UInt32(i)) { crc, _ in crc & 1 == 1 ? (crc >> 1) ^ 0xedb8_8320 : crc >> 1 }
    }
}

extension Data {
    /// Bytes from a file that may be damaged, so every read is checked.
    fileprivate func bytes(at offset: Int, count: Int) throws -> Data {
        guard offset >= 0, count >= 0, offset <= self.count - count else {
            throw FileError.damaged("the archive")
        }
        return self[offset..<(offset + count)]
    }

    fileprivate func uint16(at offset: Int) throws -> UInt16 {
        try bytes(at: offset, count: 2).reversed().reduce(0) { $0 << 8 | UInt16($1) }
    }

    fileprivate func uint32(at offset: Int) throws -> UInt32 {
        try bytes(at: offset, count: 4).reversed().reduce(0) { $0 << 8 | UInt32($1) }
    }

    fileprivate mutating func append(uint16 value: UInt16) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }

    fileprivate mutating func append(uint32 value: UInt32) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}

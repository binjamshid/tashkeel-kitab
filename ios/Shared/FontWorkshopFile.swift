import Compression
import CryptoKit
import Foundation

enum WorkshopError: Error {
    case invalid, limit, format, cloud, read, permission, layout, duplicate, variable, outlines
    case missing([Int]), name, rules, verification, write
}

// All reads are relative to an owned, zero-based table. Keep offsets as 64-bit
// Int until serialization. Never truncate an overflowing OpenType offset.
extension Data {
    func wkByte(_ index: Int) throws -> Int {
        guard index >= 0, index < count else { throw WorkshopError.invalid }
        return Int(self[startIndex + index])
    }

    func wk16(_ at: Int) throws -> Int {
        try (wkByte(at) << 8) | wkByte(at + 1)
    }

    func wk32(_ at: Int) throws -> Int {
        try (wk16(at) << 16) | wk16(at + 2)
    }

    func wkPart(_ start: Int, _ length: Int) throws -> Data {
        guard start >= 0, length >= 0, start <= count - length else { throw WorkshopError.invalid }
        return subdata(in: startIndex + start..<startIndex + start + length)
    }

    func wkTag(_ at: Int) throws -> String {
        let data = try wkPart(at, 4)
        guard data.allSatisfy({ (32...126).contains($0) }) else { throw WorkshopError.invalid }
        return String(decoding: data, as: UTF8.self)
    }

    mutating func wkSet(_ at: Int, _ value: Int, bytes: Int = 2) throws {
        guard value >= 0, value < 1 << (8 * bytes), at >= 0, at <= count - bytes else {
            throw WorkshopError.limit
        }
        for i in 0..<bytes {
            self[startIndex + at + i] = UInt8(truncatingIfNeeded: value >> (8 * (bytes - i - 1)))
        }
    }

    mutating func wkAdd(_ value: Int, bytes: Int = 2) throws {
        let start = count
        append(Data(count: bytes))
        try wkSet(start, value, bytes: bytes)
    }

    mutating func wkWords(_ values: [Int]) throws {
        for value in values { try wkAdd(value) }
    }

    var wkHash: String {
        SHA256.hash(data: self).map { String(format: "%02x", $0) }.joined()
    }

    var wkSum: Int {
        withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            var sum: UInt32 = 0
            var i = 0
            while i + 4 <= raw.count {
                sum &+= UInt32(bigEndian: raw.loadUnaligned(fromByteOffset: i, as: UInt32.self))
                i += 4
            }
            while i < raw.count {
                sum &+= UInt32(raw[i]) << (24 - 8 * (i % 4))
                i += 1
            }
            return Int(sum)
        }
    }

    func wkCodec(_ algorithm: compression_algorithm, size: Int, encode: Bool = false) throws -> Data {
        guard size > 0, size <= WorkshopFile.maxExpanded, !isEmpty else { throw WorkshopError.limit }
        var result = Data(count: size + 1)
        let length = result.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) in
            withUnsafeBytes { (source: UnsafeRawBufferPointer) in
                let dst = out.bindMemory(to: UInt8.self).baseAddress!
                let src = source.bindMemory(to: UInt8.self).baseAddress!
                return encode
                    ? compression_encode_buffer(dst, out.count, src, source.count, nil, algorithm)
                    : compression_decode_buffer(dst, out.count, src, source.count, nil, algorithm)
            }
        }
        guard length > 0, encode ? length <= size : length == size else { throw WorkshopError.invalid }
        result.count = length
        return result
    }
}

struct WorkshopReader {
    let data: Data
    var cursor = 0

    mutating func number(_ width: Int = 2) throws -> Int {
        var value = 0
        for _ in 0..<width {
            value = try value * 256 + data.wkByte(cursor)
            cursor += 1
        }
        return value
    }

    mutating func take(_ size: Int) throws -> Data {
        defer { cursor += size }
        return try data.wkPart(cursor, size)
    }

    mutating func vector() throws -> [Int] {
        let count = try number()
        var values = [Int]()
        for _ in 0..<count { values.append(try number()) }
        return values
    }
}

struct WorkshopFile {
    static let maxFile = 24 * 1024 * 1024
    static let maxExpanded = 48 * 1024 * 1024
    static let otto = 0x4f54544f
    let flavor: Int
    var tables: [String: Data]

    func table(_ tag: String) throws -> Data {
        guard let data = tables[tag] else { throw WorkshopError.layout }
        return data
    }

    static func offsets(_ data: Data) throws -> [Int] {
        guard data.count <= maxFile else { throw WorkshopError.limit }
        guard try data.wk32(0) == 0x74746366 else { return [0] }
        let count = try data.wk32(8)
        guard (1...32).contains(count) else { throw WorkshopError.limit }
        let offsets = try (0..<count).map { try data.wk32(12 + 4 * $0) }
        guard offsets.allSatisfy({ $0 >= 12 + count * 4 && $0 <= data.count - 12 }) else {
            throw WorkshopError.invalid
        }
        return offsets
    }

    static func read(_ data: Data, at offset: Int = 0) throws -> Self {
        guard data.count <= maxExpanded else { throw WorkshopError.limit }
        let magic = try data.wk32(offset)
        if magic == 0x774f4632 && offset == 0 { return try readWeb(data) }
        let woff = magic == 0x774f4646 && offset == 0
        let flavor = woff ? try data.wk32(4) : magic
        guard [0x10000, otto, 0x74727565].contains(flavor) else { throw WorkshopError.format }
        if woff {
            guard try data.wk32(8) == data.count, try data.wk32(16) <= maxExpanded else {
                throw WorkshopError.invalid
            }
        }
        let count = try data.wk16(offset + (woff ? 12 : 4))
        guard (1...128).contains(count) else { throw WorkshopError.limit }
        let directory = offset + (woff ? 44 : 12), stride = woff ? 20 : 16
        var ranges = [Range<Int>]()
        var tables = [String: Data]()
        var total = 0
        for i in 0..<count {
            try Task.checkCancellation()
            let record = directory + i * stride
            let tag = try data.wkTag(record)
            let start = try data.wk32(record + (woff ? 4 : 8))
            let length = try data.wk32(record + 12)
            let stored = woff ? try data.wk32(record + 8) : length
            total += length
            guard total <= maxExpanded else { throw WorkshopError.limit }
            let range = start..<(start + stored)
            guard tables[tag] == nil, stored <= length, start % 4 == 0,
                !range.overlaps(offset..<(directory + count * stride)),
                ranges.allSatisfy({ !$0.overlaps(range) })
            else { throw WorkshopError.invalid }
            ranges.append(range)
            var bytes = try data.wkPart(start, stored)
            if stored < length {
                guard try bytes.wk16(0) % 31 == 0, try bytes.wkByte(0) & 15 == 8,
                    try bytes.wkByte(1) & 32 == 0
                else { throw WorkshopError.invalid }
                let expected = try bytes.wk32(stored - 4)
                bytes = try bytes.wkPart(2, stored - 6).wkCodec(COMPRESSION_ZLIB, size: length)
                var a = 1, b = 0
                for byte in bytes { a = (a + Int(byte)) % 65521; b = (b + a) % 65521 }
                guard b * 65536 + a == expected else { throw WorkshopError.invalid }
            }
            // TTC head adjustments are per collection. The directory checksum
            // always treats this field as zero, including in a standalone face.
            var checked = bytes
            if tag == "head" { try checked.wkSet(8, 0, bytes: 4) }
            guard try data.wk32(record + (woff ? 16 : 4)) == checked.wkSum else {
                throw WorkshopError.invalid
            }
            tables[tag] = bytes
        }
        return Self(flavor: flavor, tables: tables)
    }

    func sfnt() throws -> Data {
        let tags = tables.keys.sorted()
        guard (1...128).contains(tags.count), tags.contains("head") else { throw WorkshopError.invalid }
        let power = Int.bitWidth - tags.count.leadingZeroBitCount - 1
        let search = 16 << power
        var data = Data()
        try data.wkAdd(flavor, bytes: 4)
        try data.wkWords([tags.count, search, power, tags.count * 16 - search])
        data.append(Data(count: 16 * tags.count))
        var head = 0
        for (i, tag) in tags.enumerated() {
            var bytes = try table(tag)
            if tag == "head" {
                head = data.count
                try bytes.wkSet(8, 0, bytes: 4)
            }
            guard data.count + bytes.count <= Self.maxExpanded else { throw WorkshopError.limit }
            let record = 12 + 16 * i
            data.replaceSubrange(record..<record + 4, with: tag.utf8)
            try data.wkSet(record + 4, bytes.wkSum, bytes: 4)
            try data.wkSet(record + 8, data.count, bytes: 4)
            try data.wkSet(record + 12, bytes.count, bytes: 4)
            data.append(bytes)
            data.append(Data(count: (4 - data.count % 4) % 4))
        }
        try data.wkSet(head + 8, (0xb1b0afba - data.wkSum) & 0xffffffff, bytes: 4)
        return data
    }
}

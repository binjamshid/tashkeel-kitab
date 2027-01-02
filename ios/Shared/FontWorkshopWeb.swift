import Foundation
import Compression

private extension WorkshopReader {
    mutating func base128() throws -> Int {
        var value = 0
        for i in 0..<5 {
            let byte = try number(1)
            guard i > 0 || byte != 128, value <= 0x1ffffff else { throw WorkshopError.invalid }
            value = value * 128 + byte % 128
            if byte < 128 { return value }
        }
        throw WorkshopError.invalid
    }

    mutating func short255() throws -> Int {
        let code = try number(1)
        switch code {
        case 253: return try number()
        case 254: return try 506 + number(1)
        case 255: return try 253 + number(1)
        default: return code
        }
    }

    mutating func point(_ code: Int) throws -> (Int, Int) {
        let x: Int, y: Int
        switch code {
        case 0..<10:
            return (0, try (code / 2 * 256 + number(1)) * (code % 2 == 1 ? 1 : -1))
        case 10..<20:
            return (try ((code - 10) / 2 * 256 + number(1)) * (code % 2 == 1 ? 1 : -1), 0)
        case 20..<84:
            let byte = try number(1), group = (code - 20) / 4
            x = 1 + 16 * (group / 4) + byte / 16
            y = 1 + 16 * (group % 4) + byte % 16
        case 84..<120:
            let group = (code - 84) / 4
            x = try 1 + 256 * (group / 3) + number(1)
            y = try 1 + 256 * (group % 3) + number(1)
        case 120..<124:
            let pair = try number(3)
            x = pair >> 12
            y = pair & 4095
        default:
            x = try number()
            y = try number()
        }
        return (code & 1 == 1 ? x : -x, code & 2 == 2 ? y : -y)
    }
}

extension WorkshopFile {
    private static let webTags = [
        "cmap", "head", "hhea", "hmtx", "maxp", "name", "OS/2", "post", "cvt ", "fpgm",
        "glyf", "loca", "prep", "CFF ", "VORG", "EBDT", "EBLC", "gasp", "hdmx", "kern",
        "LTSH", "PCLT", "VDMX", "vhea", "vmtx", "BASE", "GDEF", "GPOS", "GSUB", "EBSC",
        "JSTF", "MATH", "CBDT", "CBLC", "COLR", "CPAL", "SVG ", "sbix", "acnt", "avar",
        "bdat", "bloc", "bsln", "cvar", "fdsc", "feat", "fmtx", "fvar", "gvar", "hsty",
        "just", "lcar", "mort", "morx", "opbd", "prop", "trak", "Zapf", "Silf", "Glat",
        "Gloc", "Feat", "Sill",
    ]

    // Emit the WOFF2 null transform. Both wrappers have identical SFNT tables.
    func web() throws -> Data {
        let plain = try sfnt()
        var directory = Data(), raw = Data()
        var tags = tables.keys.sorted()
        if let i = tags.firstIndex(of: "glyf"), let j = tags.firstIndex(of: "loca") {
            tags.remove(at: j)
            tags.insert("loca", at: i + 1)
        }
        for tag in tags {
            let index = Self.webTags.firstIndex(of: tag) ?? 63
            directory.append(UInt8(index | (tag == "glyf" || tag == "loca" ? 192 : 0)))
            if index == 63 { directory.append(contentsOf: tag.utf8) }
            let bytes = try table(tag)
            var length = bytes.count
            var digits = [UInt8(length & 127)]
            length >>= 7
            while length > 0 {
                digits.append(UInt8(128 | (length & 127)))
                length >>= 7
            }
            directory.append(contentsOf: digits.reversed())
            raw.append(bytes)
        }
        let capacity = min(Self.maxExpanded, raw.count + raw.count / 8 + 4096)
        let body = try raw.wkCodec(COMPRESSION_BROTLI, size: capacity, encode: true)
        var data = Data(count: 48)
        try data.wkSet(0, 0x774f4632, bytes: 4)
        try data.wkSet(4, flavor, bytes: 4)
        try data.wkSet(8, 48 + directory.count + body.count, bytes: 4)
        try data.wkSet(12, tags.count)
        try data.wkSet(16, plain.count, bytes: 4)
        try data.wkSet(20, body.count, bytes: 4)
        try data.wkSet(24, 1)
        data.append(directory)
        data.append(body)
        return data
    }

    static func readWeb(_ data: Data) throws -> Self {
        let flavor = try data.wk32(4), count = try data.wk16(12)
        guard [0x10000, otto].contains(flavor) else { throw WorkshopError.format }
        guard try data.wk32(8) == data.count, (1...128).contains(count),
            try data.wk32(16) <= maxExpanded
        else { throw WorkshopError.limit }
        var directory = WorkshopReader(data: data, cursor: 48)
        var entries = [(String, Int)](), transformed = Set<String>(), total = 0, expanded = 0
        for _ in 0..<count {
            let flags = try directory.number(1), index = flags & 63, version = flags >> 6
            let tag = index < 63 ? webTags[index] : try directory.take(4).wkTag(0)
            var length = try directory.base128()
            expanded += length
            let outline = tag == "glyf" || tag == "loca"
            if version != (outline ? 3 : 0) {
                guard (outline && version == 0) || (tag == "hmtx" && version == 1) else {
                    throw WorkshopError.format
                }
                transformed.insert(tag)
                length = try directory.base128()
                if tag == "loca", length != 0 { throw WorkshopError.invalid }
            }
            total += length
            entries.append((tag, length))
        }
        guard total <= maxExpanded, expanded <= maxExpanded else { throw WorkshopError.limit }
        let packed = try directory.take(data.wk32(20))
        var payload = WorkshopReader(data: try packed.wkCodec(COMPRESSION_BROTLI, size: total))
        var file = Self(flavor: flavor, tables: [:])
        for (tag, size) in entries {
            guard file.tables[tag] == nil else { throw WorkshopError.invalid }
            file.tables[tag] = try payload.take(size)
        }
        guard transformed.contains("glyf") == transformed.contains("loca") else { throw WorkshopError.invalid }
        if transformed.contains("glyf") { try file.expandGlyphs() }
        if transformed.contains("hmtx") { try file.expandMetrics() }
        return file
    }

    private mutating func expandMetrics() throws {
        var reader = WorkshopReader(data: try table("hmtx"))
        let flags = try reader.number(1), n = try table("maxp").wk16(4), m = try table("hhea").wk16(34)
        guard (1...3).contains(flags), m > 0, m <= n else { throw WorkshopError.invalid }
        let widths = try reader.take(m * 2), glyf = try table("glyf"), loca = try table("loca")
        let short = try table("head").wk16(50) == 0
        func location(_ i: Int) throws -> Int { try short ? loca.wk16(2 * i) * 2 : loca.wk32(4 * i) }
        var metrics = Data()
        for i in 0..<n {
            if i < m { try metrics.wkAdd(widths.wk16(2 * i)) }
            if flags & (i < m ? 1 : 2) != 0 {
                let start = try location(i)
                try metrics.wkAdd(start == (try location(i + 1)) ? 0 : glyf.wk16(start + 2))
            } else {
                try metrics.wkAdd(reader.number())
            }
        }
        guard reader.cursor == reader.data.count else { throw WorkshopError.invalid }
        tables["hmtx"] = metrics
    }

    private mutating func expandGlyphs() throws {
        let bytes = try table("glyf"), n = try bytes.wk16(4), options = try bytes.wk16(2)
        guard try bytes.wk16(0) == 0, options <= 1, try table("maxp").wk16(4) == n else {
            throw WorkshopError.invalid
        }
        var reader = WorkshopReader(data: bytes, cursor: 36)
        func stream(_ i: Int) throws -> WorkshopReader {
            try WorkshopReader(data: reader.take(bytes.wk32(8 + 4 * i)))
        }
        var contours = try stream(0), lengths = try stream(1), flags = try stream(2), points = try stream(3)
        var components = try stream(4), boxes = try stream(5), instructions = try stream(6)
        let bitmap = try boxes.take(((n + 31) / 32) * 4)
        let overlap = try reader.take(options == 1 ? (n + 7) / 8 : 0)
        guard reader.cursor == bytes.count else { throw WorkshopError.invalid }
        var glyf = Data(), loca = Data()
        for i in 0..<n {
            try Task.checkCancellation()
            try loca.wkAdd(glyf.count, bytes: 4)
            let count = try contours.number()
            if count == 0 { continue }
            let mask = 128 >> (i % 8)
            let hasBox = try bitmap.wkByte(i / 8) & mask != 0
            let start = glyf.count
            try glyf.wkAdd(count)
            if hasBox { glyf.append(try boxes.take(8)) } else { glyf.append(Data(count: 8)) }
            var hasInstructions = true
            var pointFlags = Data(), xs = Data(), ys = Data()
            if count == 65535 {
                guard hasBox else { throw WorkshopError.invalid }
                hasInstructions = false
                var more = true, componentCount = 0
                while more {
                    let bits = try components.number(), glyph = try components.number()
                    componentCount += 1
                    guard glyph < n, glyph != i, componentCount <= 256 else { throw WorkshopError.invalid }
                    try glyf.wkWords([bits, glyph])
                    let args = bits & 1 == 1 ? 4 : 2
                    let transform = bits & 8 != 0 ? 2 : bits & 64 != 0 ? 4 : bits & 128 != 0 ? 8 : 0
                    glyf.append(try components.take(args + transform))
                    more = bits & 32 != 0
                    if bits & 256 != 0 { hasInstructions = true }
                }
            } else {
                guard count <= 32767 else { throw WorkshopError.invalid }
                var number = 0
                for _ in 0..<count {
                    let length = try lengths.short255()
                    guard length > 0 else { throw WorkshopError.invalid }
                    number += length
                    try glyf.wkAdd(number - 1)
                }
                var x = 0, y = 0, minX = 32767, maxX = -32768, minY = 32767, maxY = -32768
                for j in 0..<number {
                    let flag = try flags.number(1)
                    let (dx, dy) = try points.point(flag & 127)
                    x += dx
                    y += dy
                    guard Int16(exactly: dx) != nil, Int16(exactly: dy) != nil,
                        Int16(exactly: x) != nil, Int16(exactly: y) != nil
                    else { throw WorkshopError.invalid }
                    minX = min(x, minX); minY = min(y, minY)
                    maxX = max(x, maxX); maxY = max(y, maxY)
                    var bits: UInt8 = flag < 128 ? 1 : 0
                    if j == 0, options == 1, try overlap.wkByte(i / 8) & mask != 0 { bits |= 64 }
                    pointFlags.append(bits)
                    try xs.wkAdd(dx & 65535)
                    try ys.wkAdd(dy & 65535)
                }
                if !hasBox {
                    for (k, value) in [minX, minY, maxX, maxY].enumerated() {
                        try glyf.wkSet(start + 2 + 2 * k, value & 65535)
                    }
                }
            }
            if hasInstructions {
                let size = try points.short255()
                try glyf.wkAdd(size)
                glyf.append(try instructions.take(size))
            }
            glyf.append(pointFlags)
            glyf.append(xs)
            glyf.append(ys)
            if glyf.count % 2 == 1 { glyf.append(0) }
            guard glyf.count <= Self.maxExpanded else { throw WorkshopError.limit }
        }
        for r in [contours, lengths, flags, points, components, boxes, instructions] {
            guard r.cursor == r.data.count else { throw WorkshopError.invalid }
        }
        try loca.wkAdd(glyf.count, bytes: 4)
        tables["glyf"] = glyf
        tables["loca"] = loca
        try tables["head"]?.wkSet(50, 1)
    }
}

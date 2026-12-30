import CoreText
import Foundation
import Compression

struct WorkshopLookup {
    let kind: Int
    let flags: Int
    let parts: [Data]
}

struct WorkshopRules {
    let active: [Int]
    let extra: Int
    let marks: [Int]
    let lookups: [WorkshopLookup]

    static func load() throws -> Data {
        guard let url = Bundle.main.url(forResource: "WorkshopRules", withExtension: "br"),
            let packed = try? Data(contentsOf: url),
            let raw = try? packed.wkCodec(COMPRESSION_BROTLI, size: FontWorkshopPin.length),
            raw.wkHash == FontWorkshopPin.sha256
        else { throw WorkshopError.rules }
        return raw
    }

    init(font: CTFont, data: Data) throws {
        guard data.wkHash == FontWorkshopPin.sha256 else { throw WorkshopError.rules }
        var reader = WorkshopReader(data: data)
        guard try reader.number(4) == 0x544b5031 else { throw WorkshopError.rules }
        let codes = try reader.vector()
        let glyphCount = CTFontGetGlyphCount(font)
        var symbols = [Int](), missing = [Int](), markIDs = [Int]()
        for code in codes {
            var unit = UInt16(code)
            var glyph: CGGlyph = 0
            if !CTFontGetGlyphsForCharacters(font, &unit, &glyph, 1) || glyph == 0 {
                if code == 160, let space = symbols.first { glyph = CGGlyph(space) } else { missing.append(code) }
            }
            symbols.append(Int(glyph))
            if code >= 0x064b { markIDs.append(Int(glyph)) }
        }
        guard missing.isEmpty else { throw WorkshopError.missing(missing) }
        let extra = try reader.number()
        guard glyphCount + extra <= 65535 else { throw WorkshopError.limit }
        symbols += Array(glyphCount..<(glyphCount + extra))
        self.extra = extra
        marks = markIDs
        active = try reader.vector()
        let count = try reader.number()
        var lookups = [WorkshopLookup]()
        for _ in 0..<count {
            let kind = try reader.number(), flags = try reader.number(), n = try reader.number()
            var parts = [Data]()
            for _ in 0..<n {
                try Task.checkCancellation()
                parts.append(try Self.part(kind, &reader, symbols))
            }
            lookups.append(WorkshopLookup(kind: kind, flags: flags, parts: parts))
        }
        guard reader.cursor == data.count else { throw WorkshopError.rules }
        self.lookups = lookups
    }

    static func classDef(_ values: [Int: Int]) throws -> Data {
        var ranges = [Int]()
        for glyph in values.keys.sorted() {
            guard let value = values[glyph], value != 0 else { continue }
            let n = ranges.count
            if n > 0 && ranges[n - 2] + 1 == glyph && ranges[n - 1] == value {
                ranges[n - 2] = glyph
            } else {
                ranges += [glyph, glyph, value]
            }
        }
        var result = Data()
        try result.wkWords([2, ranges.count / 3] + ranges)
        return result
    }

    private static func coverage(_ ids: [Int]) throws -> Data {
        var data = Data()
        let glyphs = Set(ids).sorted()
        try data.wkWords([1, glyphs.count] + glyphs)
        return data
    }

    // The pin authenticates symbol and nested lookup indices before use.
    // Coverage-indexed arrays must be reordered together after mapping.
    private static func part(_ kind: Int, _ r: inout WorkshopReader, _ ids: [Int]) throws -> Data {
        var out = Data()
        if kind == 1 || kind == 2 {
            var entries = [Int: [Int]]()
            let count = try r.number()
            for _ in 0..<count {
                let key = ids[try r.number()]
                let outputs = try r.vector().map { ids[$0] }
                if let old = entries[key], old != outputs { throw WorkshopError.layout }
                entries[key] = outputs
            }
            let sorted = entries.keys.sorted()
            try out.wkWords([kind == 1 ? 2 : 1, 0, sorted.count])
            out.append(Data(count: sorted.count * 2))
            for (index, key) in sorted.enumerated() {
                let outputs = entries[key]!
                try out.wkSet(6 + 2 * index, kind == 1 ? outputs[0] : out.count)
                if kind == 2 { try out.wkWords([outputs.count] + outputs) }
            }
            try out.wkSet(2, out.count)
            out.append(try coverage(sorted))
        } else if try r.number() == 2 {
            var tables = [try coverage(r.vector().map { ids[$0] })]
            for _ in 0..<3 {
                var classes = [Int: Int]()
                let count = try r.number()
                for _ in 0..<count {
                    let key = ids[try r.number()], value = try r.number()
                    if let old = classes[key], old != value { throw WorkshopError.layout }
                    classes[key] = value
                }
                tables.append(try classDef(classes))
            }
            let n = try r.number()
            try out.wkWords([2, 0, 0, 0, 0, n])
            out.append(Data(count: 2 * n))
            for (i, table) in tables.enumerated() {
                try out.wkSet(2 + 2 * i, out.count)
                out.append(table)
            }
            for i in 0..<n {
                let size = try r.number()
                if size > 0 {
                    try out.wkSet(12 + 2 * i, out.count)
                    out.append(try r.take(size))
                }
            }
        } else {
            try out.wkAdd(3)
            var tables = [(Int, Data)]()
            for _ in 0..<3 {
                let count = try r.number()
                try out.wkAdd(count)
                for _ in 0..<count {
                    tables.append((out.count, try coverage(r.vector().map { ids[$0] })))
                    try out.wkAdd(0)
                }
            }
            let count = try r.number()
            try out.wkAdd(count)
            out.append(try r.take(4 * count))
            for (offset, table) in tables {
                try out.wkSet(offset, out.count)
                out.append(table)
            }
        }
        return out
    }
}

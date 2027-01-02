import Foundation

extension WorkshopFile {
    func validateOutlines() throws {
        let n = try table("maxp").wk16(4)
        guard n > 0, try table("head").wk32(12) == 0x5f0f3cf5 else { throw WorkshopError.invalid }
        guard tables["glyf"] != nil else {
            guard flavor == Self.otto, tables["CFF "] != nil || tables["CFF2"] != nil else {
                throw WorkshopError.outlines
            }
            return
        }
        let glyf = try table("glyf"), loca = try table("loca"), format = try table("head").wk16(50)
        guard format <= 1, flavor != Self.otto else { throw WorkshopError.invalid }
        let width = format == 1 ? 4 : 2
        guard loca.count == (n + 1) * width else { throw WorkshopError.invalid }
        func address(_ i: Int) throws -> Int { try width == 2 ? loca.wk16(i * 2) * 2 : loca.wk32(i * 4) }
        var depths = [Int: Int](), stack = Set<Int>(), budget = 500_000
        func depth(_ i: Int, level: Int) throws -> Int {
            guard level <= 32, i < n, stack.insert(i).inserted else { throw WorkshopError.invalid }
            defer { stack.remove(i) }
            if let cached = depths[i] { return cached }
            let start = try address(i), end = try address(i + 1)
            guard start <= end, end <= glyf.count else { throw WorkshopError.invalid }
            if start == end { return 0 }
            guard end - start >= 10 else { throw WorkshopError.invalid }
            if try glyf.wk16(start) < 32768 { return 0 }
            var at = start + 10, result = 0
            while true {
                budget -= 1
                guard at + 4 <= end, budget >= 0 else { throw WorkshopError.limit }
                let flags = try glyf.wk16(at), child = try glyf.wk16(at + 2)
                result = max(result, try 1 + depth(child, level: level + 1))
                at += flags & 1 == 1 ? 8 : 6
                at += flags & 8 != 0 ? 2 : flags & 64 != 0 ? 4 : flags & 128 != 0 ? 8 : 0
                guard at <= end, result <= 32 else { throw WorkshopError.invalid }
                if flags & 32 == 0 { break }
            }
            depths[i] = result
            return result
        }
        for i in 0..<n { _ = try depth(i, level: 0) }
    }

    mutating func extendOutlines(_ extra: Int, full: String, family: String, ps: String) throws {
        let n = try table("maxp").wk16(4)
        guard n + extra <= 65535 else { throw WorkshopError.limit }
        if tables["glyf"] != nil {
            var loca = try table("loca")
            let width = try table("head").wk16(50) == 0 ? 2 : 4
            let last = try loca.wkPart(n * width, width)
            for _ in 0..<extra { loca.append(last) }
            tables["loca"] = loca
            if tables["fvar"] != nil {
                // Empty variation-data intervals for transient glyphs. Existing
                // tuple data, variation maps and interpolation remain intact.
                var gvar = try table("gvar")
                guard try gvar.wk16(12) == n else { throw WorkshopError.variable }
                let size = try gvar.wk16(14) & 1 == 1 ? 4 : 2
                let end = 20 + size * (n + 1)
                let zero = try gvar.wkPart(end - size, size)
                var append = Data()
                for _ in 0..<extra { append.append(zero) }
                for field in [8, 16] {
                    let value = try gvar.wk32(field)
                    if value == 0 && field == 8 { continue }
                    guard value >= end, value <= gvar.count else { throw WorkshopError.variable }
                    try gvar.wkSet(field, value + append.count, bytes: 4)
                }
                try gvar.wkSet(12, n + extra)
                gvar.insert(contentsOf: append, at: end)
                tables["gvar"] = gvar
            }
        } else if let cff = tables["CFF "], tables["fvar"] == nil {
            tables["CFF "] = try WorkshopCFF(source: cff).extend(n, extra, full, family, ps)
        } else {
            throw WorkshopError.outlines
        }
        for (header, metrics) in [("hhea", "hmtx"), ("vhea", "vmtx")] {
            if header == "vhea", tables[header] == nil, tables[metrics] == nil { continue }
            let count = try table(header).wk16(34)
            guard count > 0, count <= n else { throw WorkshopError.invalid }
            let old = try table(metrics)
            var next = try old.wkPart(0, count * 4)
            let advance = try old.wk16(count * 4 - 4)
            for i in count..<n {
                try next.wkWords([advance, old.wk16(count * 4 + (i - count) * 2)])
            }
            try next.wkWords([0, 0])
            next.append(Data(count: 2 * (extra - 1)))
            tables[metrics] = next
            try tables[header]?.wkSet(34, n + 1)
        }
        if var post = tables["post"] {
            switch try post.wk32(0) {
            case 0x20000:
                guard try post.wk16(32) == n, post.count >= 34 + 2 * n else { throw WorkshopError.invalid }
                var id = 257
                for i in 0..<n { id = max(id, try post.wk16(34 + 2 * i)) }
                var ids = Data()
                for i in 0..<extra {
                    try ids.wkAdd(id + 1 + i)
                    let name = "tk.tmp.\(i)"
                    post.append(UInt8(name.utf8.count))
                    post.append(contentsOf: name.utf8)
                }
                post.insert(contentsOf: ids, at: 34 + 2 * n)
                try post.wkSet(32, n + extra)
                tables["post"] = post
            case 0x30000: break
            default: throw WorkshopError.outlines
            }
        }
        try tables["maxp"]?.wkSet(4, n + extra)
    }
}

// Single-font, name-keyed CFF1. Preserve the original programs and both
// subroutine INDEXes. Relocate absolute Top DICT offsets only. CID-keyed and
// CFF2 require FDSelect/variation rewriting and never enter this path.
private struct WorkshopCFF {
    let source: Data

    func index(_ position: inout Int) throws -> [Data] {
        var reader = WorkshopReader(data: source, cursor: position)
        let count = try reader.number()
        if count == 0 { position = reader.cursor; return [] }
        let width = try reader.number(1)
        guard (1...4).contains(width) else { throw WorkshopError.invalid }
        var offsets = [Int]()
        for _ in 0...count { offsets.append(try reader.number(width)) }
        guard offsets[0] == 1 else { throw WorkshopError.invalid }
        var objects = [Data]()
        for i in 0..<count { objects.append(try reader.take(offsets[i + 1] - offsets[i])) }
        position = reader.cursor
        return objects
    }

    func pack(_ objects: [Data]) throws -> Data {
        var out = Data()
        try out.wkAdd(objects.count)
        if objects.isEmpty { return out }
        out.append(4)
        var offset = 1
        try out.wkAdd(offset, bytes: 4)
        for object in objects {
            offset += object.count
            try out.wkAdd(offset, bytes: 4)
        }
        for object in objects { out.append(object) }
        return out
    }

    func extend(_ n: Int, _ extra: Int, _ full: String, _ family: String, _ ps: String) throws -> Data {
        var pos = try source.wkByte(2)
        guard try source.wkByte(0) == 1, pos >= 4, try index(&pos).count == 1 else { throw WorkshopError.outlines }
        let top = try index(&pos)
        guard top.count == 1 else { throw WorkshopError.outlines }
        var strings = try index(&pos)
        let tail = try source.wkPart(pos, source.count - pos)
        let fullID = 391 + strings.count
        strings += [Data(full.utf8), Data(family.utf8)]
        let firstID = 391 + strings.count
        for i in 0..<extra { strings.append(Data("tk.tmp.\(i)".utf8)) }
        var dict = WorkshopReader(data: top[0]), kept = Data(), args = [Int]()
        var charset = 0, chars = 0, encoding = 0, privateData = [Int]()
        var begin = 0
        while dict.cursor < dict.data.count {
            let b = try dict.number(1)
            switch b {
            case 32...246: args.append(b - 139)
            case 247...250: args.append(try (b - 247) * 256 + dict.number(1) + 108)
            case 251...254: args.append(try -(b - 251) * 256 - dict.number(1) - 108)
            case 28: args.append(try Int(Int16(bitPattern: UInt16(dict.number()))))
            case 29: args.append(try Int(Int32(bitPattern: UInt32(dict.number(4)))))
            case 30:
                while true {
                    let value = try dict.number(1)
                    if value & 15 == 15 || value >> 4 == 15 { break }
                }
                args.append(-1)
            case 0...21:
                let op = b == 12 ? try 1200 + dict.number(1) : b
                switch op {
                case 2, 3: break
                case 15: charset = args.last ?? 0
                case 16: encoding = args.last ?? 0
                case 17: chars = args.last ?? 0
                case 18:
                    guard args.count == 2 else { throw WorkshopError.invalid }
                    privateData = args
                case 1230...1238, 1220...1223: throw WorkshopError.outlines
                default: kept.append(try dict.data.wkPart(begin, dict.cursor - begin))
                }
                begin = dict.cursor
                args.removeAll()
            default: throw WorkshopError.invalid
            }
        }
        guard charset >= pos, chars >= pos, encoding >= 0, begin == dict.cursor,
            privateData.isEmpty || privateData[1] >= pos
        else { throw WorkshopError.outlines }
        var programs = try index(&chars)
        guard programs.count == n else { throw WorkshopError.invalid }
        programs += Array(repeating: Data([14]), count: extra)
        var reader = WorkshopReader(data: source, cursor: charset)
        let format = try reader.number(1)
        guard format <= 2 else { throw WorkshopError.outlines }
        var nextCharset = Data([0]), seen = 1
        while seen < n {
            let sid = try reader.number(), run = format == 0 ? 1 : try reader.number(format) + 1
            guard seen + run <= n else { throw WorkshopError.invalid }
            for j in 0..<run { try nextCharset.wkAdd(sid + j) }
            seen += run
        }
        for i in 0..<extra { try nextCharset.wkAdd(firstID + i) }
        let names = try pack([Data(ps.utf8)]), stringIndex = try pack(strings)
        func prefix(_ delta: Int) throws -> Data {
            var top = kept
            func field(_ op: UInt8, _ values: [Int]) throws {
                for value in values { top.append(29); try top.wkAdd(value, bytes: 4) }
                top.append(op)
            }
            try field(2, [fullID])
            try field(3, [fullID + 1])
            try field(15, [source.count + delta])
            try field(16, [encoding <= 1 ? encoding : encoding + delta])
            try field(17, [source.count + delta + nextCharset.count])
            if !privateData.isEmpty { try field(18, [privateData[0], privateData[1] + delta]) }
            return try Data([1, 0, 4, 4]) + names + pack([top]) + stringIndex
        }
        let newSize = try prefix(0).count
        var result = try prefix(newSize - pos)
        result.append(tail)
        result.append(nextCharset)
        result.append(try pack(programs))
        return result
    }
}

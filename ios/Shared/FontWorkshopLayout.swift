import Foundation

// Keep native subtables byte-for-byte except nested lookup indices. All
// lookup headers point through 32-bit ExtensionSubst offsets to the payload.
struct WorkshopLayout {
    let source: Data
    let rules: WorkshopRules
    private struct Header {
        let flags: Int
        let filter: Int?
        let parts: [(kind: Int, offset: Int)]
    }

    func make() throws -> Data {
        let version = try source.wk32(0)
        guard version == 0x10000 || version == 0x10001 else { throw WorkshopError.layout }
        if version == 0x10001, try source.wk32(10) != 0 { throw WorkshopError.variable }
        let list = try source.wk16(8), count = try source.wk16(list)
        guard count <= 4096 else { throw WorkshopError.limit }
        var headers = [Header](), payload = Data()
        for lookup in rules.lookups {
            var parts = [(Int, Int)]()
            for part in lookup.parts {
                parts.append((lookup.kind, payload.count))
                payload.append(part)
            }
            headers.append(Header(flags: lookup.flags, filter: nil, parts: parts))
        }
        var native = source
        var visited = Set<Int>(), references = Set<Int>()
        var budget = 500_000
        for index in 0..<count {
            try Task.checkCancellation()
            let at = try list + source.wk16(list + 2 + 2 * index)
            let type = try source.wk16(at), flags = try source.wk16(at + 2), n = try source.wk16(at + 4)
            budget -= n
            guard budget >= 0 else { throw WorkshopError.limit }
            var parts = [(Int, Int)]()
            for j in 0..<n {
                var sub = try at + source.wk16(at + 6 + 2 * j), kind = type
                if kind == 7 {
                    guard try source.wk16(sub) == 1 else { throw WorkshopError.layout }
                    kind = try source.wk16(sub + 2)
                    sub += try source.wk32(sub + 4)
                }
                guard (1...8).contains(kind), kind != 7, sub < source.count else { throw WorkshopError.layout }
                if (kind == 5 || kind == 6), visited.insert(sub).inserted {
                    try collect(sub, chained: kind == 6, into: &references, budget: &budget)
                }
                parts.append((kind, payload.count + sub))
            }
            let filter = flags & 16 == 0 ? nil : try source.wk16(at + 6 + 2 * n)
            headers.append(Header(flags: flags, filter: filter, parts: parts))
        }
        for at in references {
            let index = try source.wk16(at)
            guard index < count else { throw WorkshopError.layout }
            try native.wkSet(at, index + rules.lookups.count)
        }

        var listData = Data()
        try listData.wkAdd(headers.count)
        listData.append(Data(count: 2 * headers.count))
        var extensions = [(at: Int, kind: Int, offset: Int, base: Int)]()
        for (i, header) in headers.enumerated() {
            let base = listData.count
            try listData.wkSet(2 + 2 * i, base)
            try listData.wkWords([7, header.flags, header.parts.count])
            for part in header.parts {
                extensions.append((listData.count, part.kind, part.offset, base))
                try listData.wkAdd(0)
            }
            if let filter = header.filter { try listData.wkAdd(filter) }
        }
        let end = listData.count + extensions.count * 8
        for entry in extensions {
            let address = listData.count
            try listData.wkSet(entry.at, address - entry.base)
            try listData.wkWords([1, entry.kind])
            try listData.wkAdd(end + entry.offset - address, bytes: 4)
        }
        let (scripts, features) = try languages(nativeCount: count)
        var out = Data()
        try out.wkWords([1, 0, 10, 10 + scripts.count, 10 + scripts.count + features.count])
        out.append(scripts)
        out.append(features)
        out.append(listData)
        out.append(payload)
        out.append(native)
        return out
    }

    // Context and chained context formats 1, 2 and 3. A subtable or a rule
    // may be shared by several lookups. Patch each physical field once.
    private func collect(_ sub: Int, chained: Bool, into fields: inout Set<Int>, budget: inout Int) throws {
        let format = try source.wk16(sub)
        func records(_ start: Int, _ count: Int) throws {
            budget -= count
            guard budget >= 0, start + count * 4 <= source.count else { throw WorkshopError.limit }
            for i in 0..<count { fields.insert(start + 4 * i + 2) }
        }
        func rule(_ start: Int, inline: Bool) throws {
            var at = start
            if chained { at += try 2 + 2 * source.wk16(at) }
            let inputs = try source.wk16(at)
            guard inputs > 0 else { throw WorkshopError.invalid }
            at += 2
            let length = 2 * (inputs - (inline ? 0 : 1))
            if chained {
                at += length
                at += try 2 + 2 * source.wk16(at)
                try records(at + 2, source.wk16(at))
            } else {
                try records(at + 2 + length, source.wk16(at))
            }
        }
        if format == 3 { try rule(sub + 2, inline: true); return }
        guard format == 1 || format == 2 else { throw WorkshopError.layout }
        let at = sub + (format == 1 ? 4 : (chained ? 10 : 6))
        let count = try source.wk16(at)
        budget -= count
        guard budget >= 0 else { throw WorkshopError.limit }
        for i in 0..<count {
            let offset = try source.wk16(at + 2 + 2 * i)
            if offset == 0 { continue }
            let set = sub + offset, n = try source.wk16(set)
            budget -= n
            guard budget >= 0 else { throw WorkshopError.limit }
            for j in 0..<n {
                try rule(set + source.wk16(set + 2 + 2 * j), inline: false)
            }
        }
    }

    private struct Feature {
        let tag: String
        let indices: [Int]
        let parameters: Data
    }

    private struct Language {
        let tag: String?
        let required: Int
        let features: [Int]
    }

    private func languages(nativeCount: Int) throws -> (Data, Data) {
        var budget = 65535
        func vector(_ at: Int) throws -> [Int] {
            let n = try source.wk16(at)
            budget -= n + 1
            guard budget >= 0 else { throw WorkshopError.limit }
            return try (0..<n).map { try source.wk16(at + 2 + 2 * $0) }
        }
        func entries(_ base: Int, skip: Int = 0) throws -> [(String, Int)] {
            let count = try source.wk16(base + skip)
            budget -= count + 1
            guard budget >= 0 else { throw WorkshopError.limit }
            return try (0..<count).map {
                let p = base + skip + 2 + $0 * 6
                return try (source.wkTag(p), base + source.wk16(p + 4))
            }
        }
        var features = [Feature]()
        for (tag, at) in try entries(source.wk16(6)) {
            let indices = try vector(at + 2)
            guard indices.allSatisfy({ $0 < nativeCount }) else { throw WorkshopError.layout }
            let offset = try source.wk16(at)
            var params = Data()
            if offset > 0 {
                let p = at + offset
                let length: Int
                if tag.hasPrefix("ss") {
                    length = 4
                } else if tag.hasPrefix("cv") {
                    length = try 14 + source.wk16(p + 12) * 3
                } else if tag == "size" {
                    length = 10
                } else {
                    throw WorkshopError.layout
                }
                budget -= length
                guard budget >= 0 else { throw WorkshopError.limit }
                params = try source.wkPart(p, length)
            }
            features.append(Feature(tag: tag, indices: indices.map { $0 + rules.lookups.count }, parameters: params))
        }
        let original = features.count
        var scripts = [(String, [Language])](), clones = [Int: Int]()
        for (tag, at) in try entries(source.wk16(4)) {
            var languages = [Language]()
            let defaultOffset = try source.wk16(at)
            if tag == "arab", defaultOffset == 0 { throw WorkshopError.layout }
            var systems: [(String?, Int)] = try entries(at, skip: 2).map { ($0.0, $0.1) }
            if defaultOffset > 0 { systems.insert((nil, at + defaultOffset), at: 0) }
            for (name, p) in systems {
                var required = try source.wk16(p + 2), indices = try vector(p + 4)
                guard (required == 65535 || required < original), indices.allSatisfy({ $0 < original }) else {
                    throw WorkshopError.invalid
                }
                if tag == "arab" {
                    let active = ([required] + indices).filter { $0 != 65535 && features[$0].tag == "ccmp" }
                    guard active.count <= 1 else { throw WorkshopError.layout }
                    let key = active.first ?? -1
                    if clones[key] == nil {
                        clones[key] = features.count
                        let native = key < 0 ? [] : features[key].indices
                        features.append(Feature(tag: "ccmp", indices: rules.active + native, parameters: Data()))
                    }
                    let index = clones[key]!
                    if key == -1 {
                        indices.append(index)
                    } else if required == key {
                        required = index
                    } else {
                        indices = indices.map { $0 == key ? index : $0 }
                    }
                }
                languages.append(Language(tag: name, required: required, features: indices))
            }
            scripts.append((tag, languages))
        }
        guard !clones.isEmpty else { throw WorkshopError.layout }
        let order = features.indices.sorted {
            features[$0].tag == features[$1].tag ? $0 < $1 : features[$0].tag < features[$1].tag
        }
        var remap = Array(repeating: 0, count: features.count)
        var featureData = Data()
        try featureData.wkAdd(order.count)
        featureData.append(Data(count: order.count * 6))
        for (i, old) in order.enumerated() {
            let feature = features[old]
            remap[old] = i
            let p = 2 + 6 * i
            featureData.replaceSubrange(p..<p + 4, with: feature.tag.utf8)
            try featureData.wkSet(p + 4, featureData.count)
            try featureData.wkWords(
                [
                    feature.parameters.isEmpty ? 0 : 4 + 2 * feature.indices.count,
                    feature.indices.count,
                ] + feature.indices)
            featureData.append(feature.parameters)
        }
        var scriptData = Data()
        try scriptData.wkAdd(scripts.count)
        scriptData.append(Data(count: 6 * scripts.count))
        for (i, entry) in scripts.enumerated() {
            let p = 2 + 6 * i, base = scriptData.count
            scriptData.replaceSubrange(p..<p + 4, with: entry.0.utf8)
            try scriptData.wkSet(p + 4, base)
            let named = entry.1.filter { $0.tag != nil }.count
            try scriptData.wkWords([0, named])
            scriptData.append(Data(count: named * 6))
            var record = base + 4
            for language in entry.1 {
                if let tag = language.tag {
                    scriptData.replaceSubrange(record..<record + 4, with: tag.utf8)
                    try scriptData.wkSet(record + 4, scriptData.count - base)
                    record += 6
                } else {
                    try scriptData.wkSet(base, scriptData.count - base)
                }
                let ids = language.features.map { remap[$0] }.sorted()
                let required = language.required == 65535 ? 65535 : remap[language.required]
                try scriptData.wkWords([0, required, ids.count] + ids)
            }
        }
        return (scriptData, featureData)
    }
}

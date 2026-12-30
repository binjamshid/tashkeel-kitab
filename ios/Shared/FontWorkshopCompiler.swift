import CoreText
import Foundation

struct WorkshopAxis: Identifiable, Equatable {
    let id: Int
    let name: String
    let minimum, maximum, initial: Double
}

struct WorkshopFace: @unchecked Sendable {
    let file: WorkshopFile
    let original: CTFont
    let axes: [WorkshopAxis]
    let embedding: Int
    let title: String
    let sourceDigest: String
    let index: Int

    init(data: Data, index: Int) throws {
        let offsets = try WorkshopFile.offsets(data)
        guard offsets.indices.contains(index) else { throw WorkshopError.invalid }
        let file = try WorkshopFile.read(data, at: offsets[index])
        try file.validateOutlines()
        let font = try Self.font(file.sfnt())
        guard try CTFontGetGlyphCount(font) == file.table("maxp").wk16(4) else { throw WorkshopError.invalid }
        self.file = file
        original = font
        axes = try Self.axes(font)
        title = CTFontCopyFullName(font) as String
        embedding = try file.table("OS/2").wk16(8)
        sourceDigest = data.wkHash
        self.index = index
    }

    static func font(_ bytes: Data) throws -> CTFont {
        guard let provider = CGDataProvider(data: bytes as CFData), let cg = CGFont(provider) else {
            throw WorkshopError.invalid
        }
        return CTFontCreateWithGraphicsFont(cg, 32, nil, nil)
    }

    static func axes(_ font: CTFont) throws -> [WorkshopAxis] {
        guard let rows = CTFontCopyVariationAxes(font) as? [NSDictionary] else { return [] }
        guard rows.count <= 16 else { throw WorkshopError.limit }
        var result = [WorkshopAxis]()
        for row in rows {
            guard let id = row[kCTFontVariationAxisIdentifierKey] as? NSNumber,
                let name = row[kCTFontVariationAxisNameKey] as? String,
                let low = row[kCTFontVariationAxisMinimumValueKey] as? NSNumber,
                let high = row[kCTFontVariationAxisMaximumValueKey] as? NSNumber,
                let initial = row[kCTFontVariationAxisDefaultValueKey] as? NSNumber,
                low.doubleValue.isFinite, high.doubleValue.isFinite,
                low.doubleValue <= initial.doubleValue, initial.doubleValue <= high.doubleValue
            else {
                throw WorkshopError.variable
            }
            result.append(
                WorkshopAxis(
                    id: id.intValue, name: name, minimum: low.doubleValue,
                    maximum: high.doubleValue, initial: initial.doubleValue))
        }
        return result
    }

    static func instance(_ font: CTFont, _ values: [Int: Double]) throws -> CTFont {
        if values.isEmpty { return font }
        let attributes = [kCTFontVariationAttribute as String: values]
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
        let result = CTFontCreateCopyWithAttributes(font, 0, nil, descriptor)
        guard
            CTFontCopyPostScriptName(font) as String == CTFontCopyPostScriptName(result) as String
                || CTFontCopyFamilyName(font) as String == CTFontCopyFamilyName(result) as String
        else {
            throw WorkshopError.variable
        }
        guard let actual = CTFontCopyVariation(result) as? [NSNumber: NSNumber] else { throw WorkshopError.variable }
        for (key, value) in values {
            guard let number = actual[NSNumber(value: key)], abs(number.doubleValue - value) < 0.01 else {
                throw WorkshopError.variable
            }
        }
        return result
    }

    var issue: WorkshopError? {
        let tags = Set(file.tables.keys)
        if tags.contains("TKIT") || title.lowercased().contains("tashkeel kitab")
            || (CTFontCopyPostScriptName(original) as String).hasPrefix("TashkeelKitab-")
            || CTFontGetGlyphWithName(original, "tashkeel.port.tashkeel.sp.acc" as CFString) != 0
        {
            return .duplicate
        }
        if !tags.isDisjoint(with: [
            "CFF2", "CBDT", "sbix", "EBDT", "COLR", "SVG ", "morx", "mort",
            "LTSH", "hdmx", "JSTF", "Silf", "VORG",
        ]) {
            return .outlines
        }
        if !["GSUB", "GPOS", "GDEF", "cmap", "name", "hmtx", "hhea"].allSatisfy(tags.contains) { return .layout }
        if tags.contains("fvar") && (axes.isEmpty || !tags.contains("gvar")) { return .variable }
        if tags.contains("fvar"), let gsub = file.tables["GSUB"],
            (try? gsub.wk32(0)) == 0x10001, (try? gsub.wk32(10)) != 0
        {
            return .variable
        }
        let codes = " ابتثجحخدذرزسشصضطظعغفقكلمنهوىيءآأؤإئةًٌٍَُِّْٰ".utf16
        var missing = [Int]()
        for code in codes {
            var unit = code, glyph: CGGlyph = 0
            if !CTFontGetGlyphsForCharacters(original, &unit, &glyph, 1) || glyph == 0 {
                missing.append(Int(code))
            }
        }
        if !missing.isEmpty { return .missing(missing) }
        if embedding != 0 { return .permission }
        return nil
    }

    func convert(family: String, web: Bool, authorized: Bool, pack: Data? = nil) throws -> WorkshopProduct {
        guard authorized else { throw WorkshopError.permission }
        if let issue { throw issue }
        guard family.range(of: "^[A-Za-z][A-Za-z0-9 -]{1,35}$", options: .regularExpression) != nil,
            family == family.trimmingCharacters(in: .whitespacesAndNewlines),
            family.caseInsensitiveCompare(CTFontCopyFamilyName(original) as String) != .orderedSame
        else {
            throw WorkshopError.name
        }
        let rules = try WorkshopRules(font: original, data: pack ?? WorkshopRules.load())
        try Task.checkCancellation()
        var copy = file
        let style = CTFontCopyName(original, kCTFontStyleNameKey) as String? ?? "Regular"
        let suffix = style.utf8.filter { (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) }
        let styleID = suffix.isEmpty ? "Face" : String(decoding: suffix.prefix(24), as: UTF8.self)
        let ps = family.replacingOccurrences(of: " ", with: "") + "-" + styleID
        guard ps.caseInsensitiveCompare(CTFontCopyPostScriptName(original) as String) != .orderedSame else {
            throw WorkshopError.name
        }
        try copy.rename(family, style, ps)
        try copy.extendOutlines(rules.extra, full: family + " " + style, family: family, ps: ps)
        try copy.classify(rules, count: CTFontGetGlyphCount(original))
        copy.tables["GSUB"] = try WorkshopLayout(source: file.table("GSUB"), rules: rules).make()
        copy.tables["DSIG"] = nil
        copy.tables["TKIT"] = Data(FontWorkshopPin.sha256.utf8)
        try Task.checkCancellation()
        let bytes = try copy.sfnt()
        let reopened = try WorkshopFile.read(bytes)
        let face = try Self.font(bytes)
        guard bytes.wkSum == 0xb1b0afba, CTFontCopyPostScriptName(face) as String == ps,
            CTFontCopyFamilyName(face) as String == family,
            CTFontGetGlyphCount(face) == CTFontGetGlyphCount(original) + rules.extra,
            try Self.axes(face) == axes,
            ["cmap", "GPOS", "OS/2"].allSatisfy({ file.tables[$0] == reopened.tables[$0] })
        else {
            throw WorkshopError.verification
        }
        try verify(face, mode: rules.mode)
        let desktop = ps + (copy.flavor == WorkshopFile.otto ? ".otf" : ".ttf")
        var files = [desktop: bytes]
        if web {
            try Task.checkCancellation()
            let woff = try reopened.web()
            let decoded = try WorkshopFile.read(woff)
            guard try decoded.sfnt() == bytes else { throw WorkshopError.verification }
            files[ps + ".woff2"] = woff
        }
        return WorkshopProduct(face: face, name: ps, files: files, sourceDigest: sourceDigest, index: index)
    }

    private func verify(_ face: CTFont, mode: WorkshopRules.Mode) throws {
        var probes = [
            ("عليكم", "عَلَيْكُمْ"), ("الكتاب", "الْكِتَابِ"), ("السلام عليكم", "اَلسَّلَامُ عَلَيْكُمْ"),
            ("كُتِبَ", "كُتِبَ"), ("مُدَرِّسٌ", "مُدَرِّسٌ"),
        ]
        // Match the contextual controls in scripts/context_cases.py, including
        // a typed passive and a manual vowel that contradicts the inferred case.
        if mode != .pinned {
            probes += [
                ("جاء الطالب", "جَاءَ الطَّالِبُ"), ("رأيت الطالب", "رَأَيْتُ الطَّالِبَ"),
                ("على الطالب", "عَلَى الطَّالِبِ"), ("كُتِبَ الدرس", "كُتِبَ الدَّرْسُ"),
                ("رأيت الطالبِ", "رَأَيْتُ الطَّالِبِ"),
            ]
        }
        if mode == .sequence || mode == .senses {
            probes += [
                ("من طلب العلم نجح", "مَنْ طَلَبَ الْعِلْمَ نَجَحَ"),
                ("في كتابه", "فِي كِتَابِهِ"), ("هذا كتابه", "هَٰذَا كِتَابُهُ"),
                ("في كتابِهُ", "فِي كِتَابِهُ"),
            ]
        }
        if mode == .senses {
            probes += [
                ("رفع الحارس العلم", "رَفَعَ الْحَارِسُ الْعَلَمَ"),
                ("طلب الطالب العلم", "طَلَبَ الطَّالِبُ الْعِلْمَ"),
                ("رفع الحارس العِلم", "رَفَعَ الْحَارِسُ الْعِلْمَ"),
                ("أنشد الشاعر الشعر", "أَنْشَدَ الشَّاعِرُ الشِّعْرَ"),
                ("مشطت الفتاة الشعر", "مَشَطَتِ الْفَتَاةُ الشَّعْرَ"),
                ("جلس الملك", "جَلَسَ الْمَلِكُ"),
                ("مقاليد الملك", "مَقَالِيدُ الْمُلْكِ"),
                ("سدد التاجر الدين", "سَدَّدَ التَّاجِرُ الدَّيْنَ"),
                ("قضاء الدِّينِ", "قَضَاءُ الدِّينِ"),
                ("أصول الدَّينِ", "أُصُولُ الدَّيْنِ"),
                ("في مساجد", "فِي مَسَاجِدَ"),
                ("في مساجد المدينة", "فِي مَسَاجِدِ الْمَدِينَةِ"),
                ("بمساجد", "بِمَسَاجِدَ"),
                ("في مدارس كثيرة", "فِي مَدَارِسَ كَثِيرَةٍ"),
                ("في مساجدِ", "فِي مَسَاجِدِ"),
                ("لم يكن الطالب غائبا", "لَمْ يَكُنِ الطَّالِبُ غَائِبًا"),
            ]
        }
        var settings: [[Int: Double]] = [[:]]
        for axis in axes {
            for limit in [axis.minimum, axis.maximum] where limit != axis.initial {
                settings.append([axis.id: limit])
            }
        }
        let latin = Array("Tashkeel 123".utf16)
        var glyphs = [CGGlyph](repeating: 0, count: latin.count)
        let coversLatin = CTFontGetGlyphsForCharacters(original, latin, &glyphs, latin.count)
        for setting in settings {
            let before = try Self.instance(original, setting), after = try Self.instance(face, setting)
            if coversLatin {
                guard try Self.trace(before, "Tashkeel 123", nil) == Self.trace(after, "Tashkeel 123", nil) else {
                    throw WorkshopError.verification
                }
            }
            for language in [nil, "ar"] as [String?] {
                for (bare, expected) in probes {
                    try Task.checkCancellation()
                    let actual = try Self.trace(after, bare, language)
                    guard try actual == Self.trace(before, expected, language) else {
                        throw WorkshopError.verification
                    }
                }
            }
        }
    }

    private struct Glyph: Equatable {
        let id: CGGlyph
        let position: CGPoint
        let advance: CGSize
    }

    private static func trace(_ font: CTFont, _ text: String, _ language: String?) throws -> [Glyph] {
        var attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font]
        if let language { attributes[NSAttributedString.Key(kCTLanguageAttributeName as String)] = language }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun], !runs.isEmpty else { throw WorkshopError.verification }
        let face = CTFontCopyGraphicsFont(font, nil)
        var trace = [Glyph]()
        for run in runs {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let value = attributes[kCTFontAttributeName], CFGetTypeID(value as CFTypeRef) == CTFontGetTypeID(),
                CFEqual(CTFontCopyGraphicsFont(value as! CTFont, nil), face)
            else { throw WorkshopError.verification }
            let n = CTRunGetGlyphCount(run)
            guard (1...512).contains(n) else { throw WorkshopError.verification }
            var ids = [CGGlyph](repeating: 0, count: n)
            var points = [CGPoint](repeating: .zero, count: n)
            var widths = [CGSize](repeating: .zero, count: n)
            let range = CFRange(location: 0, length: n)
            CTRunGetGlyphs(run, range, &ids)
            CTRunGetPositions(run, range, &points)
            CTRunGetAdvances(run, range, &widths)
            for i in 0..<n {
                guard ids[i] != 0 else { throw WorkshopError.verification }
                trace.append(Glyph(id: ids[i], position: points[i], advance: widths[i]))
            }
        }
        return trace
    }
}

private extension WorkshopFile {
    mutating func classify(_ rules: WorkshopRules, count: Int) throws {
        var gdef = try table("GDEF")
        let offset = try gdef.wk16(4)
        guard offset > 0 else { throw WorkshopError.layout }
        var values = [Int: Int]()
        switch try gdef.wk16(offset) {
        case 1:
            let start = try gdef.wk16(offset + 2), n = try gdef.wk16(offset + 4)
            guard start + n <= count else { throw WorkshopError.invalid }
            for i in 0..<n { values[start + i] = try gdef.wk16(offset + 6 + i * 2) }
        case 2:
            let n = try gdef.wk16(offset + 2)
            var last = -1
            for i in 0..<n {
                let p = offset + 4 + i * 6, first = try gdef.wk16(p), end = try gdef.wk16(p + 2)
                let value = try gdef.wk16(p + 4)
                guard last < first, first <= end, end < count else { throw WorkshopError.invalid }
                for glyph in first...end { values[glyph] = value }
                last = end
            }
        default: throw WorkshopError.layout
        }
        // The contextual pass skips GDEF bases, but several Arabic families
        // omit the unjoined glyph from ClassDef. Fill only unclassified bases.
        if rules.mode != .pinned {
            for glyph in rules.bases where values[glyph, default: 0] == 0 { values[glyph] = 1 }
        }
        for mark in rules.marks {
            guard values[mark, default: 3] == 3 else { throw WorkshopError.layout }
            values[mark] = 3
        }
        for (index, value) in rules.extraClasses.enumerated() { values[count + index] = value }
        try gdef.wkSet(4, gdef.count)
        gdef.append(try WorkshopRules.classDef(values))
        tables["GDEF"] = gdef
    }

    mutating func rename(_ family: String, _ style: String, _ ps: String) throws {
        let old = try table("name")
        guard try old.wk16(0) == 0 else { throw WorkshopError.name }
        let n = try old.wk16(2), start = try old.wk16(4)
        var records = [(Data, Data)]()
        var size = 0
        for i in 0..<n {
            let p = 6 + i * 12, id = try old.wk16(p + 6)
            if [1, 2, 3, 4, 6, 16, 17, 18, 20, 21, 22, 25].contains(id) { continue }
            let length = try old.wk16(p + 8)
            size += length
            guard size <= 65535 else { throw WorkshopError.limit }
            records.append(try (old.wkPart(p, 8), old.wkPart(start + old.wk16(p + 10), length)))
        }
        var names = [
            1: family, 2: style, 3: ps, 4: family + " " + style, 6: ps, 16: family, 17: style,
            21: family, 22: style,
        ]
        if var fvar = tables["fvar"] {
            names[25] = family.replacingOccurrences(of: " ", with: "")
            let axisCount = try fvar.wk16(8), axisSize = try fvar.wk16(10)
            let count = try fvar.wk16(12), size = try fvar.wk16(14)
            let first = try fvar.wk16(4) + axisCount * axisSize
            guard size == 4 + axisCount * 4 || size == 6 + axisCount * 4,
                first + size * count <= fvar.count
            else { throw WorkshopError.variable }
            // Regenerate instance PostScript names from the new family prefix.
            // Keep the named styles and every coordinate unchanged.
            if size == 6 + axisCount * 4 {
                for i in 0..<count { try fvar.wkSet(first + (i + 1) * size - 2, 65535) }
                tables["fvar"] = fvar
            }
        }
        for (id, text) in names {
            var record = Data()
            try record.wkWords([3, 1, 0x409, id])
            guard let data = text.data(using: .utf16BigEndian) else { throw WorkshopError.name }
            records.append((record, data))
        }
        var result = Data(), strings = Data()
        try result.wkWords([0, records.count, 6 + 12 * records.count])
        for (record, data) in records.sorted(by: { $0.0.lexicographicallyPrecedes($1.0) }) {
            result.append(record)
            try result.wkWords([data.count, strings.count])
            strings.append(data)
        }
        result.append(strings)
        tables["name"] = result
    }
}

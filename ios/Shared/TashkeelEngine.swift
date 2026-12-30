import CoreGraphics
import CoreText
import CryptoKit
import Foundation

enum VowelMode: String, CaseIterable, Sendable {
    case full
    case internalOnly
    case literal
    case endings
}

struct VocalizedForms: Equatable, Sendable {
    let raw: String
    let full: String
    let internalOnly: String

    let endings: String
    let alternatives: [String]

    init(raw: String, full: String, internalOnly: String, endings: String? = nil, alternatives: [String] = []) {
        self.raw = raw
        self.full = full
        self.internalOnly = internalOnly
        self.endings = endings ?? raw
        self.alternatives = alternatives
    }

    func text(for mode: VowelMode) -> String {
        switch mode {
        case .full: return full
        case .internalOnly: return internalOnly
        case .literal: return raw
        case .endings: return endings
        }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.raw.utf8.elementsEqual(rhs.raw.utf8)
            && lhs.full.utf8.elementsEqual(rhs.full.utf8)
            && lhs.internalOnly.utf8.elementsEqual(rhs.internalOnly.utf8)
            && lhs.endings.utf8.elementsEqual(rhs.endings.utf8)
            && lhs.alternatives.elementsEqual(rhs.alternatives, by: { $0.utf8.elementsEqual($1.utf8) })
    }
}

// CTFont is immutable. Each call creates its own line, runs, and buffers.
struct TashkeelEngine: @unchecked Sendable {
    static let maximumUTF16Length = 4_096
    // Both pinned layouts keep the original Kitab glyph order. The
    // appended substitution helpers must never escape as rendered text.
    static let nativeGlyphCount = 1_448

    private static let fontSHA256 = "2968c37f4a56bc026bb657ad56750a98936c0f1ba5459d771e76f4742aaf9a37"
    private static let contextualPins: [Int: (digest: String, glyphs: Int)] = [
        16_601_512: ("211a3f00cb462ce6c5b3bf86a46a7fabee40c71f0932c23b6c4270f43504ccd7", 16_515),
        16_772_212: ("e94262151e81440e2c5de27ec734e0e9db5db61fcc244d575608e622f705ebcb", 16_515),
        16_818_644: ("24d6b4b162947860f49449f5a8cf556e1f32ab3c371c0d8b1782565c12558df0", 16_515),
        16_845_448: ("65b037dd6ac8e97c9f38322dd334868a49d4b05cdf1c849e3dd55c905c4b2239", 16_796),
    ]
    private let font: CTFont
    private let graphicsFont: CGFont
    private let glyphs: [EngineGlyph?]

    init?(fontURL: URL?) {
        self.init(fontURL: fontURL, contextual: false)
    }

    static func contextual(url: URL?) -> Self? {
        Self(fontURL: url, contextual: true)
    }

    private init?(fontURL: URL?, contextual: Bool) {
        guard let fontURL, fontURL.isFileURL, (fontURL.host ?? "").isEmpty,
              let info = try? fontURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
              info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize,
              let digest = contextual ? Self.contextualPins[size]?.digest
                                      : (size == 10_651_032 ? Self.fontSHA256 : nil),
              let data = try? Data(contentsOf: fontURL, options: .mappedIfSafe),
              data.count == size,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == digest,
              let provider = CGDataProvider(data: data as CFData),
              let graphicsFont = CGFont(provider) else { return nil }

        let font = CTFontCreateWithGraphicsFont(graphicsFont, 24, nil, nil)
        let glyphCount = CTFontGetGlyphCount(font)
        guard CTFontCopyPostScriptName(font) as String == (contextual ? "KitabBayan-Regular" : "TashkeelKitab-Regular"),
              glyphCount == (contextual ? Self.contextualPins[data.count]?.glyphs : 2_210) else { return nil }

        // Looking up a glyph name walks the font's post table. Skip the
        // thousands of helpers. The bounds check in shape rejects escaped IDs.
        let glyphs: [EngineGlyph?] = (0..<Self.nativeGlyphCount).map { index in
            guard index != 0,
                  let name = CTFontCopyNameForGlyph(font, CGGlyph(index)) as String? else { return nil }
            return EngineGlyph(name: name)
        }
        let requiredNames = EngineGlyph.markNames.keys.sorted() + [
            "space", "uni0627", "uni0644.init.preAlef", "uni0627.fina.postLamIni",
            "uni0653.small", "uni0654", "uni0655", "uni064406440647"
        ]
        guard requiredNames.allSatisfy({ name in
            let glyph = Int(CTFontGetGlyphWithName(font, name as CFString))
            return glyphs.indices.contains(glyph) && glyphs[glyph] != nil
                && (CTFontCopyNameForGlyph(font, CGGlyph(glyph)) as String?) == name
        }) else { return nil }

        self.font = font
        self.graphicsFont = graphicsFont
        self.glyphs = glyphs
    }

    func forms(for text: String) -> VocalizedForms? {
        guard text.utf16.prefix(Self.maximumUTF16Length + 1).count <= Self.maximumUTF16Length else {
            return nil
        }

        var full = ""
        var internalOnly = ""
        var slices: [InputSlice] = []
        var spaceStart: String.Index?

        func appendOriginal(_ original: Substring) {
            full.append(contentsOf: original)
            internalOnly.append(contentsOf: original)
        }

        func flushRun() -> Bool {
            guard !slices.isEmpty else { return true }
            let plain = slices.map(\.scalar)
            guard let predictions = shape(plain) else { return false }

            for (offset, slice) in slices.enumerated() {
                appendOriginal(slice.original)
                guard slice.scalar != " ", !slice.hasManualMarks else { continue }
                let marks = predictions[offset]
                full.unicodeScalars.append(contentsOf: marks)
                if offset + 1 == plain.count || plain[offset + 1] == " " {
                    internalOnly.unicodeScalars.append(contentsOf: marks.filter(EngineGlyph.isInternalEnding))
                } else {
                    internalOnly.unicodeScalars.append(contentsOf: marks)
                }
            }
            slices.removeAll(keepingCapacity: true)
            return true
        }

        var start = text.startIndex
        while start < text.endIndex {
            let end = text.index(after: start)
            let original = text[start..<end]
            let scalars = original.unicodeScalars
            if let base = scalars.first, EngineGlyph.bases.contains(base),
               scalars.dropFirst().allSatisfy(EngineGlyph.isMark) {
                if let spaceStart {
                    slices.append(InputSlice(original: text[spaceStart..<start], scalar: " ", hasManualMarks: false))
                }
                spaceStart = nil
                slices.append(InputSlice(original: original, scalar: base, hasManualMarks: !scalars.dropFirst().isEmpty))
            } else if scalars.first == " ", scalars.dropFirst().isEmpty, !slices.isEmpty {
                if spaceStart == nil { spaceStart = start }
            } else {
                guard flushRun() else { return nil }
                if let spaceStart { appendOriginal(text[spaceStart..<start]) }
                spaceStart = nil
                appendOriginal(original)
            }
            start = end
        }
        guard flushRun() else { return nil }
        if let spaceStart { appendOriginal(text[spaceStart..<text.endIndex]) }

        let rawBases = Self.nonVowelScalars(in: text)
        guard rawBases.elementsEqual(Self.nonVowelScalars(in: full)),
              rawBases.elementsEqual(Self.nonVowelScalars(in: internalOnly)) else { return nil }
        return VocalizedForms(raw: text, full: full, internalOnly: internalOnly)
    }

    private struct InputSlice {
        let original: Substring
        let scalar: Unicode.Scalar
        let hasManualMarks: Bool
    }

    private static func nonVowelScalars(in text: String) -> LazyFilterSequence<String.UnicodeScalarView> {
        text.unicodeScalars.lazy.filter { !EngineGlyph.isMark($0) }
    }

    private func shape(_ plain: [Unicode.Scalar]) -> [[Unicode.Scalar]]? {
        // Each entry is one BMP base or U+0020, so its position is also its UTF-16 offset.
        let buffer = String(String.UnicodeScalarView(plain))
        let attributed = NSAttributedString(string: buffer, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTLanguageAttributeName as String): "ar"
        ])
        let line = CTLineCreateWithAttributedString(attributed)
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun], !runs.isEmpty else { return nil }
        var clusters = Array(repeating: [EngineGlyph](), count: plain.count)

        for run in runs {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            // AppKit and UIKit may wrap this face in a different descriptor. Compare the
            // backing CGFont so that every ID is decoded only against the pinned face.
            guard let value = attributes[kCTFontAttributeName],
                  CFGetTypeID(value as CFTypeRef) == CTFontGetTypeID() else { return nil }
            let face = CTFontCopyGraphicsFont(value as! CTFont, nil)
            guard CFEqual(face, graphicsFont) else { return nil }

            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { return nil }
            var ids = [CGGlyph](repeating: 0, count: count)
            var offsets = [CFIndex](repeating: -1, count: count)
            let range = CFRange(location: 0, length: count)
            CTRunGetGlyphs(run, range, &ids)
            CTRunGetStringIndices(run, range, &offsets)

            let rightToLeft = CTRunGetStatus(run).contains(.rightToLeft)
            var previousOffset: Int?
            for position in ids.indices {
                let index = rightToLeft ? count - position - 1 : position
                let offset = offsets[index]
                let id = Int(ids[index])
                guard clusters.indices.contains(offset), glyphs.indices.contains(id),
                      let glyph = glyphs[id],
                      offset == previousOffset || clusters[offset].isEmpty else { return nil }
                clusters[offset].append(glyph)
                previousOffset = offset
            }
        }
        return EngineGlyph.resolve(clusters, for: plain)
    }
}

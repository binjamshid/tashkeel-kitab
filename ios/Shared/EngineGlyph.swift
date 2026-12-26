enum EngineGlyph {
    case base(Unicode.Scalar)
    case alefModifier(Unicode.Scalar, vowel: Unicode.Scalar?)
    case marks([Unicode.Scalar])
    case lamLamHeh
    case fehLamLamHeh
    case space

    // Keep this alphabet and the mark mappings in sync with scripts/eval_font.py.
    static let bases = Set("ابتثجحخدذرزسشصضطظعغفقكلمنهوىيءآأؤإئة".unicodeScalars)
    static let markNames: [String: String] = [
        "uni064B": "\u{064B}",
        "uni064C": "\u{064C}",
        "uni064C.sixNine": "\u{064C}",
        "uni064D": "\u{064D}",
        "uni064D.lowered": "\u{064D}",
        "uni064E": "\u{064E}",
        "uni064F": "\u{064F}",
        "uni064F.filled": "\u{064F}",
        "uni064F.short": "\u{064F}",
        "uni0650": "\u{0650}",
        "uni0650.lowered": "\u{0650}",
        "uni0651": "\u{0651}",
        "uni0651064B": "\u{0651}\u{064B}",
        "uni0651064C": "\u{0651}\u{064C}",
        "uni0651064C.sixNine": "\u{0651}\u{064C}",
        "uni0651064D": "\u{0651}\u{064D}",
        "uni0651064E": "\u{0651}\u{064E}",
        "uni0651064F": "\u{0651}\u{064F}",
        "uni0651064F.filled": "\u{0651}\u{064F}",
        "uni0651064F.short": "\u{0651}\u{064F}",
        "uni06510650": "\u{0651}\u{0650}",
        "uni0652": "\u{0652}",
        "uni0652.downOpen": "\u{0652}",
        "uni0652.leftOpen": "\u{0652}",
        "uni0654064E": "\u{064E}",
        "uni0654064F": "\u{064F}",
        "uni0654064F.filled": "\u{064F}",
        "uni0654064F.short": "\u{064F}",
        "uni0670": "\u{0670}",
        "uni0670.large": "\u{0670}",
        "uni0670.isol": "\u{0670}",
        "uni0670.lellah": "\u{0670}",
        "uni06510670": "\u{0651}\u{0670}"
    ]

    private static let baseSuffixes: Set<Substring> = [
        "", "fina", "fina.hooked", "fina.knottedHigh", "fina.noDots", "fina.postLamIni",
        "fina.postLamIni.small", "fina.postLamMed", "fina.postLamMed.small", "fina.sindhi",
        "fina.small", "init", "init.hooked", "init.noDots", "init.preAlef", "knotted", "lellah",
        "medi", "medi.hooked", "medi.knottedHigh", "medi.noDots", "medi.preAlef", "noDots",
        "sen", "sindhi", "small"
    ]

    private static let shadda: Unicode.Scalar = "\u{0651}"
    private static let dagger: Unicode.Scalar = "\u{0670}"
    private static let kasra: Unicode.Scalar = "\u{0650}"
    private static let fatha: Unicode.Scalar = "\u{064E}"
    private static let sukun: Unicode.Scalar = "\u{0652}"

    init?(name: String) {
        if let marks = Self.markNames[name] {
            if name.hasPrefix("uni0654064") {
                self = .alefModifier("أ", vowel: marks.unicodeScalars.first)
            } else {
                self = .marks(Array(marks.unicodeScalars))
            }
            return
        }

        switch name {
        case "space": self = .space
        case "uni0653", "uni0653.small": self = .alefModifier("آ", vowel: nil)
        case "uni0654": self = .alefModifier("أ", vowel: nil)
        case "uni0655": self = .alefModifier("إ", vowel: nil)
        case "uni064406440647", "uni064406440647.alt": self = .lamLamHeh
        case "uni0641064406440647", "uni0641064406440647.alt": self = .fehLamLamHeh
        default:
            // The font's lam-alef uses preAlef and postLam base glyphs at distinct offsets.
            let parts = name.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
            guard let stem = parts.first, stem.utf8.count == 7, stem.hasPrefix("uni"),
                  Self.baseSuffixes.contains(parts.count == 2 ? parts[1] : ""),
                  let code = UInt32(stem.dropFirst(3), radix: 16), let scalar = Unicode.Scalar(code),
                  Self.bases.contains(scalar) else { return nil }
            self = .base(scalar)
        }
    }

    static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        (0x064B...0x0652).contains(scalar.value) || scalar == dagger
    }

    static func isInternalEnding(_ scalar: Unicode.Scalar) -> Bool {
        scalar == shadda || scalar == dagger
    }

    static func resolve(_ clusters: [[Self]], for plain: [Unicode.Scalar]) -> [[Unicode.Scalar]]? {
        guard plain.count == clusters.count else { return nil }
        var result = Array(repeating: [Unicode.Scalar](), count: plain.count)
        var offset = 0

        while offset < plain.count {
            let cluster = clusters[offset]
            let expected = plain[offset]
            if expected == " " {
                guard cluster.count == 1, case .space = cluster[0] else { return nil }
                offset += 1
                continue
            }

            var anchor: Self?
            var modifier: Unicode.Scalar?
            var marks: [[Unicode.Scalar]] = []
            for glyph in cluster {
                switch glyph {
                case .base, .lamLamHeh, .fehLamLamHeh:
                    guard anchor == nil else { return nil }
                    anchor = glyph
                case let .alefModifier(base, vowel):
                    guard modifier == nil else { return nil }
                    modifier = base
                    if let vowel { marks.append([vowel]) }
                case let .marks(scalars):
                    marks.append(scalars)
                case .space:
                    return nil
                }
            }

            switch anchor {
            case let .base(actual):
                if let modifier {
                    guard actual == "ا", modifier == expected else { return nil }
                } else {
                    guard actual == expected else { return nil }
                }
                result[offset] = normalize(marks.joined())
                offset += 1
            case .lamLamHeh, .fehLamLamHeh:
                guard modifier == nil else { return nil }
                let hasFeh: Bool
                if case .fehLamLamHeh = anchor { hasFeh = true } else { hasFeh = false }
                let spelling = (hasFeh ? "فلله" : "لله").unicodeScalars
                let end = offset + spelling.count
                guard end <= plain.count, plain[offset..<end].elementsEqual(spelling),
                      clusters[(offset + 1)..<end].allSatisfy(\.isEmpty) else { return nil }
                if hasFeh {
                    // The evaluator defines no mark distribution for this four-base ligature.
                    guard marks.isEmpty else { return nil }
                } else {
                    let preceding = offset > 0 ? plain[offset - 1] : nil
                    guard let assigned = lamLamHehMarks(marks, preceding: preceding) else { return nil }
                    result.replaceSubrange(offset..<end, with: assigned)
                }
                offset = end
            default:
                return nil
            }
        }
        return result
    }

    private static func lamLamHehMarks(
        _ groups: [[Unicode.Scalar]], preceding: Unicode.Scalar?
    ) -> [[Unicode.Scalar]]? {
        // Match the evaluator's left-to-right assignment over the logical glyph order.
        var firstLam: [Unicode.Scalar] = []
        var secondLam: [Unicode.Scalar] = []
        var heh: [Unicode.Scalar] = []
        for group in groups {
            if group.contains(shadda), secondLam.isEmpty {
                secondLam = group
            } else if group == [dagger], !secondLam.isEmpty, heh.isEmpty, !secondLam.contains(dagger) {
                secondLam = normalize(secondLam + group)
            } else if secondLam.isEmpty, group == [kasra], let preceding, preceding != "ا" {
                guard firstLam.isEmpty else { return nil }
                firstLam = group
            } else {
                guard heh.isEmpty else { return nil }
                heh = group
            }
        }
        return [firstLam, secondLam, heh]
    }

    private static func normalize<S: Sequence>(_ marks: S) -> [Unicode.Scalar] where S.Element == Unicode.Scalar {
        var hasShadda = false
        var hasDagger = false
        var vowel: Unicode.Scalar?
        for mark in marks {
            switch mark {
            case shadda: hasShadda = true
            case dagger: hasDagger = true
            default: vowel = mark
            }
        }
        if hasDagger {
            if hasShadda { return [shadda, fatha, dagger] }
            return vowel == fatha ? [fatha, dagger] : [dagger]
        }
        if hasShadda, vowel == sukun { vowel = nil }
        var result = hasShadda ? [shadda] : []
        if let vowel { result.append(vowel) }
        return result
    }
}

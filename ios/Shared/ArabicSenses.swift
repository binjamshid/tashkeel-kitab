import Foundation

/// Local readings of unquoted prose. Neighbours are always inspected in the
/// original parse, so a guessed sense cannot become evidence for another guess.
enum ArabicSenses {
    private typealias Decision = ArabicGrammar.Decision
    private typealias Mark = Unicode.Scalar
    private static let vowels = Set("ًٌٍَُِْ".unicodeScalars)
    private static let letters = Set("ابتثجحخدذرزسشصضطظعغفقكلمنهوىيءآأؤإئة".unicodeScalars)
    private static let doubled: Mark = "\u{0651}"

    private struct Word {
        var bare = ""
        var marks = [[Mark]]()

        init?(_ word: String) {
            for s in word.unicodeScalars {
                if letters.contains(s) {
                    guard marks.count < 128 else { return nil }
                    bare.unicodeScalars.append(s)
                    marks.append([])
                } else if !marks.isEmpty, s == doubled || vowels.contains(s) {
                    let i = marks.count - 1
                    guard !marks[i].contains(s), s == doubled || vowel(i) == nil else { return nil }
                    marks[i].append(s)
                } else {
                    return nil
                }
            }
            if marks.isEmpty { return nil }
        }

        func vowel(_ i: Int) -> Mark? { marks[i].first(where: vowels.contains) }
        var ending: Mark? { vowel(marks.count - 1) }
        var definite: Bool { bare.hasPrefix("ال") }
        var key: String { definite ? String(bare.dropFirst(2)) : bare }

        /// Keep the exact supplied scalar order. Never append a second vowel.
        func overlay(_ candidate: Word) -> String? {
            guard candidate.bare == bare else { return nil }
            var result = ""
            for (i, base) in bare.unicodeScalars.enumerated() {
                let proposed = candidate.marks[i]
                guard marks[i].allSatisfy(proposed.contains) else { return nil }
                result.unicodeScalars.append(base)
                result.unicodeScalars.append(contentsOf: marks[i])
                result.unicodeScalars.append(contentsOf: proposed.filter { !marks[i].contains($0) })
            }
            return result
        }
    }

    private enum Sense: String {
        case knowledge = "عِلْم"
        case banner = "عَلَم"
        case knew = "عَلِمَ"
        case known = "عُلِمَ"
        case taught = "عَلَّمَ"
        case king = "مَلِك"
        case sovereignty = "مُلْك"
        case angel = "مَلَك"
        case property = "مِلْك"
        case owned = "مَلَكَ"
        case hair = "شَعْر"
        case verse = "شِعْر"
        case felt = "شَعَرَ"
        case land = "بَرّ"
        case kindness = "بِرّ"
        case wheat = "بُرّ"
        case books = "كُتُب"
        case wrote = "كَتَبَ"
        case written = "كُتِبَ"
        case contract = "عَقْد"
        case necklace = "عِقْد"
        case knots = "عُقَد"
        case held = "عَقَدَ"
        case faith = "دِين"
        case debt = "دَيْن"

        var verb: Bool { rawValue.unicodeScalars.last == "\u{064E}" }
        var passive: Bool { self == .known || self == .written }
        var pattern: String? {
            switch self {
            case .knowledge, .property, .verse, .necklace: return "فِعْل"
            case .hair, .contract, .debt: return "فَعْل"
            case .sovereignty: return "فُعْل"
            case .banner: return "فَعَل"
            case .king: return "فَعِل"
            case .books: return "فُعُل"
            case .knots: return "فُعَل"
            case .knew: return "فَعِلَ"
            case .known, .written: return "فُعِلَ"
            case .wrote, .held, .felt, .owned: return "فَعَلَ"
            case .taught: return "فَعَّلَ"
            default: return nil
            }
        }

        var meaning: (ar: String, en: String) {
            switch self {
            case .knowledge: return ("المعرفة أو التخصص", "knowledge or a discipline")
            case .banner: return ("الراية", "a flag")
            case .knew: return ("معرفة الفاعل بالأمر", "someone learning a fact")
            case .known: return ("ظهور الخبر من غير تسمية من علمه", "a fact becoming known")
            case .taught: return ("التعليم", "teaching")
            case .king: return ("الحاكم", "a ruler")
            case .sovereignty: return ("السلطان والحكم", "sovereignty")
            case .angel: return ("أحد الملائكة", "an angel")
            case .property: return ("الشيء المملوك", "property")
            case .owned: return ("التملّك", "taking possession")
            case .hair: return ("شعر الجسم", "hair")
            case .verse: return ("الكلام الموزون", "poetry")
            case .felt: return ("الإحساس", "feeling")
            case .land: return ("اليابسة", "dry land")
            case .kindness: return ("الإحسان", "kindness")
            case .wheat: return ("القمح", "wheat")
            case .books: return ("جمع كتاب", "books")
            case .wrote: return ("قيام الفاعل بالكتابة", "someone writing")
            case .written: return ("وقوع الكتابة على المذكور", "something being written")
            case .contract: return ("الاتفاق", "an agreement")
            case .necklace: return ("القلادة أو مدة عشر سنوات", "a necklace or a decade")
            case .knots: return ("جمع عُقْدة", "knots")
            case .held: return ("تنظيم لقاء", "holding a meeting")
            case .faith: return ("المعتقد", "religious belief")
            case .debt: return ("المال المستحق", "money owed")
            }
        }
    }

    private static let families: [String: [Sense]] = [
        "علم": [.knowledge, .banner, .knew, .known, .taught],
        "ملك": [.king, .sovereignty, .angel, .property, .owned],
        "شعر": [.hair, .verse, .felt], "بر": [.land, .kindness, .wheat],
        "كتب": [.books, .wrote, .written], "عقد": [.contract, .necklace, .knots, .held],
        "دين": [.faith, .debt],
    ]

    /// Split only at parser-confirmed boundaries. In particular the ك of كتب
    /// and the ب of بر cannot be detached merely because they resemble particles.
    private struct Host {
        let source: Word
        let base: Word
        let key: String
        let start: Int
        let end: Int
        let article: Bool
        let nounOnly: Bool

        init?(_ word: Word, _ d: Decision) {
            guard let parsed = Word(d.reading), parsed.bare == word.bare,
                d.cuts.count < word.marks.count,
                d.cuts.allSatisfy({ $0 > 0 && $0 < word.marks.count }),
                d.carrier.map({ word.marks.indices.contains($0) }) ?? true
            else { return nil }
            let cuts = [0] + d.cuts + [word.marks.count]
            guard zip(cuts, cuts.dropFirst()).allSatisfy({ $0 < $1 }) else { return nil }
            for (lo, hi) in zip(cuts, cuts.dropFirst()) {
                let stem = String(word.bare.dropFirst(lo).prefix(hi - lo))
                guard families[stem] != nil else { continue }
                let prefix = String(word.bare.prefix(lo))
                let conj = prefix.first == "و" || prefix.first == "ف"
                let rest = String(prefix.dropFirst(conj ? 1 : 0))
                let definite = rest.hasSuffix("ال") || rest == "لل"
                guard ["", "ال", "بال", "كال", "لل", "ب", "ك", "ل"].contains(rest),
                    !definite || hi == word.marks.count,
                    hi == word.marks.count || d.pos == "اسم",
                    d.carrier == nil || d.carrier == hi - 1
                else { continue }
                source = word
                base = parsed
                key = stem
                start = lo
                end = hi - 1
                article = definite
                nounOnly = !rest.isEmpty || hi < word.marks.count || d.role == "اسم مجرور" || d.role == "مضاف إليه"
                return
            }
            return nil
        }

        func render(_ sense: Sense, ending: Mark?, keepAffixes: Bool = false) -> String? {
            guard let stem = Word(sense.rawValue), stem.bare == key, !sense.verb || !nounOnly else { return nil }
            // Gloss the displayed stem even when another provider has
            // supplied a vowel on alif al-waṣl or a different suffix vowel.
            var form = keepAffixes ? source : base
            for j in stem.marks.indices { form.marks[start + j] = stem.marks[j] }
            if article, ["شعر", "دين"].contains(key) { form.marks[start].insert(doubled, at: 0) }
            if !sense.verb, let ending { form.marks[end].append(ending) }
            return source.overlay(form)
        }
    }

    /// Explain only an unambiguous fully specified stem. Case and the
    /// pronunciation of an attached pronoun are not evidence of word sense.
    static func gloss(_ reading: String, decision: ArabicGrammar.Decision) -> (ar: String, en: String)? {
        guard let word = Word(reading), let host = Host(word, decision),
              let options = families[host.key] else { return nil }
        let matches = options.filter { sense in
            guard let rendered = host.render(sense, ending: word.vowel(host.end), keepAffixes: true) else { return false }
            return rendered == reading
        }
        return matches.count == 1 ? matches[0].meaning : nil
    }

    private static func group(_ words: String) -> Set<String> {
        Set(words.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    private static let people = group(
        """
        طالب طالبة طلاب تلميذ طفل رجل بنت ولد شاب فتاة أم أب أستاذ معلم معلمة مدرس مدير عميد رئيس موظف
        حارس ضابط جندي قائد وزير أمير طبيب مريض مهندس عالم باحث باحثة مؤرخ مؤلف كاتب محرر صحفي شاعر قارئ
        محام قاض تاجر فلاح خباز حلاق صياد وفد مجلس فريق لجنة شركة جامعة مدرسة حكومة خالد محمد أحمد زيد
        """)
    private static let facts = group(
        "خبر نبأ أمر حقيقة سبب نتيجة سر موعد قرار تفاصيل جواب نتائج معلومات أن أنه أنها بأن بأنه بأنها")
    private static let texts = group(
        "رسالة مقال تقرير نص كتاب جواب خطاب بحث طلب قصة درس مذكرة مقالا تقريرا كتابا بحثا درسا")
    private static let disciplines = group(
        "نحو صرف بلاغة لغة أدب تاريخ جغرافيا حساب رياضيات هندسة فلك طب نفس اجتماع منطق فيزياء كيمياء أحياء حاسوب اقتصاد قانون نبات وراثة"
    )
    private static let emotions = group(
        "بالقلق بالخوف بالفرح بالسعادة بالتعب بالبرد بالحر بالألم بالجوع بالعطش بالراحة بالحزن بالندم بالدوار بالمرض")
    private static let meetings = group("اجتماع اجتماعا مؤتمر مؤتمرا جلسة لقاء ندوة اجتماعهم جلسته")
    private static let prepositions = group("في على إلى من عن")
    private static let writing = group(
        "قرأ قرأت قرأنا يقرأ تقرأ قراءة طالع طالعت يطالع تصفح تصفحت استعار استعرت اقتنى اقتنيت اقتناء")
    private static let flying = group("رفرف يرفرف خفق يخفق مرفوع منكوس")
    private static let actions: [Sense: Set<String>] = [
        .banner: group("رفع رفعت رفعنا يرفع ترفع نكس نكست ينكس لوح يلوح تعليق سارية ألوان"),
        .knowledge: group(
            "طلب طلبت يطلب طالب طلاب تحصيل اكتساب اكتسب يكتسب نشر ينشر تعلم يتعلم درس يدرس دراسة أهل طلبة"),
        .king: group("توج توجوا تتويج بايع بايعوا مبايعة قابل استقبل خاطب عرش تاج"),
        .sovereignty: group("ورث يرث تولى يتولى زوال دوام انتقال"),
        .hair: group("غسل غسلت يغسل قص قصت يقص حلق يحلق مشط مشطت تمشيط تسريح جفف صبغ تساقط نمو شامبو خصلة خصل"),
        .verse: group("نظم ينظم ألقى يلقي إلقاء أنشد ينشد إنشاد حفظ يحفظ تذوق نقد أوزان بحور قوافي رواية").union(
            writing),
        .wheat: group("طحن يطحن طحنوا حصاد حصد زرع حبوب دقيق سنابل"),
        .kindness: group("أعمال وجوه أبواب سبل"),
        .land: group("يابسة شاطئ"),
        .books: writing.union(group("مؤلف رف رفوف فهرس مجموعة اقتناء استعارة مطالعة مكتبة بائع طباعة")),
        .contract: group("وقع وقعت توقيع إبرام أبرم أبرمت فسخ فسخت يفسخ تجديد بنود شروط مدة وثيقة إنهاء"),
        .necklace: group("لبست ارتدت تزينت قلادة حبات خرز"),
        .debt: group("سدد يسدد سداد تسديد قضاء تراكم استحقاق مبلغ اقترض"),
        .faith: group("اعتنق يعتنق اعتناق تعاليم أصول شعائر حرية"),
    ]
    private static let modifiers: [Sense: Set<String>] = [
        .banner: group("وطني مرفوع منكوس مخطط دولة وطن بلادي بلاده بلدان"),
        .knowledge: disciplines.union(group("نافع طبي شرعي تجريبي يقين مسبق بالنحو بالأمر بذلك")),
        .king: group("عادل ظالم حاكم متوج راحل"),
        .angel: group("موت وحي"),
        .property: group("خاص شخصي مشاع"),
        .hair: group("رأس لحية حاجبين جعد مجعد ناعم أشقر أسود كثيف مستعار متقصف"),
        .verse: group("جاهلي عمودي نبطي فصيح غنائي موزون حر ملحمي معاصر"),
        .land: group("والبحر والجو وبحرا وبحر والبحار"),
        .kindness: group("والدين أم أب والد والدة بوالديه بالوالدين بوالدته"),
        .wheat: group("والشعير والذرة"),
        .books: disciplines.union(group("علوم مفيدة نافعة نادرة مطبوعة مدرسية جديدة قديمة كثيرة متنوعة متخصصة")),
        .contract: group("عمل بيع شراء إيجار زواج نكاح تأمين توريد مقاولة مبرم ملزم قانوني"),
        .necklace: group("لؤلؤ ذهب فضة ألماس ماس فريد مرصع ماسي لؤلؤي"),
        .knots: group("متشابكة نفسية عصبية لمفاوية معقدة"),
        .faith: group("إسلام سماوي إسلامي مسيحي"),
        .debt: group("مستحق عام خارجي متراكم مؤجل"),
    ]

    private enum Cue {
        case action, modifier, subject, argument, patient, nominal, spelling

        var reason: (ar: String, en: String) {
            switch self {
            case .action: return ("دلالة العامل أو المضاف السابق", "The preceding action or construct head")
            case .modifier: return ("دلالة ما يلي الكلمة", "The following description or complement")
            case .subject: return ("الفعل المسند إلى الاسم", "The action attributed to the noun")
            case .argument: return ("الفاعل وما تعلق بالفعل", "The subject and the verb’s complement")
            case .patient: return ("رفع الاسم الدال على ما وقع عليه الفعل", "The marked nominative patient")
            case .nominal: return ("موقع الاسم في التركيب", "The noun position")
            case .spelling: return ("الحركات المكتوبة", "The supplied marks")
            }
        }
    }

    private static func evidence(
        at i: Int, host: Host, family: [Sense], words: [Word?],
        decisions: [Decision]
    ) -> [Sense: Cue] {
        func at(_ j: Int) -> Word? { words.indices.contains(j) ? words[j] : nil }
        let current = decisions[i]
        let left = at(i - 1)
        let right = at(i + 1)
        let next = right?.key ?? ""
        let prior = left?.key ?? ""
        var result = [Sense: Cue]()
        // Cross one intervening word only for a parsed subject or a known
        // participant between an action and its object. Never skip a barrier.
        let priorSubject =
            left != nil && i >= 2 && people.contains(prior)
            && (decisions[i - 1].role == "فاعل" && decisions[i - 1].governor == i - 2
                || left?.definite == true && left?.ending != "َ" && left?.ending != "ِ")
        let unparsedAction =
            priorSubject && !decisions[i - 2].hasResolvedRole
            && current.role == "خبر" && current.governor == i - 1
        let linked = priorSubject && (current.governor == i - 2 || current.governor == nil || unparsedAction)
        let action = linked ? at(i - 2)?.bare ?? "" : left?.bare ?? ""
        let nounSlot = host.nounOnly || prepositions.contains(left?.bare ?? "")
        for sense in family where !sense.verb {
            if actions[sense]?.contains(action) == true && (linked || left?.definite == false)
                && (!host.article || host.start == 2)
            {
                result[sense] = .action
            }
            if modifiers[sense]?.contains(next) == true,
                !host.article || right?.definite == true || next.hasPrefix("و") || next.hasPrefix("ب")
            {
                result[sense] = .modifier
            }
        }
        if host.key == "علم", flying.contains(left?.bare ?? "") || flying.contains(right?.bare ?? "") {
            result[.banner] = .subject
        }
        if host.key == "كتب", nounSlot || ["هذه", "تلك"].contains(left?.bare ?? "") {
            result[.books] = .nominal
        }
        guard !nounSlot, let right, !right.bare.hasPrefix("وال") else { return result }
        let hasAgent = people.contains(next) && right.ending != "ِ" && right.ending != "َ"
        let complement = hasAgent ? at(i + 2) : right
        let object = complement?.key ?? ""
        let objectBare = complement?.bare ?? ""
        let previousTopic = people.contains(prior) && left?.definite == true && decisions[i - 1].role == "مبتدأ"
        let agent = hasAgent || previousTopic
        let patient =
            !agent && right.definite && right.ending == "ُ"
            && decisions[i + 1].governor == i && at(i + 2) == nil
        switch host.key {
        case "علم":
            if agent && facts.contains(object) { result[.knew] = .argument }
            if patient && facts.contains(next) { result[.known] = .patient }
        case "كتب":
            if agent && texts.contains(object) { result[.wrote] = .argument }
            if patient && texts.contains(next) { result[.written] = .patient }
        case "شعر":
            if emotions.contains(objectBare) || agent && ["أن", "أنه", "بأن"].contains(objectBare) {
                result[.felt] = .argument
            }
        case "عقد":
            if agent && meetings.contains(object) { result[.held] = .argument }
        case "ملك":
            if agent && ["بيتا", "منزلا", "عقارا", "أرضا", "سيارة"].contains(objectBare) { result[.owned] = .argument }
        default: break
        }
        return result
    }

    static func refine(_ words: [String], decisions: [ArabicGrammar.Decision]) -> [ArabicGrammar.Decision] {
        guard !words.isEmpty, words.count == decisions.count else { return decisions }
        let tokens = words.map { Word($0) }
        var children = Array(repeating: 0, count: words.count)
        for decision in decisions {
            if let head = decision.governor, words.indices.contains(head) { children[head] += 1 }
        }
        var output = decisions
        for i in words.indices {
            let d = decisions[i]
            guard let token = tokens[i], token.marks.count <= 12,
                !d.cuts.isEmpty || families[token.bare] != nil,
                d.governor.map({ $0 != i && words.indices.contains($0) }) ?? true,
                let host = Host(token, d), let family = families[host.key]
            else { continue }
            // A prior repair of a dependent owns its attachment and ending.
            guard output[i].governor == d.governor, output[i].role == d.role else { continue }
            // A marked form-II verb already has its own valency in the parser.
            if host.key == "علم", token.marks[host.start + 1].contains(doubled) { continue }
            let cues = evidence(at: i, host: host, family: family, words: tokens, decisions: decisions)
            let existingNoun = d.pos == "اسم"
            let supplied = token.vowel(host.end)
            let ending = existingNoun ? host.base.vowel(host.end) : supplied
            let candidates: [(Sense, String)] = family.compactMap { sense in
                guard let form = host.render(sense, ending: ending) else { return nil }
                return (sense, form)
            }
            guard !candidates.isEmpty else { continue }
            let supported = candidates.filter { cues[$0.0] != nil }
            let conflict = cues.count > 1 || !cues.isEmpty && supported.isEmpty
            let selected = supported.count == 1 ? supported.first : nil
            let unique = candidates.count == 1 && (!host.nounOnly || host.key != "كتب")
            guard !conflict, let choice = selected ?? (unique ? candidates.first : nil) else {
                if candidates.count > 1 || conflict {
                    var review = d
                    review.uncertain = true
                    review.alternatives = candidates.map { $0.1 }.filter { $0 != d.reading }
                    review.reason =
                        conflict
                        ? "تتعارض قرائن المعنى أو الضبط المكتوب. راجع القراءة."
                        : "يحتمل الرسم أكثر من معنى ولا يكفي السياق للترجيح."
                    review.reasonEN =
                        conflict
                        ? "Context or supplied marks disagree. Review the reading."
                        : "The spelling has several readings and the context does not distinguish them."
                    output[i] = review
                }
                continue
            }
            let sense = choice.0
            let cue = cues[sense] ?? .spelling
            var refined = d
            refined.reading = choice.1
            refined.pattern = sense.pattern
            refined.alternatives = []
            if cue == .action, d.role == "خبر" {
                // An unknown action may have left a topic/predicate fallback.
                // Its lexical evidence cannot validate that case assignment.
                refined.uncertain = true
            }
            if sense.verb {
                guard perfect(&refined, sense: sense, at: i, children: children[i], words: tokens, output: &output)
                else { continue }
            } else if !existingNoun {
                guard
                    nominal(
                        &refined, host: host, sense: sense, at: i, children: children[i], words: tokens, output: &output
                    )
                else { continue }
            }
            // Keep the parser's reason for the case or voice, separate from
            // the lexical reason. A strong sense never cancels a case warning.
            refined.reason += " القرينة هي \(cue.reason.ar)، والأرجح أن المراد \(sense.meaning.ar)."
            refined.reasonEN += " \(cue.reason.en) favors \(sense.meaning.en)."
            output[i] = refined
        }
        return output
    }

    private static func perfect(
        _ d: inout Decision, sense: Sense, at i: Int, children: Int,
        words: [Word?], output: inout [Decision]
    ) -> Bool {
        let knownVerb = d.pos.hasPrefix("فعل ماض")
        guard knownVerb || !d.hasResolvedRole else { return false }
        let passive = sense.passive
        let unresolved = d.state == "غير محسوم"
        if knownVerb && passive != d.pos.contains("للمجهول") {
            // Change the voice only together with its overt subject. A
            // nominative vowel is shared by both roles and needs no rewriting.
            let j = i + 1
            guard words.indices.contains(j), output[j].governor == i, output[j].state == "مرفوع",
                output[j].role == (passive ? "فاعل" : "نائب فاعل"),
                children == 1
            else { return false }
            output[j].role = passive ? "نائب فاعل" : "فاعل"
            output[j].roleEN = passive ? "Passive subject" : "Subject"
            output[j].reason = passive ? "ناب عن الفاعل بعد الفعل المبني للمجهول." : "أُسند إليه الفعل المبني للمعلوم."
            output[j].reasonEN = passive ? "It is the subject of the passive verb." : "It performs the action."
        }
        // Unknown perfects previously broke the clause. Reattach only an
        // independently nominative actor, never an object or an oblique.
        let actor = i + 1
        if !knownVerb, !passive, words.indices.contains(actor),
            let word = words[actor], people.contains(word.key),
            output[actor].role == "مبتدأ", output[actor].governor == nil,
            output[actor].state == "مرفوع"
        {
            output[actor].role = "فاعل"
            output[actor].roleEN = "Subject"
            output[actor].governor = i
            output[actor].reason = "أُسند إليه الفعل السابق."
            output[actor].reasonEN = "The preceding verb has this subject."
        }
        d.pos = passive ? "فعل ماض مبني للمجهول" : "فعل ماض"
        d.posEN = passive ? "Passive perfect" : "Perfect verb"
        d.role = d.pos
        d.roleEN = d.posEN
        d.state = "مبني"
        d.stateEN = "Indeclinable"
        d.sign = "الفتحة الظاهرة"
        d.signEN = "Visible fatḥa"
        d.carrier = nil
        d.reason = passive ? "لم يُذكر الفاعل." : "يدل الفعل على حدث مضى."
        d.reasonEN = passive ? "The agent is unstated." : "The perfect describes a past event."
        d.uncertain = !knownVerb || unresolved
        return true
    }

    /// A lexical noun can displace a tentative perfect. Limit repairs to a
    /// contiguous construct or a demonstrative with a nonhuman plural predicate.
    private static func nominal(
        _ d: inout Decision, host: Host, sense: Sense, at i: Int, children: Int,
        words: [Word?], output: inout [Decision]
    ) -> Bool {
        let j = i + 1
        let next = words.indices.contains(j) ? words[j] : nil
        let previous = i > 0 ? words[i - 1]?.bare : nil
        let construct =
            next.map { word in
                !host.article && host.end + 1 == host.source.marks.count
                    && word.definite && (word.ending == nil || word.ending == "ِ")
                    && output[j].pos == "اسم" && output[j].carrier == word.marks.count - 1
                    && !word.bare.hasSuffix("ين") && !word.bare.hasSuffix("ان") && !word.bare.hasSuffix("ون")
            } ?? false
        let descriptor =
            next.map { word in
                sense == .books && ["هذه", "تلك"].contains(previous ?? "") && output[i - 1].role == "مبتدأ"
                    && !word.definite && word.bare.hasSuffix("ة") && modifiers[.books]?.contains(word.bare) == true
                    && output[j].carrier == word.marks.count - 1
            } ?? false
        guard !d.hasResolvedRole || d.pos.hasPrefix("فعل ماض") else { return false }
        guard children == 0 || children == 1 && (construct || descriptor) && output[j].governor == i else {
            return false
        }
        var mark = host.source.vowel(host.end)
        if descriptor {
            mark = "ٌ"
            d.governor = i - 1
            d.carrier = host.end
            d.role = "خبر"
            d.roleEN = "Predicate"
            d.state = "مرفوع"
            d.stateEN = "Nominative"
            d.sign = "الضمة الظاهرة"
            d.signEN = "Visible ḍamma"
            d.reason = "أخبر بالجمع عن اسم الإشارة."
            d.reasonEN = "The plural noun is the predicate of the demonstrative."
            d.uncertain = false
        }
        if construct, let previous, prepositions.contains(previous) || writing.contains(previous) {
            let prep = prepositions.contains(previous)
            let direct = ["قرأت", "قرأنا", "طالعت", "تصفحت", "استعرت", "اقتنيت"].contains(previous)
            if prep || direct {
                mark = prep ? "ِ" : "َ"
                d.governor = i - 1
                d.carrier = host.end
                d.role = prep ? "اسم مجرور" : "مفعول به"
                d.roleEN = prep ? "Object of a preposition" : "Direct object"
                d.state = prep ? "مجرور" : "منصوب"
                d.stateEN = prep ? "Genitive" : "Accusative"
                d.sign = prep ? "الكسرة الظاهرة" : "الفتحة الظاهرة"
                d.signEN = prep ? "Visible kasra" : "Visible fatḥa"
                d.reason = prep ? "جرّه حرف الجر وهو مضاف." : "وقع عليه فعل القراءة أو الاقتناء وهو مضاف."
                d.reasonEN =
                    prep ? "A preposition governs this construct head." : "The verb takes this construct as its object."
                d.uncertain = false
            }
        }
        if d.carrier == nil {
            d.governor = nil
            d.role = "غير محسوم"
            d.state = d.role
            d.sign = d.role
            d.roleEN = "Unresolved"
            d.stateEN = d.roleEN
            d.signEN = d.roleEN
            d.uncertain = true
            d.reason = "لم يتضح موقع الاسم الإعرابي."
            d.reasonEN = "The noun’s syntactic role is unresolved."
        }
        guard let reading = host.render(sense, ending: mark) else { return false }
        d.reading = reading
        d.pos = "اسم"
        d.posEN = "Noun"
        if construct || descriptor {
            guard let next, var dependent = Word(output[j].reading), dependent.bare == next.bare else { return false }
            let last = dependent.marks.count - 1
            dependent.marks[last].removeAll(where: vowels.contains)
            dependent.marks[last].append(descriptor ? "ٌ" : "ِ")
            guard let form = next.overlay(dependent) else { return false }
            output[j].reading = form
            output[j].role = descriptor ? "نعت" : "مضاف إليه"
            output[j].roleEN = descriptor ? "Attributive adjective" : "Construct complement"
            output[j].governor = i
            output[j].state = descriptor ? "مرفوع" : "مجرور"
            output[j].stateEN = descriptor ? "Nominative" : "Genitive"
            output[j].sign = descriptor ? "الضمة الظاهرة" : "الكسرة الظاهرة"
            output[j].signEN = descriptor ? "Visible ḍamma" : "Visible kasra"
            if descriptor {
                output[j].pos = "صفة"
                output[j].posEN = "Adjective"
            }
            output[j].reason = descriptor ? "وُصف جمع غير العاقل بالمفرد المؤنث." : "أضيف إليه الاسم السابق."
            output[j].reasonEN =
                descriptor
                ? "The feminine singular adjective describes a nonhuman plural."
                : "It completes the preceding construct."
        }
        return true
    }
}

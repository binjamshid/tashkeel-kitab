import SwiftUI

/// Presented as a sheet. Nothing here edits or persists the writer's text.
struct WitnessExplorer: View {
    let text: String
    let choices: [Int: String]
    let use: ([Int: String]) -> Bool
    @State private var expanded: Int?
    @State private var stale = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var byRule = false
    @State private var query = ""
    private enum NumberField: Hashable { case chapter, verse }
    @FocusState private var numberField: NumberField?
    @State private var chapter = ""
    @State private var number = ""
    @State private var result: ArabicWitness.Report?
    @State private var revision: String?

    private var arabic: Bool { locale.language.languageCode?.identifier == "ar" }
    private func l(_ ar: String, _ en: String) -> String { arabic ? ar : en }
    private func l(_ label: ArabicWitness.Label) -> String { arabic ? label.ar : label.en }

    var body: some View {
        NavigationStack {
            List {
                Picker(l("البحث", "Browse"), selection: $byRule) {
                    Text(l("في النص", "In text")).tag(false)
                    Text(l("حسب القاعدة", "By rule")).tag(true)
                }
                .pickerStyle(.segmented)
                if let result, let revision, revision.utf8.elementsEqual(text.utf8) {
                    coverage(result)
                    if result.hasQuran {
                        referencePicker
                        NavigationLink {
                            VerseExamplesView()
                        } label: {
                            Label("examples.browse", systemImage: "text.magnifyingglass")
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("examples.open")
                    }
                    if byRule {
                        rules(result)
                    } else {
                        occurrences(result)
                    }
                } else {
                    ProgressView(l("جارٍ فحص المصادر المحلية", "Checking local sources"))
                }
            }
            .navigationTitle(l("شواهد", "Textual evidence"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(l("تم", "Done")) { dismiss() }
                }
            }
            .task(id: Data(text.utf8)) {
                let snapshot = text
                let report = await Task.detached(priority: .userInitiated) {
                    ArabicWitness.shared.lookup(snapshot)
                }.value
                guard !Task.isCancelled else { return }
                expanded = nil
                stale = false
                revision = snapshot
                result = report
            }
        }
    }

    private func numeric(_ text: String) -> Int? {
        guard (1...3).contains(text.count), text.allSatisfy({ $0.isWholeNumber }) else { return nil }
        return Int(text.compactMap { $0.wholeNumberValue }.map { String($0) }.joined())
    }

    private var referencePicker: some View {
        Section {
            DisclosureGroup(l("التحقق برقم السورة والآية", "Verify by surah and verse")) {
                TextField(l("رقم السورة", "Surah number"), text: $chapter)
                    .focused($numberField, equals: .chapter)
                    .accessibilityIdentifier("verse.chapter")
                    .keyboardType(.numberPad).frame(minHeight: 44)
                TextField(l("رقم الآية", "Verse number"), text: $number)
                    .focused($numberField, equals: .verse)
                    .accessibilityIdentifier("verse.number")
                    .keyboardType(.numberPad).frame(minHeight: 44)
                if numberField != nil {
                    Button("verse.finishNumbers") { numberField = nil }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("verse.finish")
                }
                if !chapter.isEmpty && !number.isEmpty {
                    if let chapter = numeric(chapter), let number = numeric(number),
                       let verse = ArabicWitness.shared.verse(chapter: chapter, number: number) {
                        Text(title(verse)).font(.headline)
                        reference(verse, showNote: true)
                            .textSelection(.enabled)
                    } else {
                        warning(l("لم يُعثر على هذه الآية. راجع الرقمين.", "Reference unavailable. Check both numbers."))
                    }
                }
            }
        }
    }

    @ViewBuilder private func coverage(_ report: ArabicWitness.Report) -> some View {
        Section {
            if !report.hasQuran {
                warning(l("تعذّر التحقق من ملف القرآن. لا تُعرض إحالات قرآنية. أعد تثبيت التطبيق لاستعادة الملف.",
                          "Quran verification failed. Quran references are unavailable. Reinstall to restore the file."))
            }
            if !report.hasNotes {
                warning(l("تعذّر التحقق من ملف الشواهد. الشروح والمقتطفات غير متاحة. أعد تثبيت التطبيق لاستعادة الملف.",
                          "The excerpt pack failed verification. Notes and excerpts are unavailable. Reinstall to restore it."))
            }
            if report.truncated && !byRule {
                warning(l("تجاوز البحث حدّ الفحص. النتائج غير مكتملة. اختر نصًّا أقصر.",
                          "Search limit reached. Results are incomplete. Try a shorter passage."))
            }
            DisclosureGroup(l("حدود المطابقة والمصادر", "Coverage and limits")) {
                if report.hasQuran {
                    Text(l("٦٢٣٦ آية من تنزيل بالرسم الإملائي البسيط ١٫١. لا تُثبت المطابقة قراءةً أخرى أو رسمًا آخر.",
                           "6,236 verses from Tanzil Simple Plain 1.1. A match cannot establish another reading or orthography."))
                }
                if report.hasNotes {
                    Text(l("مقتطفات محدودة من الحديث والشعر والنثر والأمثال والنحو. طوبقت الألفاظ بالمصادر المذكورة، والشروح اجتهاد تحريري ينتظر مراجعة مستقلة.",
                           "Selected hadith, poetry, prose, proverbs and grammar. Wording checked against the cited texts. Editorial analyses await independent review."))
                }
                Text(l("تخصّ المطابقة الألفاظ وحدها. لا تتحقّق من نسبةٍ كتبتها أو رقم صفحة أو إسناد أو درجة حديث. لا يتغير نصّك هنا.",
                       "Only wording is compared. A match cannot verify a supplied attribution, page, chain or hadith grading. This view leaves your text unchanged."))
            }
            .font(.subheadline)
        }
    }

    @ViewBuilder private func occurrences(_ report: ArabicWitness.Report) -> some View {
        Section(l("المواضع في نصّك", "Occurrences in your text")) {
            if report.matches.isEmpty && !report.truncated {
                Text(l("لم نجد شاهدًا موثّقًا في المصادر المتاحة. قد يكون النص نثرًا عاديًا أو مثالًا تعليميًا أو نقلًا من مصدر آخر.",
                       "No attested match in the available sources. This could be ordinary prose, a teaching example or wording from another work."))
                    .foregroundStyle(.secondary)
            }
            ForEach(report.matches.indices, id: \.self) { i in
                let match = report.matches[i]
                let open = expanded == i
                Button {
                    expanded = open ? nil : i
                    stale = false
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(title(match.passage)).font(.headline)
                            Spacer()
                            Image(systemName: open ? "chevron.down" : "chevron.forward")
                                .accessibilityHidden(true)
                        }
                        Text(status(match)).font(.subheadline)
                        excerpt(text, range: match.inputRange, locus: match.inputLocus)
                    }
                    .frame(minHeight: 44)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("witness.match.\(i)")
                .accessibilityValue(open ? Text("analysis.expanded") : Text("analysis.collapsed"))
                if open {
                    let reading = report.preview(i, for: text, preserving: choices)
                    if let updated = reading {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(l("ضبط الموضع المحدد في المصدر", "Reading for the matched words")).font(.headline)
                            excerpt(match.passage.text, range: match.sourceRange, locus: match.passage.locus)
                            Text(l("يُطبّق الضبط على هذا الموضع في المعاينة الكاملة فقط. يبقى الأصل كما كتبته، ولا يثبت الاختيار نسبة النص. يمكنك التراجع عن الاختيار دفعةً واحدة.",
                                   "Apply these marks to this occurrence in Full preview. The original stays intact. This choice makes no claim about attribution. Undo restores the whole passage at once."))
                                .font(.subheadline).foregroundStyle(.secondary)
                            Button {
                                if use(updated) { dismiss() } else { stale = true }
                            } label: {
                                Label(l("استخدم الضبط في المعاينة", "Use reading in preview"), systemImage: "checkmark.circle")
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("witness.use.\(i)")
                            if stale {
                                warning(l("تغيّر النص. أعد فتح الشواهد للتحقق من الموضع.",
                                          "The text changed. Reopen textual evidence to check the occurrence."))
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) { evidence(match, showingReading: reading != nil) }
                }
            }
        }
    }

    @ViewBuilder private func rules(_ report: ArabicWitness.Report) -> some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = report.rules.filter { passage in
            guard let note = passage.note else { return false }
            let fields = [note.rule, note.source, note.argument, note.alternative, note.analysisSource]
            return term.isEmpty || ArabicWitness.matches(term, in: passage.id)
                || ArabicWitness.matches(term, in: passage.text)
                || fields.compactMap { $0 }.contains {
                    ArabicWitness.matches(term, in: $0.ar) || ArabicWitness.matches(term, in: $0.en)
                }
        }
        Section {
            TextField(l("قاعدة أو مصدر أو لفظ", "Rule, source or wording"), text: $query)
                .autocorrectionDisabled()
                .frame(minHeight: 44)
            if filtered.isEmpty {
                Text(l("لا شرح مطابق في الفهرس المتاح.", "No matching note in this index."))
            }
            ForEach(filtered) { passage in
                if let note = passage.note {
                    DisclosureGroup {
                        reference(passage, showNote: true)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(l(note.rule)).font(.headline)
                            Text(title(passage)).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
    }

    private func title(_ passage: ArabicWitness.Passage) -> String {
        if let note = passage.note { return l(note.source) }
        return l("القرآن الكريم", "Quran") + " ⁦" + passage.id + "⁩"
    }

    private func status(_ m: ArabicWitness.Match) -> String {
        var labels = [m.complete
            ? (m.passage.isVerse ? l("آية كاملة", "Whole verse") : l("كامل المقتطف", "Whole excerpt"))
            : l("جزء من النص المرجعي", "Fragment")]
        if m.competing { labels.append(l("إحالات متعدّدة", "Competing references")) }
        if m.folded { labels.append(l("رسم مختلف", "Spelling differs")) }
        if m.punctuated { labels.append(l("ترقيم مختلف", "Punctuation differs")) }
        if m.embedded { labels.append(l("ضمن نص آخر", "Surrounding text")) }
        if !m.conflicts.isEmpty { labels.append(l("اختلاف في الضبط", "Marks disagree")) }
        if m.passage.words.count < 4 { labels.append(l("قصير لا يكفي للعزو", "Too short for attribution")) }
        if m.confirmed { labels.append(l("تطابق الألفاظ", "Matching wording")) }
        return labels.joined(separator: " · ")
    }

    @ViewBuilder private func evidence(_ match: ArabicWitness.Match, showingReading: Bool) -> some View {
        let start = match.inputRange.location, end = NSMaxRange(match.inputRange)
        if let range = match.reportingRange {
            Text(l("صيغة الأداء قبل المتن", "Reporting formula before the quotation")).font(.headline)
            excerpt(text, range: range, locus: nil)
            Text(l("توافق هذه الألفاظ ما قبل المقتطف في المصدر. ليست جزءًا من المتن، ولا يثبت بذلك اتصال السند أو صحة النسبة.",
                   "These words also precede the excerpt in the source. They are outside the quoted wording. This match cannot authenticate a chain or attribution."))
                .font(.subheadline).foregroundStyle(.secondary)
        }
        ForEach(match.conflicts.indices, id: \.self) { i in
            let difference = match.conflicts[i]
            warning(l("في النص", "Typed") + " «" + difference.typed + "»  "
                    + l("وفي المرجع", "Reference") + " «" + difference.expected + "»"
                    + " ⁦(\(difference.range.location))⁩")
        }
        if !match.complete && !showingReading {
            Text(l("الجزء المقابل في المصدر", "Corresponding source fragment")).font(.caption)
            excerpt(match.passage.text, range: match.sourceRange, locus: match.passage.locus)
        }
        if match.inputLocus == nil && match.passage.note != nil {
            Text(l("لا يشمل التطابق محلّ الشاهد كاملًا.", "The match does not cover the full grammatical locus."))
        }
        reference(match.passage, showNote: match.inputLocus != nil)
        DisclosureGroup(l("تفاصيل الموضع", "Position details")) {
            Text(l("الموضع بوحدات ترميز يونيكود ذات ١٦ بت من الصفر، دون الحد الأخير", "UTF-16 range, zero-based, end excluded")
                 + " ⁦\(start)–\(end)⁩")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(minHeight: 44)
    }

    @ViewBuilder private func reference(_ passage: ArabicWitness.Passage, showNote: Bool) -> some View {
        Text(l("النص المرجعي", "Reference text")).font(.headline)
        Text(passage.note.map { l($0.edition) } ?? l("تنزيل · الرسم الإملائي البسيط ١٫١", "Tanzil Simple Plain 1.1"))
            .font(.caption).foregroundStyle(.secondary)
        excerpt(passage.text, range: NSRange(location: 0, length: passage.text.utf16.count), locus: passage.locus)
            .textSelection(.enabled)
        if passage.isVerse {
            NavigationLink {
                VerseGrammarView(passage: passage)
            } label: {
                Label("verse.browse", systemImage: "text.book.closed")
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("verse.open.\(passage.id)")
        }
        if let note = passage.note {
            Text(l("مصدر النص", "Text source")).font(.subheadline.bold())
            locator(note.reference)
        }
        if let note = passage.note, let locus = passage.locus, showNote {
            Text(l("محلّ الشاهد", "Grammatical locus")).font(.headline)
            excerpt(passage.text, range: locus, locus: locus)
            Text(l(note.rule)).font(.headline)
            switch note.scope {
            case .regular:
                Text(l("من القياس العام", "Regular construction"))
            case .poetic:
                warning(l("رخصة شعرية في هذا الشاهد", "Poetic licence in this citation"))
            case .disputed:
                Text(l("أوجه في الإعراب", "Competing grammatical analyses"))
            case .fixed:
                warning(l("صيغة محفوظة للمثل", "Fixed proverbial wording"))
            }
            Text(l("وجه الاستشهاد", "Why it illustrates the rule")).font(.headline)
            Text(l(note.argument))
            if let other = note.alternative {
                Text(l("وجه آخر", "Another analysis")).font(.headline)
                Text(l(other))
            }
            if let reference = note.analysisReference {
                Text(note.analysisSource.map { l($0) } ?? l("مرجع الشرح", "Source for the analysis"))
                    .font(.subheadline.bold())
                locator(reference)
            }
            Text(l("شرح تحريري بانتظار المراجعة المستقلة", "Editorial note awaiting independent review"))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // A selectable bibliographic locator, never a web view or a fetch.
    private func locator(_ value: String) -> some View {
        Text(verbatim: value)
            .font(.caption).foregroundStyle(.secondary)
            .environment(\.layoutDirection, .leftToRight)
            .textSelection(.enabled)
    }

    private func excerpt(_ value: String, range: NSRange, locus: NSRange?) -> some View {
        var line = AttributedString((value as NSString).substring(with: range))
        if let locus, NSLocationInRange(locus.location, range), NSMaxRange(locus) <= NSMaxRange(range) {
            let local = NSRange(location: locus.location - range.location, length: locus.length)
            if let highlight = Range(local, in: line) {
                line[highlight].underlineStyle = .single
                line[highlight].backgroundColor = .yellow.opacity(0.28)
            }
        }
        return Text(line)
            .font(.title3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, .rightToLeft)
    }

    private func warning(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle").font(.subheadline)
    }
}

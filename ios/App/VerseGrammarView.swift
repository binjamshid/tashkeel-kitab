import SwiftUI

/// Source metadata is read separately from the automatic analysis. This
/// view never supplies a replacement string or a proposed vowel.
struct VerseGrammarCard: View {
    let grammar: ArabicVerseGrammar
    let entry: ArabicVerseGrammar.Word
    let occurrence: Int
    var matchedSegments: [Int] = []
    @Environment(\.locale) private var locale

    private func caption(_ code: String) -> String {
        guard let label = grammar.label(code) else { return "" }
        return locale.language.languageCode?.identifier == "ar" ? label.ar : label.en
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("verse.reference", systemImage: "book.closed")
                .font(.subheadline.bold())
                .accessibilityIdentifier("verse.source.\(occurrence)")
            HStack {
                Text(verbatim: "\u{2066}\(entry.verseID)\u{2069}")
                Text("verse.word")
                Text(entry.position + 1, format: .number.grouping(.never))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
            if matchedSegments.isEmpty {
                heading(entry.primary)
                fields(entry.primary)
            } else {
                ForEach(matchedSegments, id: \.self) { index in
                    let part = entry.parts[index]
                    Text(verbatim: caption(part.part)).font(.subheadline.bold())
                    heading(part)
                    fields(part)
                }
            }
            if let note = comparison, let alternative = note.alternative {
                Text("examples.comparison").font(.headline)
                Text(verbatim: localized(note.argument))
                Text(verbatim: localized(alternative))
                if let source = note.analysisSource {
                    Text(verbatim: localized(source)).font(.footnote)
                }
                if let link = note.analysisReference {
                    Text(verbatim: link).font(.caption).textSelection(.enabled)
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
            if entry.parts.count > 1 {
                DisclosureGroup {
                    ForEach(Array(entry.parts.enumerated()), id: \.offset) { index, part in
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: caption(part.part)).font(.subheadline.bold())
                            if !part.role.isEmpty { Text(verbatim: caption(part.role)) }
                            fields(part, detailed: true)
                        }.accessibilityElement(children: .contain)
                            .accessibilityIdentifier("verse.segment.\(occurrence).\(index)")
                    }
                } label: {
                    Text("verse.segments").frame(minHeight: 44)
                }
            }
            if entry.sharedSource {
                Text("verse.boundary").font(.footnote).foregroundStyle(.secondary)
            }
            Text("verse.limits").font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func localized(_ value: ArabicWitness.Label) -> String {
        locale.language.languageCode?.identifier == "ar" ? value.ar : value.en
    }

    private var comparison: ArabicWitness.Note? {
        guard entry.parts.contains(where: \.needsRoleReview),
              let note = ArabicWitness.shared.illustration(entry.verseID)?.note,
              note.scope == .disputed, note.locus.count == 2,
              (note.locus[0]..<note.locus[1]).contains(entry.position) else { return nil }
        return note
    }

    private func heading(_ part: ArabicVerseGrammar.Part) -> some View {
        Text(verbatim: caption(part.title))
            .font(.headline)
            .accessibilityIdentifier("verse.role.\(occurrence)")
    }

    @ViewBuilder private func fields(_ part: ArabicVerseGrammar.Part, detailed: Bool = false) -> some View {
        if part.morph != part.title || detailed { field("verse.morph", part.morph) }
        if !part.form.isEmpty && part.form != "DECLN" && part.form != "INVAR" &&
            part.form != part.morph && part.form != part.title {
            field("verse.form", part.form)
        }
        field("analysis.state", part.mode)
        field(part.form == "DECLN" ? "analysis.sign" : "verse.marker", part.sign)
        field("verse.construct", part.construct)
        field("verse.clause", part.phrase)
        field("verse.function", part.function)
        if part.needsRoleReview {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
                Text("examples.roleReview")
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("examples.roleWarning")
            }
            .font(.footnote)
        }
        if part.needsMarkerReview {
            Label("verse.review", systemImage: "exclamationmark.triangle").font(.footnote)
        }
    }

    @ViewBuilder private func field(_ key: LocalizedStringKey, _ code: String) -> some View {
        if !code.isEmpty {
            LabeledContent { Text(verbatim: caption(code)) } label: { Text(key) }
                .accessibilityElement(children: .combine)
        }
    }
}

struct VerseGrammarView: View {
    let passage: ArabicWitness.Passage
    @Environment(\.locale) private var locale
    @State private var grammar: ArabicVerseGrammar?
    @State private var records: [ArabicVerseGrammar.Word?]?
    @State private var finished = false
    @State private var expanded = Set<Int>()
    @State private var query = ""

    private var positions: [Int] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return Array(passage.words.indices) }
        let words = ArabicWitness.Word.scan(trimmed)
        guard words.count == 1, words[0].raw == trimmed else { return [] }
        return passage.words.indices.filter { passage.words[$0].key == words[0].key }
    }

    var body: some View {
        List {
            Section {
                Text(verbatim: passage.text)
                    .font(.title3)
                    .environment(\.layoutDirection, .rightToLeft)
                    .textSelection(.enabled)
                Text("verse.limits").font(.footnote).foregroundStyle(.secondary)
                Text(verbatim: "doi.org/10.17632/9yvrzxktmr.5")
                    .font(.caption).textSelection(.enabled).environment(\.layoutDirection, .leftToRight)
            } header: {
                Text(verbatim: "\u{2066}\(passage.id)\u{2069}")
            }
            if let grammar, let records, records.count == passage.words.count {
                let matches = positions
                if matches.isEmpty { Text("verse.noWord") }
                ForEach(matches, id: \.self) { i in
                    word(i, record: records[i], grammar: grammar)
                }
            } else if finished {
                Label("verse.unavailable", systemImage: "exclamationmark.triangle")
            } else {
                ProgressView("verse.loading")
            }
        }
        .searchable(text: $query, prompt: Text("verse.find"))
        .navigationTitle("verse.reference")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: passage.id) {
            let verse = passage
            finished = false
            records = nil
            expanded = []
            let pair = await Task.detached(priority: .userInitiated) {
                let grammar = ArabicVerseGrammar.bundled
                return (grammar, grammar?.words(in: verse))
            }.value
            guard !Task.isCancelled else { return }
            (grammar, records) = pair
            finished = true
        }
    }

    private func word(_ i: Int, record: ArabicVerseGrammar.Word?, grammar: ArabicVerseGrammar) -> some View {
        let open = expanded.contains(i)
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                if open { expanded.remove(i) } else { expanded.insert(i) }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(i + 1, format: .number.grouping(.never)).font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: passage.words[i].raw).font(.title3)
                    Spacer()
                    if let record, let title = grammar.label(record.primary.title) {
                        Text(verbatim: locale.language.languageCode?.identifier == "ar" ? title.ar : title.en)
                            .font(.subheadline)
                    } else {
                        Text("verse.unaligned").font(.subheadline)
                    }
                    Image(systemName: open ? "chevron.down" : "chevron.forward")
                        .font(.footnote.bold()).foregroundStyle(.secondary).accessibilityHidden(true)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("verse.word.\(i)")
            .accessibilityValue(open ? Text("analysis.expanded") : Text("analysis.collapsed"))
            if open {
                if let record {
                    VerseGrammarCard(grammar: grammar, entry: record, occurrence: i)
                } else {
                    Label("verse.withheld", systemImage: "exclamationmark.triangle")
                }
            }
        }
    }
}

import SwiftUI

/// The editor retains the source. Review choices only affect the current preview.
struct AnalysisPanel: View {
    let analysis: ArabicAnalysis
    let choices: [Int: String]
    let canUndo: Bool
    let choose: (Int, String?) -> Void
    let undo: () -> Void
    @Environment(\.locale) private var locale
    @State private var showAll = true
    @State private var expanded = false
    @State private var showProsody = false
    @State private var sourceIndex: ArabicVerseGrammar?
    @State private var checkedSource = false
    @State private var openWords = Set<Int>()
    @State private var query = ""
    @FocusState private var searching: Bool

    private var arabic: Bool { locale.language.languageCode?.identifier == "ar" }

    var body: some View {
        if !analysis.words.isEmpty {
            let entries = sourceIndex?.entries(in: analysis)
            VStack(alignment: .leading, spacing: 10) {
                if !analysis.referenceAvailable {
                    Label("analysis.noReferences", systemImage: "exclamationmark.triangle")
                }
                if !analysis.modelAvailable {
                    Label("analysis.noModel", systemImage: "exclamationmark.triangle")
                }
                if analysis.partial {
                    Label("analysis.clipped", systemImage: "text.badge.minus")
                }
                if canUndo {
                    Button(action: undo) {
                        Label("analysis.undo", systemImage: "arrow.uturn.backward")
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("analysis.undo")
                }
                // Keep the toggle and its contents as siblings. A disclosure
                // identifier otherwise masks the actions inside it on iOS.
                Button { expanded.toggle() } label: {
                    HStack {
                        Label("analysis.heading", systemImage: "text.magnifyingglass")
                            .font(.headline)
                        Spacer()
                        indicator(expanded)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("analysis.words")
                .accessibilityValue(expanded ? Text("analysis.expanded") : Text("analysis.collapsed"))
                if expanded {
                    if analysis.words.count >= 2, analysis.words.count <= 192, !analysis.partial,
                       analysis.referenceAvailable, !analysis.words.contains(where: { $0.protected }) {
                        Button {
                            showProsody = true
                        } label: {
                            Label("prosody.title", systemImage: "waveform")
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("analysis.prosody")
                        .sheet(isPresented: $showProsody) {
                            ProsodyPanel(analysis: analysis, choices: choices, choose: choose)
                        }
                    }
                    Toggle("analysis.showAll", isOn: $showAll).frame(minHeight: 44)
                    if analysis.words.count >= 4 {
                        HStack {
                            TextField("analysis.find", text: $query)
                                .textFieldStyle(.roundedBorder)
                                .focused($searching)
                                .autocorrectionDisabled()
                                .submitLabel(.search)
                                .accessibilityIdentifier("analysis.find")
                            if !query.isEmpty {
                                Button {
                                    query = ""
                                    searching = false
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .frame(width: 44, height: 44)
                                }
                                .accessibilityLabel("analysis.clear")
                                .accessibilityIdentifier("analysis.clear")
                            }
                        }
                    }
                    let term = analysis.words.count >= 4 ? query : ""
                    let visible = analysis.reviewIndices(matching: term, all: showAll)
                    if visible.isEmpty {
                        if term.isEmpty {
                            Text("analysis.emptyReview").foregroundStyle(.secondary)
                        } else {
                            Text("analysis.noWord").foregroundStyle(.secondary)
                        }
                    }
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(visible, id: \.self) { index in
                            let word = analysis.words[index]
                            let open = openWords.contains(word.id)
                            Button {
                                searching = false
                                if open { openWords.remove(word.id) } else { openWords.insert(word.id) }
                            } label: {
                                HStack(alignment: .firstTextBaseline) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(verbatim: word.full).font(.title3)
                                        if !term.isEmpty {
                                            Text(verbatim: analysis.context(at: index))
                                                .font(.subheadline).foregroundStyle(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    Spacer()
                                    if word.protected {
                                        Image(systemName: "book.closed").accessibilityLabel(Text("analysis.reference"))
                                    }
                                    if let ref = entries?[word.id], let title = sourceIndex?.label(ref.primary.title) {
                                        Text(verbatim: arabic ? title.ar : title.en)
                                    } else if word.conflict || word.decision.uncertain || word.limitedContext {
                                        Label("analysis.review", systemImage: "questionmark.circle")
                                    } else {
                                        Text(verbatim: arabic ? word.decision.role : word.decision.roleEN)
                                    }
                                    indicator(open)
                                }.frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("analysis.word.\(word.id)")
                            .accessibilityValue(open ? Text("analysis.expanded") : Text("analysis.collapsed"))
                            if open { detail(word, source: entries?[word.id]) }
                            Divider()
                        }
                    }
                }
            }
            .padding(14)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            .privacySensitive()
            .task(id: analysis.protectedVerse != nil) {
                guard analysis.protectedVerse != nil else { return }
                let index = await Task.detached(priority: .userInitiated) { ArabicVerseGrammar.bundled }.value
                guard !Task.isCancelled else { return }
                sourceIndex = index
                checkedSource = true
            }
        }
    }

    private func indicator(_ open: Bool) -> some View {
        Image(systemName: open ? "chevron.down" : "chevron.forward")
            .font(.footnote.bold()).foregroundStyle(.secondary).accessibilityHidden(true)
    }

    @ViewBuilder private func detail(_ word: ArabicAnalysis.Word, source: ArabicVerseGrammar.Word?) -> some View {
        let d = word.decision
        VStack(alignment: .leading, spacing: 10) {
            if let passage = analysis.commentary(for: word), let note = passage.note, let range = passage.locus {
                Label("analysis.reference", systemImage: "book.closed")
                Text(verbatim: arabic ? note.rule.ar : note.rule.en)
                    .font(.headline)
                    .accessibilityIdentifier("analysis.sourceRule.\(word.id)")
                Text(verbatim: (passage.text as NSString).substring(with: range))
                    .font(.title3)
                    .environment(\.layoutDirection, .rightToLeft)
                Text(verbatim: arabic ? note.source.ar : note.source.en)
                    .font(.caption).foregroundStyle(.secondary)
                Text(verbatim: arabic ? note.argument.ar : note.argument.en)
                if let other = note.alternative {
                    fact("analysis.alternateView", arabic ? other.ar : other.en)
                }
                if let commentary = note.analysisSource {
                    fact("analysis.sourceCommentary", arabic ? commentary.ar : commentary.en)
                }
                Text("analysis.noteLimit").font(.footnote).foregroundStyle(.secondary)
            }
            if let sourceIndex, let source {
                VerseGrammarCard(grammar: sourceIndex, entry: source, occurrence: word.id)
            } else if analysis.protectedVerse != nil {
                if !checkedSource {
                    ProgressView("verse.loading")
                } else if sourceIndex == nil {
                    Label("verse.unavailable", systemImage: "exclamationmark.triangle")
                } else {
                    Label("verse.withheld", systemImage: "exclamationmark.triangle")
                }
            }
            if analysis.protectedVerse != nil || analysis.commentary(for: word) != nil {
                DisclosureGroup {
                    grammar(word)
                } label: {
                    Label("analysis.automatic", systemImage: "text.magnifyingglass")
                        .frame(minHeight: 44)
                }
            } else {
                grammar(word)
                if word.protected { Label("analysis.reference", systemImage: "book.closed") }
            }
            if !word.protected {
                if !word.alternatives.isEmpty {
                    Text("analysis.alternatives").font(.subheadline.bold())
                    ForEach(Array(word.alternatives.enumerated()), id: \.offset) { index, reading in
                        Button { choose(word.id, reading) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: reading)
                                if let gloss = ArabicSenses.gloss(reading, decision: d) {
                                    Text(verbatim: arabic ? gloss.ar : gloss.en)
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }.frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        }
                        .accessibilityIdentifier("analysis.choice.\(word.id).\(index)")
                        .accessibilityHint("analysis.apply")
                    }
                }
                let examples = word.illustrations
                if !examples.isEmpty {
                    DisclosureGroup {
                        Text("analysis.exampleCaveat").font(.caption).foregroundStyle(.secondary)
                        ForEach(examples) { passage in
                            if let note = passage.note, let locus = passage.locus {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(verbatim: arabic ? note.rule.ar : note.rule.en).font(.subheadline.bold())
                                    Text(verbatim: (passage.text as NSString).substring(with: locus))
                                        .font(.title3).environment(\.layoutDirection, .rightToLeft)
                                    Text(verbatim: arabic ? note.source.ar : note.source.en)
                                        .font(.caption).foregroundStyle(.secondary)
                                    Text(verbatim: arabic ? note.argument.ar : note.argument.en)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 6)
                            }
                        }
                    } label: {
                        Label("analysis.example", systemImage: "book").frame(minHeight: 44)
                    }
                }
                if choices[word.id] != nil {
                    Button { choose(word.id, nil) } label: { Text("analysis.reset").frame(minHeight: 44) }
                } else {
                    Button { choose(word.id, word.full) } label: { Text("analysis.accept").frame(minHeight: 44) }
                    Button { choose(word.id, word.source) } label: { Text("analysis.keep").frame(minHeight: 44) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }

    @ViewBuilder private func grammar(_ word: ArabicAnalysis.Word) -> some View {
        let d = word.decision
        VStack(alignment: .leading, spacing: 10) {
            if let gloss = ArabicSenses.gloss(word.full, decision: d) {
                fact("analysis.meaning", arabic ? gloss.ar : gloss.en)
            }
            if let carrier = word.carrierCluster, let position = d.carrier,
               position < word.full.filter({ $0 != "ـ" }).count - 1 {
                fact("analysis.carrier", markedLetter(carrier))
            }
            if let last = word.finalCluster {
                fact("analysis.last", markedLetter(last))
            }
            if word.conflict {
                Label("analysis.conflict", systemImage: "exclamationmark.triangle")
                if d.reading != word.full { fact("analysis.other", d.reading) }
            } else {
                if d.uncertain || word.limitedContext {
                    Label("analysis.uncertain", systemImage: "questionmark.circle")
                }
                if !d.cuts.isEmpty {
                    fact("analysis.parts", "\u{2067}" + word.parts.joined(separator: " · ") + "\u{2069}")
                }
                fact("analysis.pos", arabic ? d.pos : d.posEN)
                fact("analysis.root", d.root)
                fact("analysis.pattern", d.pattern)
                fact("analysis.role", arabic ? d.role : d.roleEN)
                    .accessibilityIdentifier("analysis.role.\(word.id)")
                fact("analysis.state", arabic ? d.state : d.stateEN)
                    .accessibilityIdentifier("analysis.state.\(word.id)")
                fact("analysis.sign", arabic ? d.sign : d.signEN)
                    .accessibilityIdentifier("analysis.sign.\(word.id)")
                if let id = word.governor, let head = analysis.words.first(where: { $0.id == id }) {
                    fact("analysis.governor", head.full)
                        .accessibilityIdentifier("analysis.governor.\(word.id)")
                }
                fact("analysis.why", arabic ? d.reason : d.reasonEN)
                if let vowel = d.linkingVowel {
                    let link: LocalizedStringKey = vowel == "َ" ? "analysis.linkingFatha" : "analysis.linkingKasra"
                    Label(link, systemImage: "waveform")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if !word.protected, let note = ArabicPause.guidance(word.full, decision: d),
                   !d.uncertain || (note == .connected && d.linkedReading) {
                    fact("analysis.pause", arabic ? note.ar : note.en)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func markedLetter(_ cluster: String) -> String {
        "\u{2067}\(cluster)\u{2069} · " + ArabicMarks.describe(cluster, arabic: arabic)
    }

    @ViewBuilder private func fact(_ title: LocalizedStringKey, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(verbatim: value).fixedSize(horizontal: false, vertical: true)
            }.accessibilityElement(children: .combine)
        }
    }
}

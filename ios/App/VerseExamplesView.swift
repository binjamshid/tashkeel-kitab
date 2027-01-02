import SwiftUI

/// A read-only concordance over the numbered edition. No text from the
/// writer is passed into this screen and no result can replace an input.
struct VerseExamplesView: View {
    @State private var grammar: ArabicVerseGrammar?
    @State private var loaded = false

    var body: some View {
        Group {
            if let grammar { ExampleCriteria(grammar: grammar) }
            else if loaded { Label("verse.unavailable", systemImage: "exclamationmark.triangle") }
            else { ProgressView("verse.loading") }
        }
        .navigationTitle("examples.browse")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard !loaded else { return }
            let local = await Task.detached(priority: .userInitiated) { ArabicVerseGrammar.bundled }.value
            guard !Task.isCancelled else { return }
            grammar = local
            loaded = true
        }
    }
}

private extension ArabicVerseGrammar.Field {
    var title: LocalizedStringKey {
        switch self {
        case .role: "analysis.role"
        case .mode: "analysis.state"
        case .sign: "analysis.sign"
        case .part: "examples.part"
        case .morph: "verse.morph"
        case .form: "verse.form"
        case .construct: "verse.construct"
        case .phrase: "verse.clause"
        case .function: "verse.function"
        }
    }
}

private extension ArabicVerseGrammar.Review {
    var title: LocalizedStringKey {
        switch self {
        case .all: "examples.any"
        case .role: "examples.pair"
        case .marker: "examples.marker"
        }
    }
}

private typealias Query = ArabicVerseGrammar.Query
private typealias Field = ArabicVerseGrammar.Field

private struct ExampleCriteria: View {
    let grammar: ArabicVerseGrammar
    @State private var query = Query()
    @State private var options = [Field: [String]]()
    @State private var more = false
    @FocusState private var editing: Bool
    @Environment(\.locale) private var locale

    private func caption(_ code: String) -> String {
        guard let title = grammar.label(code) else { return "" }
        return locale.language.languageCode?.identifier == "ar" ? title.ar : title.en
    }

    var body: some View {
        Form {
            Section {
                TextField("examples.word", text: $query.word)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .focused($editing).submitLabel(.done)
                    .onSubmit { editing = false }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("examples.word")
                filter(.role)
                filter(.mode)
                filter(.sign)
                DisclosureGroup(isExpanded: $more) {
                    ForEach(Field.allCases.dropFirst(3), id: \.self) { filter($0) }
                    Picker("examples.review", selection: $query.review) {
                        ForEach(ArabicVerseGrammar.Review.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.navigationLink)
                } label: { Text("examples.more").frame(minHeight: 44) }
                NavigationLink {
                    ExampleResults(grammar: grammar, query: query)
                } label: {
                    Label("examples.search", systemImage: "magnifyingglass").frame(minHeight: 44)
                }
                .accessibilityIdentifier("examples.run")
                if query != Query() {
                    Button("examples.reset") { editing = false; query = Query() }
                        .frame(minHeight: 44).accessibilityIdentifier("examples.reset")
                }
            } footer: {
                Text("examples.limits")
            }
            Section("examples.guided") {
                preset("examples.kasra", "kasra", Query(filters: [.mode: "ACCUSATIVE", .sign: "KASRA"]))
                preset("examples.diptote", "diptote", Query(filters: [.mode: "GENITIVE", .sign: "FATHA_DIPTOTE"]))
                preset("examples.weak", "weak", Query(filters: [.mode: "JUSSIVE", .sign: "DEL_VOWEL"]))
                preset("examples.cognate", "cognate", Query(filters: [.role: "COGN"]))
                preset("examples.pair", "pair", Query(review: .role))
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .task(id: locale.identifier) {
            let g = grammar, ar = locale.language.languageCode?.identifier == "ar"
            let ordering = await Task.detached(priority: .userInitiated) {
                var choices = [Field: [String]]()
                for key in Field.allCases {
                    let values = g.codes(for: key).map { code -> (String, String) in
                        let text = g.label(code)
                        return (code, (ar ? text?.ar : text?.en) ?? "")
                    }
                    choices[key] = values.sorted {
                        $0.1 == $1.1 ? $0.0 < $1.0 : $0.1.localizedStandardCompare($1.1) == .orderedAscending
                    }.map(\.0)
                }
                return choices
            }.value
            if !Task.isCancelled { options = ordering }
        }
    }

    private func filter(_ field: Field) -> some View {
        let selected = Binding(get: { query.filters[field] ?? "" }, set: { value in
            query.filters[field] = value.isEmpty ? nil : value
        })
        return Picker(field.title, selection: selected) {
            Text("examples.any").tag("")
            ForEach(options[field] ?? [], id: \.self) { value in
                Text(verbatim: caption(value)).tag(value)
            }
        }
        .pickerStyle(.navigationLink)
        .disabled(options[field] == nil)
        .accessibilityIdentifier("examples.field.\(field.rawValue)")
    }

    private func preset(_ title: LocalizedStringKey, _ id: String, _ values: Query) -> some View {
        NavigationLink {
            ExampleResults(grammar: grammar, query: values)
        } label: {
            Text(title).frame(minHeight: 44)
        }
        .accessibilityIdentifier("examples.guide.\(id)")
    }
}

private struct ExampleResults: View {
    let grammar: ArabicVerseGrammar
    let query: Query
    private let limit = 20
    @State private var offset = 0
    @State private var page: ArabicVerseGrammar.Page?
    @State private var failure: LocalizedStringKey?
    @Environment(\.locale) private var locale

    private func caption(_ code: String) -> String {
        guard let value = grammar.label(code) else { return "" }
        return locale.language.languageCode?.identifier == "ar" ? value.ar : value.en
    }

    var body: some View {
        List {
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle")
            } else if let page {
                Section {
                    if !query.word.isEmpty { Text(verbatim: query.word).font(.title3) }
                    ForEach(Field.allCases, id: \.self) { field in
                        if let code = query.filters[field] {
                            LabeledContent { Text(verbatim: caption(code)) } label: { Text(field.title) }
                        }
                    }
                    if query.review != .all { Text(query.review.title) }
                    LabeledContent {
                        Text(page.total, format: .number.grouping(.never)).monospacedDigit()
                    } label: { Text("examples.words") }
                    .accessibilityIdentifier("examples.total.\(page.total)")
                    LabeledContent {
                        Text(page.segmentCount, format: .number.grouping(.never)).monospacedDigit()
                    } label: { Text("examples.segments") }
                    .accessibilityIdentifier("examples.parts.\(page.segmentCount)")
                } footer: { Text("examples.totals") }

                if page.rows.isEmpty {
                    Text("examples.none")
                } else {
                    if page.total > limit { pager(page) }
                    ForEach(page.rows) { hit in
                        NavigationLink {
                            ExampleDetail(grammar: grammar, hit: hit)
                        } label: { summary(hit) }
                        .accessibilityIdentifier("examples.hit.\(hit.id)")
                    }
                    if page.total > limit { pager(page, bottom: true) }
                }
            } else {
                ProgressView("examples.loading")
            }
        }
        .id(offset)
        .navigationTitle("examples.results")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: offset) {
            let source = grammar, query = query, start = offset, count = limit
            let task = Task.detached(priority: .userInitiated) {
                try source.search(query, offset: start, limit: count)
            }
            do {
                let current = try await withTaskCancellationHandler {
                    try await task.value
                } onCancel: { task.cancel() }
                guard !Task.isCancelled, start == offset else { return }
                page = current
            } catch is CancellationError { return }
            catch {
                guard !Task.isCancelled, start == offset else { return }
                if case ArabicVerseGrammar.SearchError.word = error { failure = "examples.invalid" }
                else { failure = "verse.unavailable" }
            }
        }
    }

    private func pager(_ data: ArabicVerseGrammar.Page, bottom: Bool = false) -> some View {
        Section {
            HStack(spacing: 12) {
                Button("examples.previous") { changePage(-limit) }
                    .frame(minHeight: 44).disabled(offset == 0)
                    .accessibilityIdentifier(bottom ? "examples.backEnd" : "examples.back")
                Spacer(minLength: 0)
                Text(verbatim: "\u{2066}\(offset+1)–\(offset+data.rows.count)\u{2069}")
                    .font(.callout.monospacedDigit())
                Spacer(minLength: 0)
                Button("examples.next") { changePage(limit) }
                    .frame(minHeight: 44).disabled(offset + data.rows.count >= data.total)
                    .accessibilityIdentifier(bottom ? "examples.nextEnd" : "examples.next")
            }
            .buttonStyle(.borderless)
        }
    }

    private func changePage(_ delta: Int) {
        guard let page, offset + delta >= 0, offset + delta < page.total else { return }
        self.page = nil
        offset += delta
    }

    private func summary(_ hit: ArabicVerseGrammar.Match) -> some View {
        let word = hit.entry
        let parts = hit.segments.map { word.parts[$0] }
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(verbatim: hit.passage.words[word.position].raw).font(.title3)
                Spacer()
                Text(verbatim: "\u{2066}\(word.verseID)\u{2069}").monospacedDigit()
                Text("verse.word").font(.caption)
                Text(word.position+1, format: .number.grouping(.never)).font(.caption)
            }
            ForEach(hit.segments, id: \.self) { index in
                let p = word.parts[index]
                let labels = [p.part, p.title, p.mode, p.sign].filter { !$0.isEmpty }.map(caption)
                Text(verbatim: labels.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
            }
            if parts.contains(where: \.needsReview) {
                Label("examples.check", systemImage: "exclamationmark.triangle").font(.footnote)
            }
        }
        .padding(.vertical, 5).frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

private struct ExampleDetail: View {
    let grammar: ArabicVerseGrammar
    let hit: ArabicVerseGrammar.Match

    var body: some View {
        List {
            Section {
                Text(verbatim: hit.passage.words[hit.entry.position].raw).font(.title)
                    .accessibilityIdentifier("examples.selected")
                VerseGrammarCard(grammar: grammar, entry: hit.entry,
                                 occurrence: hit.entry.position, matchedSegments: hit.segments)
            }
            Section {
                Text(verbatim: hit.passage.text)
                    .font(.title3).environment(\.layoutDirection, .rightToLeft).textSelection(.enabled)
                NavigationLink { VerseGrammarView(passage: hit.passage) } label: {
                    Label("verse.browse", systemImage: "text.book.closed").frame(minHeight: 44)
                }
                .accessibilityIdentifier("examples.passage")
            }
            Text(verbatim: "doi.org/10.17632/9yvrzxktmr.5")
                .font(.caption).textSelection(.enabled).environment(\.layoutDirection, .leftToRight)
        }
        .navigationTitle("examples.detail").navigationBarTitleDisplayMode(.inline)
    }
}

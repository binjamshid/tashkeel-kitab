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

    private var arabic: Bool { locale.language.languageCode?.identifier == "ar" }

    var body: some View {
        if !analysis.words.isEmpty {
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
                DisclosureGroup(isExpanded: $expanded) {
                    Toggle("analysis.showAll", isOn: $showAll)
                    let visible = showAll ? analysis.words : analysis.words.filter {
                        $0.conflict || $0.decision.uncertain || !$0.alternatives.isEmpty || $0.limitedContext
                    }
                    if visible.isEmpty {
                        Text("analysis.emptyReview").foregroundStyle(.secondary)
                    }
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(visible) { word in
                            DisclosureGroup {
                                detail(word)
                            } label: {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(verbatim: word.full).font(.title3)
                                    Spacer()
                                    if word.protected {
                                        Image(systemName: "book.closed").accessibilityLabel(Text("analysis.reference"))
                                    }
                                    if word.conflict || word.decision.uncertain || word.limitedContext {
                                        Label("analysis.review", systemImage: "questionmark.circle")
                                    } else {
                                        Text(verbatim: arabic ? word.decision.role : word.decision.roleEN)
                                    }
                                }.frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("analysis.word.\(word.id)")
                            Divider()
                        }
                    }
                } label: {
                    Label("analysis.heading", systemImage: "text.magnifyingglass")
                        .font(.headline).frame(minHeight: 44)
                }
                .accessibilityIdentifier("analysis.words")
            }
            .padding(14)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            .privacySensitive()
        }
    }

    @ViewBuilder private func detail(_ word: ArabicAnalysis.Word) -> some View {
        let d = word.decision
        VStack(alignment: .leading, spacing: 10) {
            if word.conflict {
                Label("analysis.conflict", systemImage: "exclamationmark.triangle")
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
                fact("analysis.state", arabic ? d.state : d.stateEN)
                fact("analysis.sign", arabic ? d.sign : d.signEN)
                if let id = word.governor, let head = analysis.words.first(where: { $0.id == id }) {
                    fact("analysis.governor", head.full)
                }
                fact("analysis.why", arabic ? d.reason : d.reasonEN)
            }
            if word.protected {
                Label("analysis.reference", systemImage: "book.closed")
            } else {
                if !word.alternatives.isEmpty {
                    Text("analysis.alternatives").font(.subheadline.bold())
                    ForEach(word.alternatives, id: \.self) { reading in
                        Button { choose(word.id, reading) } label: {
                            Text(verbatim: reading).frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityHint("analysis.apply")
                    }
                }
                if choices[word.id] != nil {
                    Button("analysis.reset") { choose(word.id, nil) }
                        .frame(minHeight: 44)
                } else {
                    Button("analysis.accept") { choose(word.id, word.full) }.frame(minHeight: 44)
                    Button("analysis.keep") { choose(word.id, word.source) }.frame(minHeight: 44)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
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

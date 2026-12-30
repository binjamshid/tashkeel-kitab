import SwiftUI

/// An optional reading aid for the current full preview. A proposed alternative
/// goes back through the ordinary per-occurrence review and undo path.
struct ProsodyPanel: View {
    @ScaledMetric(relativeTo: .body) private var footWidth: CGFloat = 78

    private func feet(_ match: ArabicProsody.Match) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: footWidth), spacing: 6)], spacing: 10) {
            ForEach(match.feet.indices, id: \.self) { index in
                let foot = match.feet[index]
                VStack(spacing: 6) {
                    Text(verbatim: foot.name)
                    Text(verbatim: "\u{2066}" + foot.rhythm + "\u{2069}")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .environment(\.layoutDirection, .leftToRight)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("prosody.foot.\(match.en).\(index)")
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
    let analysis: ArabicAnalysis
    let choices: [Int: String]
    let choose: (Int, String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var loading = true
    @State private var study: ArabicProsody.Study?

    private func name(_ fit: ArabicProsody.Match) -> String {
        locale.language.languageCode?.identifier == "ar" ? fit.ar : fit.en
    }

    var body: some View {
        NavigationStack {
            List {
                if loading {
                    ProgressView("prosody.checking")
                } else if let study {
                    Section {
                        if study.common.isEmpty {
                            Text("prosody.unmatched")
                        } else {
                            Text(verbatim: study.common.map(name).joined(separator: " · "))
                                .font(.title3.bold())
                                .accessibilityIdentifier("prosody.matches")
                        }
                        if let consonant = study.repeatedEnding {
                            LabeledContent("prosody.last") { Text(verbatim: consonant) }
                        }
                    } header: {
                        Text("prosody.possible")
                    } footer: {
                        Text("prosody.limits")
                    }
                    if !study.suggestions.isEmpty {
                        Section {
                            ForEach(study.suggestions.indices, id: \.self) { i in
                                let suggestion = study.suggestions[i]
                                Button {
                                    dismiss()
                                    choose(suggestion.id, suggestion.reading)
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(verbatim: suggestion.reading).font(.title3.bold())
                                        Text(verbatim: suggestion.preview)
                                            .foregroundStyle(.primary)
                                            .environment(\.layoutDirection, .rightToLeft)
                                        Text(verbatim: suggestion.fits.map(name).joined(separator: " · "))
                                            .font(.subheadline)
                                        Text("prosody.apply").font(.footnote)
                                    }
                                    .frame(minHeight: 44, alignment: .leading)
                                }
                                .accessibilityIdentifier("prosody.option.\(i)")
                            }
                        } header: {
                            Text("prosody.alternatives")
                        } footer: {
                            Text("prosody.alternativeNote")
                        }
                    }
                    Section {
                        ForEach(study.lines.indices, id: \.self) { i in
                            let line = study.lines[i]
                            VStack(alignment: .leading, spacing: 10) {
                                Text(verbatim: line.text)
                                    .font(.title3).environment(\.layoutDirection, .rightToLeft)
                                ForEach(line.matches, id: \.ar) { fit in
                                    Text(verbatim: name(fit)).font(.subheadline.bold())
                                    feet(fit)
                                }
                                if line.matches.isEmpty {
                                    Text(verbatim: "\u{2066}" + line.rhythm + "\u{2069}")
                                        .font(.body.monospacedDigit()).environment(\.layoutDirection, .leftToRight)
                                        .foregroundStyle(.secondary)
                                    Text("prosody.noLineFit").font(.subheadline)
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 5)
                        }
                    } header: {
                        Text("prosody.lines")
                    } footer: {
                        Text("prosody.key")
                    }
                } else {
                    Text("prosody.unavailable")
                }
                Section {
                    Text("prosody.input")
                    Text("prosody.source").font(.footnote).foregroundStyle(.secondary)
                    Text(verbatim: "https://shamela.ws/book/11298/9")
                        .font(.footnote).textSelection(.enabled).environment(\.layoutDirection, .leftToRight)
                }
            }
            .navigationTitle("prosody.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("prosody.close") { dismiss() }
                }
            }
            .task {
                let input = analysis, approved = choices
                let response = await Task.detached(priority: .userInitiated) {
                    ArabicProsody.study(input, accepted: approved)
                }.value
                guard !Task.isCancelled else { return }
                study = response
                loading = false
            }
        }
    }
}

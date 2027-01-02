import SwiftUI
import UniformTypeIdentifiers
import UIKit

@MainActor
struct WritingView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .title3) private var editorHeight = 148.0
    @StateObject private var source = PassageSource()
    @State private var vocalizer = PassageVocalizer()
    @State private var review: PassageReview?
    @State private var stopped: ReviewRevision?
    @State private var choices: [Int: String] = [:]
    private struct PreviewStep {
        let choices: [Int: String]
        let mode: VowelMode?
        let fillOnly: Bool
    }
    @State private var history: [PreviewStep] = []
    @State private var choiceRevision = 0
    @State private var choiceSource: UInt64?
    @State private var completionOnly = false
    @State private var underlyingSukun = false
    @State private var showWitnesses = false
    @State private var showWorkshop = false
    @State private var mode: VowelMode = .full
    @State private var modeRevision = 0
    @State private var copied: PreviewIdentity?

    var body: some View {
        let snapshot = source.snapshot
        let preview = previewState(for: snapshot)
        let isInForeground = scenePhase != .background
        let job = ReviewRevision(sourceRevision: snapshot.revision, choiceRevision: choiceRevision)

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                editorSection
                previewSection(preview)
                if let review, review.sourceRevision == snapshot.revision,
                   review.choiceRevision == choiceRevision, case let .forms(analysis) = review.result {
                    AnalysisPanel(analysis: analysis, choices: choices, canUndo: !history.isEmpty,
                                  choose: { index, value in
                        guard self.review?.sourceRevision == source.snapshot.revision,
                              review.choiceRevision == choiceRevision else { return }
                        var next = choices
                        next[index] = value
                        setChoices(next, for: snapshot)
                    }, undo: {
                        guard source.snapshot.revision == review.sourceRevision,
                              review.choiceRevision == choiceRevision,
                              let last = history.popLast() else { return }
                        choices = last.choices
                        if let previous = last.mode, mode == .full, !completionOnly {
                            mode = previous
                            completionOnly = last.fillOnly
                        }
                        invalidateChoices()
                    })
                }
                Button {
                    showWitnesses = true
                } label: {
                    Label("analysis.witnesses", systemImage: "books.vertical")
                        .frame(minHeight: 44)
                }.accessibilityIdentifier("tashkeel.witnesses")
                .sheet(isPresented: $showWitnesses) {
                    let revision = choiceRevision
                    WitnessExplorer(text: snapshot.text, choices: choices) { updated in
                        guard source.snapshot.revision == snapshot.revision,
                              choiceRevision == revision, choiceSource == snapshot.revision,
                              source.snapshot.text.utf8.elementsEqual(snapshot.text.utf8) else { return false }
                        setChoices(updated, for: snapshot, showFull: true)
                        return true
                    }
                }
                Button {
                    showWorkshop = true
                } label: {
                    Label("analysis.workshop", systemImage: "textformat")
                        .frame(minHeight: 44)
                }.accessibilityIdentifier("tashkeel.workshop")
                .sheet(isPresented: $showWorkshop) { FontWorkshopView(text: workshopText(preview, original: snapshot.text)) }
                VStack(alignment: .leading, spacing: 0) {
                    Label("writing.privacy", systemImage: "lock")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Link(destination: TashkeelWebPage.privacyPolicy.url) {
                        Text("links.privacyPolicy")
                            .underline()
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .accessibilityHint(Text("links.opensInBrowser"))
                    .accessibilityIdentifier("tashkeel.writing.privacyPolicy")
                }
                .font(.footnote)
            }
            .frame(maxWidth: 680)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("writing.title")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if source.isEditing {
                    Button {
                        source.dismissKeyboard()
                    } label: {
                        Label("writing.dismiss", systemImage: "keyboard.chevron.compact.down")
                    }
                    .accessibilityIdentifier("tashkeel.dismiss")
                } else {
                    NavigationLink {
                        KeyboardSetupView()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "keyboard")
                            Text("writing.setup")
                        }
                    }
                    .accessibilityLabel(Text("setup.title"))
                    .accessibilityIdentifier("tashkeel.setup")
                }
            }
        }
        .task(id: PreviewWork(revision: job, isInForeground: isInForeground, isStopped: stopped == job)) {
            guard !Task.isCancelled else { return }
            if isInForeground {
                if choiceSource != snapshot.revision {
                    choices = [:]
                    history = []
                    choiceSource = snapshot.revision
                    review = nil
                    copied = nil
                }
                if stopped != job { await reviewPassage(snapshot, job: job) }
            } else {
                review = nil
                copied = nil
                await vocalizer.releaseFont()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            Task { await vocalizer.releaseFont() }
        }
    }

    private func setChoices(_ updated: [Int: String], for snapshot: PassageSnapshot, showFull: Bool = false) {
        history.append(PreviewStep(choices: choices, mode: showFull ? mode : nil, fillOnly: completionOnly))
        if showFull {
            mode = .full
            completionOnly = false
        }
        if history.count > 30 { history.removeFirst() }
        choices = updated
        choiceSource = snapshot.revision
        invalidateChoices()
    }

    private func invalidateChoices() {
        choiceRevision += 1
        modeRevision += 1
        copied = nil
        review = nil
    }

    private func workshopText(_ preview: PreviewState, original: String) -> String {
        if case let .ready(_, text) = preview { return text }
        return original
    }

    private var editorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("writing.source")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            PassageEditor(source: source)
                .frame(height: editorHeight)
                .overlay(alignment: .topLeading) {
                    if source.snapshot.text.isEmpty {
                        Text("writing.placeholder")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .padding(13)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .background(panelBackground)
                .privacySensitive()
        }
    }

    private func previewSection(_ preview: PreviewState) -> some View {
        let identity = preview.identity
        let didCopy = identity != nil && identity == copied
        let copyTitle: LocalizedStringKey = didCopy ? "writing.copied" : "writing.copy"

        return VStack(alignment: .leading, spacing: 10) {
            Text("writing.preview")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            modeControl
                .accessibilityHint(Text("writing.mode.hint"))
                .accessibilityIdentifier("tashkeel.mode")

            if mode == .full {
                Toggle("analysis.fillOnly", isOn: Binding(get: { completionOnly }, set: {
                    completionOnly = $0
                    modeRevision += 1
                    copied = nil
                }))
                .accessibilityIdentifier("tashkeel.fill")
            }
            if mode != .literal, case let .forms(analysis) = review?.result,
               review?.sourceRevision == source.snapshot.revision, analysis.hasLinkingVowels {
                Toggle(isOn: Binding(get: { underlyingSukun }, set: { value in
                    guard underlyingSukun != value else { return }
                    underlyingSukun = value
                    invalidateChoices()
                })) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("writing.sukun")
                        Text("writing.sukunHint").font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("tashkeel.sukun")
            }
            previewContent(preview)
                .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
                .padding(12)
                .background(panelBackground)
                .privacySensitive()

            if identity != nil, mode != .literal {
                VStack(alignment: .leading, spacing: 4) {
                    if mode == .internalOnly { Text("writing.internal.explanation") }
                    Text("writing.proofread")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                if let identity { copyPreview(identifiedBy: identity) }
            } label: {
                Label(copyTitle, systemImage: didCopy ? "checkmark" : "doc.on.doc")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(identity == nil)
            .accessibilityIdentifier("tashkeel.copy")
        }
    }

    @ViewBuilder
    private var modeControl: some View {
        if dynamicTypeSize >= .xxLarge {
            modePicker.pickerStyle(.menu)
        } else {
            ViewThatFits(in: .horizontal) {
                modePicker.pickerStyle(.segmented).fixedSize()
                modePicker.pickerStyle(.menu)
            }
        }
    }

    private var modePicker: some View {
        Picker("writing.mode", selection: Binding(get: { mode }, set: { selectMode($0) })) {
            ForEach(VowelMode.allCases, id: \.rawValue) { choice in
                Text(choice.displayName).tag(choice)
            }
        }
    }

    @ViewBuilder
    private func previewContent(_ preview: PreviewState) -> some View {
        switch preview {
        case let .ready(_, text):
            Text(verbatim: text)
                .font(.title3)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, Self.passageDirection(text))
                .accessibilityIdentifier("tashkeel.preview")
        case let .processing(job), let .stopped(job):
            let waiting = stopped != job
            let title: LocalizedStringKey = waiting ? "writing.preview.loading" : "writing.preview.stopped"
            let action: LocalizedStringKey = waiting ? "writing.preview.stop" : "writing.preview.resume"
            HStack(alignment: .center, spacing: 12) {
                if waiting { ProgressView().controlSize(.small).accessibilityHidden(true) }
                Text(title).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    guard source.snapshot.revision == job.sourceRevision,
                          choiceRevision == job.choiceRevision, review == nil,
                          waiting == (stopped != job) else { return }
                    stopped = waiting ? job : nil
                    copied = nil
                } label: {
                    Text(action).frame(minWidth: 44, minHeight: 44)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier(waiting ? "tashkeel.stop" : "tashkeel.resume")
            }
        case let .message(message):
            Text(message)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tashkeel.preview")
        }
    }

    private static func passageDirection(_ text: String) -> LayoutDirection {
        for scalar in text.unicodeScalars where CharacterSet.letters.contains(scalar) {
            return (0x0590...0x08FF).contains(scalar.value) || (0xFB1D...0xFEFC).contains(scalar.value)
                ? .rightToLeft : .leftToRight
        }
        return .rightToLeft
    }

    private var panelBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        return shape
            .fill(Color(uiColor: .secondarySystemGroupedBackground))
            .overlay {
                shape.strokeBorder(Color(uiColor: .separator), lineWidth: 0.5)
            }
    }

    private func selectMode(_ newMode: VowelMode) {
        guard newMode != mode else { return }
        mode = newMode
        modeRevision += 1
        copied = nil
    }

    private func previewState(for snapshot: PassageSnapshot) -> PreviewState {
        switch snapshot.input {
        case .empty:
            return .message("writing.preview.empty")
        case .marked:
            return .message("writing.preview.marked")
        case .tooLong:
            return .message("writing.preview.limit")
        case .ready:
            break
        }

        let identity = PreviewIdentity(sourceRevision: snapshot.revision, modeRevision: modeRevision)
        if mode == .literal { return .ready(identity, snapshot.text) }

        guard let review, review.sourceRevision == snapshot.revision, review.choiceRevision == choiceRevision else {
            let job = ReviewRevision(sourceRevision: snapshot.revision, choiceRevision: choiceRevision)
            return stopped == job ? .stopped(job) : .processing(job)
        }
        switch review.result {
        case let .forms(analysis):
            let text = completionOnly && mode == .full ? analysis.completion : analysis.forms.text(for: mode)
            return .ready(identity, text)
        case .fontUnavailable:
            return .message("writing.preview.fontUnavailable")
        case .invalidPrediction:
            return .message("writing.preview.invalidPrediction")
        }
    }

    private func reviewPassage(_ snapshot: PassageSnapshot, job: ReviewRevision) async {
        guard snapshot.input == .ready, review?.sourceRevision != snapshot.revision else { return }

        do {
            try await Task.sleep(for: .milliseconds(160))
        } catch {
            return
        }
        guard !Task.isCancelled, source.snapshot.revision == job.sourceRevision,
              choiceRevision == job.choiceRevision, stopped != job else { return }
        let result = await vocalizer.review(snapshot.text, choices: choices, underlyingSukun: underlyingSukun)
        guard let result, !Task.isCancelled, source.snapshot.revision == job.sourceRevision,
              choiceRevision == job.choiceRevision, stopped != job else { return }
        review = PassageReview(sourceRevision: job.sourceRevision, choiceRevision: job.choiceRevision, result: result)
    }

    private func copyPreview(identifiedBy identity: PreviewIdentity) {
        guard case let .ready(current, text) = previewState(for: source.snapshot),
              identity == current,
              source.canCopy(revision: identity.sourceRevision) else { return }

        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text]], options: [.localOnly: true])
        copied = identity
        UIAccessibility.post(notification: .announcement, argument: String(localized: "writing.copied"))
    }
}

private extension VowelMode {
    var displayName: LocalizedStringKey {
        switch self {
        case .full: "writing.mode.full"
        case .internalOnly: "writing.mode.internal"
        case .literal: "writing.mode.original"
        case .endings: "writing.mode.endings"
        }
    }
}

private extension PassageSnapshot {
    enum Input {
        case empty, marked, tooLong, ready
    }

    var input: Input {
        if hasMarkedText { return .marked }
        if !ArabicAnalysis.acceptsLength(text) { return .tooLong }
        return text.allSatisfy(\.isWhitespace) ? .empty : .ready
    }
}

private struct ReviewRevision: Equatable {
    let sourceRevision: UInt64
    let choiceRevision: Int
}

private struct PreviewWork: Equatable {
    let revision: ReviewRevision
    let isInForeground: Bool
    let isStopped: Bool
}

private struct PreviewIdentity: Equatable {
    let sourceRevision: UInt64
    let modeRevision: Int
}

private enum PreviewState {
    case processing(ReviewRevision)
    case stopped(ReviewRevision)
    case message(LocalizedStringKey)
    case ready(PreviewIdentity, String)

    var identity: PreviewIdentity? {
        guard case let .ready(identity, _) = self else { return nil }
        return identity
    }
}

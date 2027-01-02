import CoreText
import SwiftUI
import UniformTypeIdentifiers
import UIKit

@MainActor
struct FontWorkshopView: View {
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .title2) private var previewSize = 28.0
    @State private var text: String
    @State private var input: Data?
    @State private var count = 0
    @State private var selected = 0
    @State private var face: WorkshopFace?
    @State private var product: WorkshopProduct?
    @State private var family = ""
    @State private var settings = [Int: Double]()
    @State private var mayPreview = false
    @State private var mayModify = false
    @State private var web = false
    @State private var mayEmbed = false
    @State private var operation: Task<Void, Never>?
    @State private var picking = false
    @State private var picker: Destination = .font
    @State private var failure: WorkshopError?
    @State private var message = ""

    private enum Destination { case font, text, package }

    init(text: String) { _text = State(initialValue: text) }

    private func t(_ ar: String, _ en: String) -> String {
        locale.language.languageCode?.identifier == "ar" ? ar : en
    }

    private var authorized: Bool { mayPreview && mayModify && (!web || mayEmbed) }

    private enum Step: Hashable { case convert, save }

    private var workshopForm: some View {
        Form {
            Section {
                Button {
                    choose(.font)
                } label: {
                    Label(t("اختيار ملف خط", "Choose a font file"), systemImage: "doc.badge.plus")
                }
                .accessibilityIdentifier("workshop.choose")
                Button {
                    guard let url = Bundle.main.url(forResource: "Kitab-Regular", withExtension: "woff2") else {
                        failure = .read
                        return
                    }
                    picker = .font
                    picked(url, included: true)
                } label: {
                    Label(t("تجربة خطّ كتاب المرفق", "Try the included Kitab font"), systemImage: "textformat")
                }
                .accessibilityIdentifier("workshop.sample")
                Text(
                    t(
                        "اختر نسخة على الجهاز. يبقى الأصل كما هو، ولا يُثبَّت الخط ولا يُرسل إلى خادم.",
                        "Choose an on-device copy. The original stays intact. No installation or upload.")
                )
                .font(.footnote)
                if let input, count > 1 {
                    Picker(
                        t("الوجه والنمط", "Face and style"),
                        selection: Binding(
                            get: { selected },
                            set: { index in inspect(input, index: index) }
                        )
                    ) {
                        ForEach(0..<count, id: \.self) { index in
                            Text(t("الوجه", "Face") + " \(index + 1)").tag(index)
                        }
                    }
                }
                if let face {
                    Text(verbatim: face.title).font(.headline)
                        .accessibilityIdentifier("workshop.family")
                    Text(verbatim: format(face)).font(.subheadline)
                    Text(
                        t("قيود التضمين", "Embedding flags") + " ⁦" + String(format: "0x%04X", face.embedding) + "⁩"
                    )
                    if let issue = face.issue { problem(issue) }
                    if face.sourceDigest == WorkshopStorage.sampleDigest {
                        Text(t("يتيح ترخيص الخط المفتوح تعديل خطّ كتاب وتضمينه. يُرفق الترخيص بالنسخة المحفوظة.",
                               "The Open Font License permits modification and embedding of Kitab. Its license travels with your saved copy."))
                            .font(.footnote)
                    }
                    Toggle(t("لديّ إذن بمعاينة الخط", "I have permission to preview this font"), isOn: $mayPreview)
                        .accessibilityIdentifier("workshop.preview")
                        .onChange(of: mayPreview) { _, value in
                            if !value { revoke() }
                        }
                }
            }
            if let face, mayPreview { preview(face) }
            if let face, face.issue == nil, mayPreview { exportControls(face) }
            if let failure { Section { problem(failure) } }
            if !message.isEmpty { Section { Text(verbatim: message) } }
            unicode
            Section(t("استخدام النسخة", "Using the copy")) {
                Text(
                    t(
                        "انقل ملف الخط إلى حاسوب وافتحه في مدير الخطوط للتثبيت. استخدم نسخة الويب في موقعك بإذن التضمين فقط. احتفظ بنسخة نصية، فقد تتغيّر الحركات والمسافات عند النسخ من ملف ⁦PDF⁩. أرفق تراخيص الخط عند أي توزيع مأذون به.",
                        "Transfer the desktop file to a computer and open it in its font manager. Use the web file on a site only with embedding rights. Keep a text copy. Copying from a PDF can change marks and spaces. Include the original licences with any permitted distribution."
                    ))
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                workshopForm
                    .onChange(of: web) { _, requested in
                        if requested { reader.scrollTo(Step.convert, anchor: .center) }
                    }
                    .onChange(of: product != nil) { _, verified in
                        if verified { reader.scrollTo(Step.save, anchor: .bottom) }
                    }
            }
            .disabled(operation != nil)
            .navigationTitle(t("ورشة الخطوط", "Font workshop"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(t("تم", "Done")) { dismiss() }.disabled(operation != nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if operation != nil {
                    HStack {
                        ProgressView()
                        Text(t("جارٍ العمل محليًا…", "Processing locally…"))
                        Spacer()
                        Button(t("إلغاء", "Cancel")) { operation?.cancel() }
                    }
                    .padding().background(.regularMaterial)
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: picker == .font ? [.data] : [.folder]) { result in
                switch result {
                case .success(let url): picked(url)
                case .failure(let error):
                    if (error as NSError).code != NSUserCancelledError { failure = picker == .font ? .read : .write }
                }
            }
            .interactiveDismissDisabled(operation != nil)
            .onDisappear { operation?.cancel() }
        }
    }

    @ViewBuilder private func preview(_ face: WorkshopFace) -> some View {
        Section(t("المعاينة", "Preview")) {
            ForEach(face.axes) { axis in
                if axis.maximum > axis.minimum {
                    Text(verbatim: axis.name + " ⁦" + String(format: "%.1f", settings[axis.id] ?? axis.initial) + "⁩")
                    Slider(
                        value: Binding(get: { settings[axis.id] ?? axis.initial }, set: { settings[axis.id] = $0 }),
                        in: axis.minimum...axis.maximum
                    )
                    .accessibilityLabel(Text(verbatim: axis.name))
                }
            }
            if !face.axes.isEmpty {
                Text(
                    t(
                        "تغيّر هذه القيم المعاينة فقط. تحتفظ النسخة بمحاور الخط.",
                        "These values adjust the preview. The copy retains its axes.")
                )
                .font(.footnote)
            }
            if case .missing = face.issue {
                Text(t("معاينة بخط النظام", "System fallback preview")).font(.caption)
                Text(verbatim: String(text.prefix(320))).font(.title2)
            } else if case .layout = face.issue {
                Text(t("معاينة بخط النظام لغياب جداول التشكيل", "System fallback because layout tables are missing"))
                    .font(.caption)
                Text(verbatim: String(text.prefix(320))).font(.title2)
            } else {
                sample(face.original, t("النص الأصلي بلا حركات", "Original without marks"), bare)
                sample(face.original, t("حركات يونيكود بالخط الأصلي", "Unicode marks in the original"), previewText)
                if let product {
                    sample(product.face, t("التشكيل المرئي بالنسخة", "Predicted marks in the copy"), bare)
                }
            }
        }
    }

    private var previewText: String {
        let passage = String(text.prefix(320))
        return passage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "جَاءَ الطَّالِبُ\nرَأَيْتُ الطَّالِبَ\nعَلَى الطَّالِبِ" : passage
    }

    private var bare: String {
        String(
            String.UnicodeScalarView(
                previewText.unicodeScalars.filter {
                    !(0x064b...0x0652).contains($0.value) && $0.value != 0x0670
                }))
    }

    @ViewBuilder private func sample(_ font: CTFont, _ label: String, _ value: String) -> some View {
        Text(verbatim: label).font(.caption)
        if let selected = try? WorkshopFace.instance(font, settings) {
            Text(verbatim: value)
                .font(Font(CTFontCreateCopyWithAttributes(selected, previewSize, nil, nil)))
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            problem(.variable)
        }
    }

    @ViewBuilder private func exportControls(_ face: WorkshopFace) -> some View {
        Section(t("إعداد نسخة جديدة", "Create a copy")) {
            TextField(t("اسم جديد بحروف لاتينية", "New family name in Latin letters"), text: $family)
                .accessibilityIdentifier("workshop.name")
                .autocorrectionDisabled().textInputAutocapitalization(.words)
                .onChange(of: family) { _, _ in product = nil }
            Text(
                t(
                    "اختر اسمًا جديدًا غير محجوز. لا تثبت أعلام التضمين حق التعديل أو التوزيع.",
                    "Choose a distinct, unreserved name. Embedding flags do not grant modification or distribution rights."
                )
            )
            .font(.footnote)
            Toggle(
                t("لديّ حق تعديل الخط وحفظ نسخة محلية", "I may modify the font and save a local copy"), isOn: $mayModify
            )
            .accessibilityIdentifier("workshop.modify")
            .onChange(of: mayModify) { _, _ in product = nil }
            Toggle(t("إضافة نسخة للويب ⁦WOFF2⁩", "Include a WOFF2 web copy"), isOn: $web)
                .accessibilityIdentifier("workshop.web")
                .onChange(of: web) { _, _ in
                    product = nil; mayEmbed = false
                }
            if web {
                Toggle(t("لديّ حق التضمين على الويب", "I have web embedding rights"), isOn: $mayEmbed)
                    .accessibilityIdentifier("workshop.embed")
                    .onChange(of: mayEmbed) { _, _ in product = nil }
            }
            Button(t("إنشاء النسخة والتحقق منها", "Convert and verify")) {
                let name = family, includeWeb = web, permission = authorized
                product = nil
                run(
                    .verification,
                    work: {
                        try face.convert(family: name, web: includeWeb, authorized: permission)
                    }
                ) { product = $0 }
            }
            .id(Step.convert)
            .accessibilityIdentifier("workshop.convert")
            .disabled(!authorized || family.isEmpty)
            if let product, authorized {
                Text(
                    t(
                        "تطابقت الحروف ومواضعها في عينات الاختبار على هذا الجهاز.",
                        "Glyphs and positions matched on this device’s test samples."))
                    .accessibilityIdentifier("workshop.verified")
                ForEach(product.files.keys.sorted(), id: \.self) { file in
                    Text(verbatim: file).font(.caption).textSelection(.enabled)
                }
                Button(t("حفظ النسخة والتقرير في مجلد جديد", "Save copy and report in a new folder")) {
                    choose(.package)
                }
                .id(Step.save)
                .accessibilityIdentifier("workshop.save")
            }
        }
    }

    private var unicode: some View {
        Section(t("نص يونيكود مستقل", "Independent Unicode text")) {
            TextEditor(text: $text)
                .frame(minHeight: 120)
                .accessibilityLabel(t("النص المشكول", "Vocalized text"))
            Button(t("نسخ النص", "Copy text")) {
                UIPasteboard.general.string = text
                message = t("نُسخ النص.", "Text copied.")
            }.disabled(text.isEmpty)
            Button(t("حفظ النص في مجلد جديد", "Save text in a new folder")) { choose(.text) }.disabled(text.isEmpty)
        }
    }

    private func format(_ face: WorkshopFace) -> String {
        let outline = face.file.tables["glyf"] != nil ? "TrueType" : face.file.tables["CFF "] != nil ? "CFF" : "CFF2"
        return "⁦" + outline + "⁩ · " + (face.axes.isEmpty ? t("ثابت", "Static") : t("متغيّر", "Variable"))
    }

    private func choose(_ destination: Destination) {
        picker = destination
        picking = true
    }

    private func revoke() {
        mayModify = false
        mayEmbed = false
        product = nil
    }

    private func reset() {
        revoke()
        face = nil
        settings = [:]
        mayPreview = false
        family = ""
        web = false
    }

    private func inspect(_ bytes: Data, index: Int, included: Bool = false) {
        reset()
        selected = index
        run(.read, work: { try WorkshopFace(data: bytes, index: index) }) { result in
            guard !included || result.sourceDigest == WorkshopStorage.sampleDigest else {
                failure = .read
                return
            }
            face = result
            if included { family = "Kitab Local" }
        }
    }

    private func picked(_ url: URL, included: Bool = false) {
        if picker == .font {
            reset()
            input = nil
            count = 0
            run(
                .read,
                work: {
                    let bytes = try WorkshopStorage.read(url)
                    return try (bytes, WorkshopFile.offsets(bytes).count)
                }
            ) { bytes, count in
                self.input = bytes
                self.count = count
                inspect(bytes, index: 0, included: included)
            }
        } else {
            let copy = picker == .package ? product : nil
            guard picker == .text || (authorized && copy != nil) else { failure = .permission; return }
            let value = text
            run(
                .write,
                work: {
                    let files = try copy?.package() ?? ["Text.txt": Data(value.utf8)]
                    return try WorkshopStorage.save(files, name: copy?.name ?? "Unicode", to: url)
                }
            ) { path in message = t("حُفظ في ", "Saved in ") + "⁦" + path + "⁩" }
        }
    }

    private func run<T: Sendable>(
        _ fallback: WorkshopError, work: @escaping @Sendable () throws -> T,
        apply: @escaping @MainActor (T) -> Void
    ) {
        failure = nil
        message = ""
        operation = Task {
            let job = Task.detached(priority: .userInitiated, operation: work)
            do {
                let value = try await withTaskCancellationHandler(
                    operation: { try await job.value }, onCancel: { job.cancel() })
                operation = nil
                if !Task.isCancelled { apply(value) }
            } catch {
                operation = nil
                if !Task.isCancelled { failure = (error as? WorkshopError) ?? fallback }
            }
        }
    }

    private func problem(_ error: WorkshopError) -> some View {
        Label(reason(error), systemImage: "exclamationmark.triangle")
            .font(.callout).fixedSize(horizontal: false, vertical: true)
    }

    private func reason(_ error: WorkshopError) -> String {
        switch error {
        case .invalid:
            return t("ملف تالف أو غير متسق. اختر نسخة سليمة.", "Invalid or inconsistent file. Choose a clean copy.")
        case .limit:
            return t(
                "تجاوز الملف حدود الحجم أو التعقيد. اختر وجهًا أصغر.",
                "Size or complexity limit exceeded. Choose a smaller face.")
        case .format:
            return t("صيغة غير مدعومة. اختر ملف خط مستقلًا.", "Unsupported format. Choose a standalone font file.")
        case .cloud:
            return t(
                "اختر مجلدًا على الجهاز أو نسخة محلية من الملف. تعذّر استخدام هذا الموقع دون اتصال.",
                "Choose a folder on this device or a local copy of the file. This location is unavailable offline.")
        case .read:
            return t(
                "تعذّرت القراءة. احفظ نسخة على الجهاز ثم أعد اختيارها.",
                "Cannot read the file. Save a local copy and select it again.")
        case .permission:
            return t(
                "لا يمكن تصدير هذا الخط مع القيود الحالية. احفظ النص فقط.",
                "Current permissions prevent font export. Save the text instead.")
        case .layout:
            return t(
                "جداول الحروف أو مواضع الحركات غير متوافقة. استخدم نص يونيكود.",
                "Incompatible glyph or positioning tables. Use Unicode text.")
        case .duplicate:
            return t("يتضمّن الخط تشكيلًا آليًا. اختر الأصل.", "This face already predicts marks. Choose its original.")
        case .variable:
            return t("تعذّر التحقّق من المحاور. اختر وجهًا ثابتًا.", "Cannot verify the axes. Select a static face.")
        case .outlines:
            return t(
                "لا يمكن تعديل بنية هذا الخط بأمان. احفظ النص فقط.",
                "This outline or layout type cannot be safely modified. Save text only.")
        case .missing(let codes):
            return t("محارف ناقصة. اختر خطًا آخر. ", "Missing glyphs. Choose another face. ") + "⁦"
                + codes.map { String(format: "U+%04X", $0) }.joined(separator: " ") + "⁩"
        case .name:
            return t(
                "استخدم اسمًا جديدًا من حرفين إلى ٣٦ حرفًا لاتينيًا مع أرقام أو مسافات أو شرطات.",
                "Use a different 2–36 character name starting with a Latin letter. Digits, spaces and hyphens are allowed."
            )
        case .rules:
            return t(
                "ملفات التحويل مفقودة أو تالفة. استخدم النص وأعد تثبيت التطبيق.",
                "Missing or damaged conversion resources. Use text and reinstall the app.")
        case .verification:
            return t(
                "لم تتطابق نتائج التحقق. اختر خطًا آخر أو احفظ النص.",
                "Verification failed. Choose another face or save the text.")
        case .write:
            return t(
                "تعذّر الحفظ. تحقق من المساحة واختر مجلدًا محليًا آخر.",
                "Could not save. Check free space and choose another local folder.")
        }
    }
}

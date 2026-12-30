"""Offline desktop client. Keep all imported font parsing in disposable child processes."""
import base64
import multiprocessing
import tempfile
import time
from pathlib import Path

from PySide6.QtCore import QLocale, Qt, QTimer
from PySide6.QtGui import QFont, QPixmap
from PySide6.QtWidgets import (
    QApplication, QCheckBox, QComboBox, QDoubleSpinBox, QFileDialog, QFormLayout,
    QHBoxLayout, QLabel, QLineEdit, QMainWindow, QMessageBox, QPlainTextEdit,
    QProgressBar, QPushButton, QScrollArea, QTabWidget, QVBoxLayout, QWidget,
)

from workshop_jobs import poll_job, run_job, save_package

MESSAGES = {
    "local": ("Choose a downloaded, regular local file.", "اختر ملفًا محليًا عاديًا بعد تنزيله."),
    "changed": ("The file changed. Open it again.", "تغيّر الملف. افتحه من جديد."),
    "large": ("File or tables exceed safe limits. Choose a smaller file.", "تجاوز الملف أو جداوله الحد الآمن. اختر ملفًا أصغر."),
    "invalid": ("Unreadable font. Try another local copy.", "تعذّرت قراءة الخط. جرّب نسخة محلية أخرى."),
    "color": ("Color or bitmap outlines are unsupported.", "لا يمكن تحويل الخطوط الملوّنة أو النقطية."),
    "outline": ("No supported outline set.", "لا تتوفر رسوم حروف مدعومة."),
    "tables": ("Required font tables are missing.", "بعض جداول الخط الأساسية مفقودة."),
    "enhanced": ("Already enhanced. Select the original.", "سبق تحويل الخط. اختر النسخة الأصلية."),
    "restricted": ("Restricted or unknown embedding rights.", "صلاحيات التضمين مقيّدة أو مجهولة."),
    "signed": ("Signed font. Obtain an authorized unsigned original.", "الخط موقّع. استخدم أصلًا غير موقّع ومصرّحًا به."),
    "missing": ("Missing Arabic letters or marks", "تنقص الخط حروف أو حركات"),
    "position": ("No mark positioning.", "لا يتوفر ضبط مواضع الحركات."),
    "joining": ("Arabic shaping is incomplete.", "وصل الحروف العربية غير مكتمل."),
    "classes": ("Missing glyph classes.", "تصنيفات الحروف مفقودة."),
    "alias": ("Multiple characters share one drawing.", "تتشارك حروف مختلفة رسمًا واحدًا."),
    "face": ("Select a different face.", "اختر وجهًا آخر."),
    "axis": ("Select an available style or axis value.", "اختر نمطًا أو قيمة محور متاحة."),
    "embedding": ("Web embedding blocked. Use desktop only.", "تضمين الويب محظور. اختر سطح المكتب فقط."),
    "glyphs": ("Too many glyphs or rules. Choose a smaller font.", "تجاوز عدد الرسوم أو القواعد الحد. اختر خطًا أصغر."),
    "recursion": ("Unsafe nested glyphs. Choose another font.", "تداخل رسوم غير آمن. اختر خطًا آخر."),
    "family": ("Use a new name of 1–48 Latin letters, digits, spaces or hyphens.", "اختر اسمًا جديدًا من حرف إلى ٤٨ بحروف لاتينية وأرقام ومسافات وشرطات."),
    "integrity": ("Resource check failed. Reinstall from a trusted copy.", "فشل التحقق من الموارد. أعد التثبيت من نسخة موثوقة."),
    "preview": ("Preview unavailable. Use the Unicode tab.", "تعذّرت المعاينة. استخدم تبويب يونيكود."),
    "text": ("Choose up to 16,000 characters at a time.", "اختر حتى ١٦ ألف محرف في كل مرة."),
    "rights": ("Confirm rights for the selected outputs.", "أكد صلاحياتك للمخرجات المختارة."),
    "format": ("Choose at least one format.", "اختر صيغة واحدة على الأقل."),
    "storage": ("Check free space and choose a writable local disk that supports hard links.", "تحقق من المساحة واختر قرصًا محليًا قابلًا للكتابة يدعم الروابط الصلبة."),
    "verify": ("Conversion or layout verification failed. Try another face or use Unicode.", "تعذّر التحويل أو التحقق من التنسيق. جرّب وجهًا آخر أو استخدم يونيكود."),
    "interrupted": ("Processing was interrupted. Your original is unchanged. Try again.",
                    "انقطعت المعالجة. لم يتغيّر الملف الأصلي. أعد المحاولة."),
    "timeout": ("Processing stopped at a safety limit. Try a smaller file.", "توقفت المعالجة عند حد الأمان. جرّب ملفًا أصغر."),
    "cancel": ("Cancelled. Nothing was exported.", "أُلغيت العملية دون تصدير."),
}


class Window(QMainWindow):
    def __init__(self):
        super().__init__()
        self.ar = QLocale.system().language() == QLocale.Language.Arabic
        self.process = self.stage = self.info = self.path = None
        self.timer = QTimer(self)
        self.timer.timeout.connect(self.poll)
        self.resize(880, 820)
        self.setStyleSheet("""
            QTabWidget::pane { border: 1px solid palette(mid); border-radius: 10px; }
            QTabBar::tab { padding: 10px 18px; min-height: 24px; }
            QTabBar::tab:selected { border-bottom: 3px solid palette(highlight); font-weight: 600; }
            QLineEdit, QComboBox, QDoubleSpinBox, QPlainTextEdit {
                background: palette(base); border: 1px solid palette(mid); border-radius: 7px;
                padding: 6px 9px; selection-background-color: palette(highlight);
            }
            QLineEdit, QComboBox, QDoubleSpinBox { min-height: 30px; }
            QCheckBox { min-height: 36px; spacing: 8px; }
            QPushButton { padding: 0 14px; border: 1px solid palette(mid); border-radius: 8px; }
            QPushButton:hover, QPushButton:focus { border-color: palette(highlight); }
            QPushButton#save:enabled { background: #086458; color: white; font-weight: 600; }
            QPushButton#save:focus { border: 2px solid palette(highlight); }
            QScrollArea { border: none; }
        """)
        self.render()

    def t(self, en, ar):
        return ar if self.ar else en

    def msg(self, code):
        return self.t(*MESSAGES.get(code, MESSAGES["invalid"]))

    def label(self, en, ar):
        item = QLabel(self.t(en, ar))
        item.setTextFormat(Qt.TextFormat.PlainText)
        item.setWordWrap(True)
        return item

    def button(self, en, ar, action):
        item = QPushButton(self.t(en, ar))
        item.clicked.connect(action)
        item.setMinimumHeight(44)
        return item

    def switch(self):
        source, result, tab = self.source.toPlainText(), self.result.toPlainText(), self.tabs.currentIndex()
        family = self.family.text()
        face = self.faces.currentIndex()
        self.ar = not self.ar
        self.render()
        self.source.setPlainText(source)
        self.result.setPlainText(result)
        self.tabs.setCurrentIndex(tab)
        self.family.setText(family)
        if self.info:
            self.load_faces(face)

    def render(self):
        self.setLayoutDirection(Qt.LayoutDirection.RightToLeft if self.ar else Qt.LayoutDirection.LeftToRight)
        self.setWindowTitle(self.t("Tashkeel Kitab · Font workshop", "تشكيل كتاب · ورشة الخطوط"))
        root = QWidget()
        outer = QVBoxLayout(root)
        outer.setContentsMargins(20, 16, 20, 16)
        header = QHBoxLayout()
        intro = QVBoxLayout()
        heading = self.label("Font workshop", "ورشة الخطوط")
        title = QFont(heading.font())
        title.setPointSize(21)
        title.setBold(True)
        heading.setFont(title)
        intro.addWidget(heading)
        intro.addWidget(self.label("Everything stays on this device. Original files are never replaced.",
                                    "تجري المعالجة على هذا الجهاز وتبقى ملفاتك الأصلية كما هي."), 1)
        header.addLayout(intro, 1)
        self.language = self.button("العربية", "English", self.switch)
        header.addWidget(self.language)
        header.addWidget(self.button("Help", "المساعدة", self.help))
        outer.addLayout(header)
        self.tabs = QTabWidget()
        outer.addWidget(self.tabs)
        panel = QWidget()
        layout = QVBoxLayout(panel)
        scroll = QScrollArea()
        scroll.setWidgetResizable(True)
        scroll.setWidget(panel)
        self.tabs.addTab(scroll, self.t("Convert a font", "تحويل خط"))
        row = QHBoxLayout()
        row.addWidget(self.button("Open local font…", "فتح خط محلي…", self.pick))
        self.faces = QComboBox()
        self.faces.setMinimumContentsLength(15)
        self.faces.setSizeAdjustPolicy(QComboBox.SizeAdjustPolicy.AdjustToMinimumContentsLengthWithIcon)
        self.faces.setAccessibleName(self.t("Face and style", "وجه الخط ونمطه"))
        self.faces.currentIndexChanged.connect(self.show_face)
        row.addWidget(self.faces, 1)
        layout.addLayout(row)
        self.report = QPlainTextEdit()
        self.report.setReadOnly(True)
        self.report.setAccessibleName(self.t("Compatibility and rights", "التوافق والحقوق"))
        self.report.setMaximumHeight(125)
        self.report.setPlainText(self.t("Choose TTF, OTF, TTC, OTC, WOFF or WOFF2. You can also start with Unicode.",
                                        "اختر ملف خط محليًا أو ابدأ بالنص في تبويب يونيكود."))
        layout.addWidget(self.report)
        self.options = QFormLayout()
        layout.addLayout(self.options)
        self.preview_button = self.button("I have permission to preview this face · Preview", "لديّ إذن بمعاينة هذا الوجه · معاينة", self.start_preview)
        self.preview_button.setEnabled(False)
        layout.addWidget(self.preview_button)
        self.images = QFormLayout()
        layout.addLayout(self.images)
        self.family = QLineEdit()
        self.family.setMaxLength(48)
        self.family.setPlaceholderText(self.t("New family in Latin characters", "اسم جديد بحروف لاتينية"))
        names = QFormLayout()
        names.addRow(self.t("Export family", "اسم العائلة المصدّرة"), self.family)
        layout.addLayout(names)
        formats = QHBoxLayout()
        self.desktop = QCheckBox(self.t("Desktop · TTF / OTF", "سطح المكتب · TTF / OTF"))
        self.desktop.setChecked(True)
        self.web = QCheckBox(self.t("Web · WOFF2", "الويب · WOFF2"))
        self.web.toggled.connect(self.web_changed)
        formats.addWidget(self.desktop)
        formats.addWidget(self.web)
        layout.addLayout(formats)
        self.modify = QCheckBox(self.t("My licence permits modification, export and this new name.",
                                        "يسمح ترخيصي بالتعديل والتصدير والاسم الجديد."))
        self.embed = QCheckBox(self.t("My licence also permits web embedding.", "يسمح ترخيصي أيضًا بالتضمين على الويب."))
        self.embed.setVisible(False)
        layout.addWidget(self.modify)
        layout.addWidget(self.embed)
        self.family.textEdited.connect(lambda: self.modify.setChecked(False))
        self.desktop.toggled.connect(lambda: self.modify.setChecked(False))
        layout.addWidget(self.label("Check reserved names and separate distribution rights. File flags alone cannot grant permission.",
                                    "راجع الأسماء المحجوزة وحق إعادة التوزيع المستقل. بيانات الملف وحدها لا تمنح الإذن."))
        self.convert = self.button("Convert, verify and save a new ZIP…", "تحويل وتحقّق وحفظ في أرشيف جديد…", self.export)
        self.convert.setObjectName("save")
        self.convert.setEnabled(False)
        layout.addWidget(self.convert)
        layout.addStretch()
        self.text_tab()
        self.status = self.label("Ready", "جاهز")
        self.status.setTextInteractionFlags(Qt.TextInteractionFlag.TextSelectableByMouse)
        outer.addWidget(self.status)
        footer = QHBoxLayout()
        self.busy = QProgressBar()
        self.busy.setRange(0, 0)
        self.stop = self.button("Cancel", "إلغاء", self.cancel)
        footer.addWidget(self.busy)
        footer.addWidget(self.stop)
        outer.addLayout(footer)
        self.setCentralWidget(root)
        self.working(False)

    def text_tab(self):
        page = QWidget()
        self.tabs.addTab(page, self.t("Unicode text", "نص يونيكود"))
        layout = QVBoxLayout(page)
        layout.addWidget(self.label("System font fallback · Enter text with or without a font file. Existing marks stay in place.",
                                    "عرض بخط النظام البديل · اكتب النص ولو دون ملف خط. تبقى الحركات المكتوبة كما هي."))
        self.source, self.result = QPlainTextEdit(), QPlainTextEdit()
        for field, title in [(self.source, self.t("Original", "الأصل")), (self.result, self.t("Review", "مراجعة"))]:
            font = QFont(field.font())
            font.setPointSize(19)
            field.setFont(font)
            field.setAccessibleName(title)
            field.setLayoutDirection(Qt.LayoutDirection.RightToLeft)
        self.source.setPlaceholderText("جاء الطالب")
        self.source.textChanged.connect(self.result.clear)
        self.source.textChanged.connect(self.clear_images)
        self.result.textChanged.connect(self.clear_images)
        layout.addWidget(self.source)
        layout.addWidget(self.button("Suggest marks with Kitab", "اقتراح الحركات بخط كتاب",
                                     lambda: self.start("text", text=self.source.toPlainText())))
        layout.addWidget(self.label("Review and edit these suggestions before copying. Endings can be wrong.",
                                    "راجع المقترحات وعدّلها قبل النسخ. قد تخطئ حركات الإعراب."))
        layout.addWidget(self.result)
        layout.addWidget(self.button("Copy reviewed text", "نسخ النص المراجَع", self.copy))

    def copy(self):
        if self.result.toPlainText():
            QApplication.clipboard().setText(self.result.toPlainText())
            self.status.setText(self.t("Text copied.", "نُسخ النص."))

    def help(self):
        QMessageBox.information(self, self.windowTitle(), self.t(
            "Open a local font and read its licence. Preview only if allowed. Choose a face and axes to freeze one static style. "
            "The preview uses your Unicode tab text or an example. Your text is never packaged. "
            "Unzip the verified package and open the TTF or OTF to install it. WOFF2 is for web pages. "
            "Automatic marks are visual. Use Unicode for copyable marks. Distribute only with separate permission.",
            "افتح خطًا محليًا وراجع ترخيصه قبل المعاينة. اختر الوجه والمحاور لتثبيت نمط واحد. "
            "تعرض المعاينة نص تبويب يونيكود أو مثالًا ولا يُحفظ النص مع الخط. "
            "فك ضغط الحزمة وافتح ملف الخط لتثبيته. صيغة الويب مخصّصة للصفحات. "
            "الحركات التلقائية للعرض فقط. للنسخ استخدم يونيكود. تتطلب إعادة التوزيع إذنًا مستقلًا."))

    def pick(self):
        path, _ = QFileDialog.getOpenFileName(self, self.t("Choose a downloaded font", "اختر خطًا منزّلًا"))
        if not path:
            return
        self.path, self.info = path, None
        self.faces.clear()
        self.report.clear()
        self.reset_face()
        self.start("inspect", path=path)

    def load_faces(self, index=0):
        self.faces.blockSignals(True)
        self.faces.clear()
        for i, f in enumerate(self.info["faces"]):
            self.faces.addItem(f"{i + 1} · {f['family']} · {f['style']}")
        self.faces.setCurrentIndex(index)
        self.faces.blockSignals(False)
        self.show_face(index)

    def web_changed(self, value):
        self.embed.setVisible(value)
        self.embed.setChecked(False)
        self.modify.setChecked(False)

    def clear_images(self):
        while self.images.rowCount():
            self.images.removeRow(0)

    def reset_face(self):
        self.clear_images()
        while self.options.rowCount():
            self.options.removeRow(0)
        self.axes = {}
        self.modify.setChecked(False)
        self.embed.setChecked(False)
        self.web.setChecked(False)
        self.convert.setEnabled(False)
        self.preview_button.setEnabled(False)

    def show_face(self, index):
        self.reset_face()
        if index < 0:
            return
        face = self.info["faces"][index]
        issues = face["issues"]
        blocked_web = bool((face["fsType"] or 0) & 12)
        self.web.setEnabled(not blocked_web)
        self.convert.setEnabled(not issues)
        self.preview_button.setEnabled(not set(issues) - {"restricted", "signed", "alias"})
        kind = self.info["format"]
        if kind == "collection":
            kind = self.t("Collection", "مجموعة")
        lines = [f"{kind} · {face['outline']} · fsType {face['fsType'] if face['fsType'] is not None else '—'}"]
        if issues:
            lines.extend(self.msg(code) for code in issues)
            lines.append(" ".join(face["missing"]))
            lines.append(self.t("Choose a different face or use Unicode text.", "اختر وجهًا آخر أو استخدم نص يونيكود."))
        else:
            lines.append(self.t("Eligible for verification after conversion.", "مؤهّل للتحقق بعد التحويل."))
        if blocked_web:
            lines.append(self.msg("embedding"))
        lines.extend(face["license"] or [self.t("No embedded licence. Check the original terms.", "لا يوجد ترخيص مضمّن. راجع الشروط الأصلية.")])
        self.report.setPlainText("\n".join(lines))
        if face["axes"]:
            styles = QComboBox()
            styles.addItem(self.t("Default", "الافتراضي"))
            styles.addItems([i["name"] for i in face["instances"]])
            self.options.addRow(self.t("Static instance", "نسخة ثابتة"), styles)
            for axis in face["axes"]:
                spin = QDoubleSpinBox()
                spin.setDecimals(5)
                spin.setRange(axis["low"], axis["high"])
                spin.setValue(axis["default"])
                spin.valueChanged.connect(self.clear_images)
                spin.valueChanged.connect(lambda: self.modify.setChecked(False))
                self.axes[axis["tag"]] = spin
                names = {"wght": "الوزن", "wdth": "العرض", "opsz": "الحجم البصري",
                         "ital": "الميل", "slnt": "درجة الميل"}
                title = names.get(axis["tag"], "محور") if self.ar else axis["name"]
                self.options.addRow(f"{title} (\u2066{axis['tag']}\u2069)", spin)
            def choose(i):
                for axis in face["axes"]:
                    key = axis["tag"]
                    self.axes[key].setValue(face["instances"][i-1]["axes"][key] if i else axis["default"])
            styles.currentIndexChanged.connect(choose)

    def selection(self):
        return dict(path=self.path, sha256=self.info["sha256"], face=self.faces.currentIndex(),
                    axes={k: v.value() for k, v in self.axes.items()})

    def start_preview(self):
        self.clear_images()
        self.start("preview", **self.selection(), text=self.source.toPlainText().split("\n")[0][:40] or "السلام عليكم",
                   reviewed=self.result.toPlainText().split("\n")[0][:55])

    def export(self):
        formats = [tag for tag, choice in (("desktop", self.desktop), ("web", self.web)) if choice.isChecked()]
        if not formats:
            return self.status.setText(self.msg("format"))
        if not self.modify.isChecked() or ("web" in formats and not self.embed.isChecked()):
            return self.status.setText(self.msg("rights"))
        if not self.family.text().strip():
            return self.status.setText(self.msg("family"))
        folder = QFileDialog.getExistingDirectory(self, self.t("Save a new package in…", "حفظ حزمة جديدة في…"))
        if folder:
            try:
                self.stage = tempfile.TemporaryDirectory(prefix=".workshop-", dir=folder)
            except OSError:
                return self.status.setText(self.msg("storage"))
            self.start("export", **self.selection(), family=self.family.text(), formats=formats,
                       modify=self.modify.isChecked(), embed=self.embed.isChecked(), stage=self.stage.name)

    def working(self, value):
        self.tabs.setEnabled(not value)
        self.language.setEnabled(not value)
        self.busy.setVisible(value)
        self.stop.setVisible(value)

    def start(self, action, **options):
        self.action = action
        self.working(True)
        self.status.setText(self.t("Working locally…", "تجري المعالجة محليًا…"))
        ctx = multiprocessing.get_context("spawn")
        self.receiver, sender = ctx.Pipe(duplex=False)
        self.process = ctx.Process(target=run_job, args=(sender, dict(action=action, **options)), daemon=True)
        self.deadline = time.monotonic() + (1800 if action == "export" else 90)
        try:
            self.process.start()
        except OSError:
            self.process = None
            self.finish(error="storage")
        finally:
            sender.close()
        if self.process:
            self.timer.start(100)

    def poll(self):
        if self.process is None:
            return
        response = poll_job(self.receiver, self.process, expired=time.monotonic() > self.deadline)
        if response is not None:
            self.finish(**response)

    def cancel(self):
        self.finish(error="cancel")

    def closeEvent(self, event):
        if self.process:
            self.cancel()
        event.accept()

    def finish(self, result=None, error=None):
        self.timer.stop()
        if self.process:
            if self.process.is_alive():
                self.process.kill()
            self.process.join()
            self.process.close()
            self.process = None
        self.receiver.close()
        self.working(False)
        self.status.setText(self.msg(error) if error else self.t("Ready", "جاهز"))
        try:
            if error:
                return
            if self.action == "inspect":
                self.info = result
                self.load_faces()
            elif self.action == "text":
                self.result.setPlainText(result)
            elif self.action == "preview":
                titles = [self.t("Original", "الأصل"), self.t("Manual", "يدوي"),
                          self.t("Kitab suggestion", "اقتراح كتاب"), self.t("Mixed", "مختلط")]
                for title, line in zip(titles, result, strict=True):
                    item = QLabel()
                    image = QPixmap()
                    image.loadFromData(base64.b64decode(line))
                    item.setPixmap(image.scaledToWidth(530, Qt.TransformationMode.SmoothTransformation))
                    item.setAccessibleName(title)
                    self.images.addRow(title, item)
            elif self.action == "export":
                path = save_package(Path(self.stage.name), result["name"])
                checks = sum(sum(item.values()) for item in result["checks"].values())
                self.status.setText(self.t(f"Verified {checks} shaping checks. Saved {path}",
                                           f"نجح التحقق من العرض في ⁦{checks}⁩ حالة. حُفظ الملف ⁦{path}⁩"))
        except (OSError, ValueError):
            self.status.setText(self.msg("storage"))
        finally:
            if self.stage:
                self.stage.cleanup()
                self.stage = None


def main():
    app = QApplication([])
    window = Window()
    window.show()
    return app.exec()

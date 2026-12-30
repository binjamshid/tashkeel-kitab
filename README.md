# Tashkeel Keyboard · لوحة التشكيل

An Arabic iPhone and iPad keyboard and writing app built on [iEasyBooks’ Tashkeel Kitab](https://github.com/ieasybooks/tashkeel-kitab). The extension inserts real Unicode text. The marks stay with the words when you paste into an app that uses a different font. It works offline with **Allow Full Access** turned off.

## Enable and type

1. Install the containing app. In Settings open **General → Keyboard → Keyboards → Add New Keyboard** and choose **Tashkeel**.
2. Open a text field and hold the globe to select the keyboard.
3. **Direct** types immediately. Tap the vowel key for fathatan or hold and slide to another mark. Hold a letter for its other forms. Hold Space and slide to move the caret.
4. Choose **Full** to compose a vocalized word above the keys. **Internal** omits the predicted grammatical vowel. **Endings** adds just the supported grammatical mark. These modes preserve typed marks. Look for alternate readings when a word has more than one likely analysis.
5. Space enters the pending word followed by a space. The checkmark or a preview enters it without a space. Choose the original spelling for a single word without changing modes. Confirm the last word **before** tapping Send in another app, moving the caret, switching keyboards or leaving the field. An unconfirmed word is still on the keyboard and can be discarded. A fresh Return tap performs the field action.

On a full-width iPad, swipe down on a key for its upper character or use Shift. The number row stays on screen. Use **abc** for Latin letters, and the keyboard button to dismiss. The floating layout uses compact phone-style rows. On iPhone the smiley opens four pages of local emoji.

The host can restrict keyboard access or surrounding text. Secure and phone fields may use the system keyboard. Direct typing remains available when composition is unsuitable. Select a complete phrase with visible boundaries to review compatible suggestions, or use the app for longer passages. The app keeps your original separate and only writes to the clipboard when you choose Copy. It does not save drafts or send text to a service.

Proofread predictions. Keyboard suggestions use the current word and up to two preceding words. Later words never rewrite earlier ones. A complete passage can give different results. The font project's benchmark figures below refer only to its own evaluator and corpora.

## Offline analysis and font workshop

This branch adds an on-device editor and a smaller keyboard path. The **Grammar and review** section is organized by occurrence. Open the occurrence to inspect the proposed role, state, sign, governor and reason, where available. Choose a reading, keep the original or undo a preview choice. Use **Fill unmarked letters only** to keep entire marked letters intact. For long passages the editor uses overlapping windows up to a total input limit of 262,144 UTF-16 units. Some words will have limited context. Manual marks remain authoritative.

Try **فَلْيَكْتُبِ الطَّالِبُ الدَّرْسَ**, **جَاءَ الطَّالِبُ لِيَكْتُبَ الدَّرْسَ** and **إِنَّ الطَّالِبَ لَيَكْتُبُ الدَّرْسَ**. The first is a command. A linking kasra is visible on the verb even though its grammatical sign is sukūn. The second expresses purpose. The third adds emphasis. An isolated **ليكتب** offers more than one reading.

While analysis is running, select **Stop** to keep the original without accepting a partial result. **Analyze again** restarts that passage. Editing the source also starts a fresh preview. **Original** remains available for copying.

In a longer passage, open **Grammar and review** and search for a whole word. The list shows each occurrence with its surrounding text. Compare **جاء الطالب** with **رأيت الطالب**. The last letter is ب in both, but the expected endings differ. The card names each printed mark and shows the grammatical carrier separately when a suffix follows. Ordinary internal tatweel stays in place. A vowel written on the stretch itself needs manual review.

A word can have several meanings. Compare **رَفَعَ الحارسُ العَلَمَ** and **طَلَبَ الطالبُ العِلْمَ**. The review panel can show a gloss for the proposed meaning and each supported alternative. For **كِتَابَهُ** it separates the grammatical ending on ب from the final vowel on ه. A pronunciation note for pausing is separate from the copyable text. A related example illustrates the analysis without attributing the user's sentence to that source.

قد يتغيّر معنى الكلمة بتغيّر حركاتها. قارن بين **رَفَعَ الحارسُ العَلَمَ** و**طَلَبَ الطالبُ العِلْمَ**. افتح الإعراب والمراجعة لرؤية المعنى والقراءات المحتملة. في **كِتَابَهُ** تظهر فتحة الباء وعلامة الضمير كلٌّ في موضعه. إرشاد الوقف لا يغيّر النص المنسوخ، والشاهد على القاعدة لا يعني أن كلامك مقتبس منه.

Try **اجتهد الطالب اجتهادا** and **اجتهد تنجح**. In the first, the verbal noun reinforces a past action. In the second, the verb answers a request. A causal فاء changes the ending in **اجتهد فتنجحَ**. Select a different available ending to review the whole reading. The short-clause rules cover specific forms and meanings. Check the explanation before accepting it.

جرّب **اجتهد الطالب اجتهادا** ثم **اجتهد تنجح**. في الأولى مصدر يؤكّد فعلًا ماضيًا. في الثانية قد يكون المضارع جوابًا للطلب فيُجزَم. ومع فاء السببيّة يُنصَب في **اجتهد فتنجحَ**. اختر حركة أخرى من البدائل لتراجع أثرها في التحليل. لهذه القواعد صيغ محدّدة، فراجع التعليل قبل القبول.

**Sources and examples → Find grammatical examples** searches the full local verse index. Combine a word, role, case or mood, and sign. **Accusative with kasra** illustrates how a printed kasra can represent the accusative. Search **الكبرى** and open 20:23 to compare two possible functions with the same spelling. The result shows which segment matched.

**Sources and examples** checks local text and browses 84 annotated passages. For a protected match, the relevant word shows its passage note before the automatic analysis. The note applies only to the annotated span. See the [linguistic replay](docs/qa/offline/linguistic-replay.md) for alternative interpretations and a [local review page](docs/qa/offline/review.html) for independent annotation. The numbered Quran text is a verbatim [Tanzil Project](https://tanzil.net/) Simple Plain download. The local notes are limited and await independent review. Treat a match as evidence for an edition and span only. Verify any quotation and interpretation with the original source. Opening an external source link is optional.

For a numbered verse, choose **Verify by surah and verse → Word-by-word grammar**. Each occurrence has its own entry. The [MASAQ reference](docs/qa/offline/numbered-grammar.md) covers 77,797 of 77,800 positions. Three spelling differences are marked as unavailable. A complete, isolated match also shows this sourced reading in the word card, separately from the automatic analysis. Fragments never inherit an attribution. The index and its credit stay in the app.

For short, repeated or embedded wording, open the matching occurrence, review the source, then choose **Use reading in preview**. One action adds the compatible marks to that occurrence in Full preview. **Undo last choice** restores the previous readings. Different letters, conflicting marks and competing user choices block the action. Choosing a reading never verifies an attribution.

إذا ورد الشاهد ضمن كلام آخر أو وافق أكثر من موضع، افتح الموضع المطلوب وقارن ضبطه بالمصدر، ثم اختر **استخدم الضبط في المعاينة**. يمكنك التراجع عن ضبط المقطع دفعةً واحدة. يبقى الأصل محفوظًا، ولا يثبت اختيار الضبط نسبة الكلام إلى مصدر بعينه.

**Check poetic meter** in the review panel compares a single half-line or a pair separated by a line break or `//`. The check preserves the written ending, shows alternative patterns and can offer an existing reading that fits the other half. It cannot establish authorship or settle an ambiguous grammatical reading.

من الإعراب والمراجعة اختر **فحص الوزن الشعري** لمقارنة الشطرين. افصل بينهما بسطر جديد أو بعلامة `//`. يعرض الفحص صور الوزن المحتملة ولا يُغيِّر النص. لا تكفي موافقة الوزن لإثبات النسبة أو ترجيح وجه الإعراب.

Choose **Font workshop** to inspect a local font. You need permission for the selected uses. Review the face and output name, preview, then export a verified copy. Some input formats or tables can only use the Unicode path. The [desktop workshop](desktop/README.md) also offers a local GUI. No account or server is needed for analysis or conversion. A font changes the display. Copying text from the writing app or inserting it with the keyboard includes the actual marks.

In **Font workshop**, try the included Kitab face before choosing a personal font. The sample uses the same converter and verification as an imported face. It includes its [Open Font License](https://openfontlicense.org/open-font-license-official-text/) in the saved folder. A personal font keeps its own license. Check the applicable permissions before modifying, embedding or distributing any font.

Keep the original text when exporting to PDF. A PDF may display the right marks but copy different vowels or spaces. Use the editor’s Unicode result when you need the marks to travel with the text.

See the [implementation record](docs/plans/offline-execution.md), [test protocol](docs/qa/offline/README.md), [quantized scorer](docs/qa/offline/scorer.md) and [sentence, syntax and keyboard experiments](docs/qa/offline/linguistic-replay.md). The historical upstream measurements below are for a different evaluation path. They do not certify the current engine or an arbitrary converted font.

## طريقة الاستخدام

١. بعد تثبيت التطبيق، افتح «الإعدادات» ← «عام» ← «لوحة المفاتيح» ← «لوحات المفاتيح» ← «إضافة لوحة مفاتيح جديدة»، ثم اختر «تشكيل». لا تحتاج إلى تفعيل الوصول الكامل.

٢. المس زر الكرة الأرضية مطوّلًا لاختيار اللوحة. في وضع «مباشر» تظهر الحروف في الحقل فورًا. اضغط زر الحركات لتنوين الفتح أو المسه مطوّلًا واسحب لاختيار حركة أخرى.

٣. اختر «كامل» أو «داخلي» لمعاينة الكلمة أعلى المفاتيح. يُبقي التشكيل الداخلي حركاتك اليدوية ويحذف الحركات القصيرة والتنوين والسكون المقترحة على الحرف الأخير.

٤. اضغط المسافة لإدراج الكلمة مع مسافة، أو علامة الصح لإدراجها وحدها. أكّد الكلمة قبل الإرسال أو تغيير الحقل أو تبديل اللوحة، فالكلمة التي لم تؤكّدها بعد ليست جزءًا من النص وقد تفقدها. راجع الحركات قبل اعتمادها.

على الآيباد بالعرض الكامل، اسحب المفتاح لأسفل لكتابة الرمز العلوي، أو اضغط مفتاح التبديل. يظل صف الأرقام ظاهرًا، وتعود اللوحة إلى الصفوف المختصرة عند تعويمها.

يعمل التشكيل على الجهاز. لمراجعة نص أطول، افتح التطبيق واكتب النص أو الصقه، ثم اختر الصيغة المناسبة وانسخ النتيجة. يبقى النص الأصلي منفصلًا عن المعاينة.

## التحليل وورشة الخطوط دون اتصال

قارن بين **فَلْيَكْتُبِ الطَّالِبُ الدَّرْسَ** و**جَاءَ الطَّالِبُ لِيَكْتُبَ الدَّرْسَ** و**إِنَّ الطَّالِبَ لَيَكْتُبُ الدَّرْسَ**. الأولى للأمر والكسرة فيها للوصل وعلامة الجزم السكون. والثانية للتعليل والثالثة للتوكيد. إن كتبت «ليكتب» وحدها عُرض عليك أكثر من وجه.

أثناء إعداد المعاينة اختر «إيقاف» لتحتفظ بالأصل من غير اعتماد نصّ ناقص. اختر «إعادة التحليل» للبدء من جديد. يبدأ تحليل آخر عند تعديل النصّ، ويمكنك اختيار «الأصل» لنسخه.

في النصوص الأطول، افتح «الإعراب والمراجعة» وابحث عن كلمة كاملة. يبيّن سياق كلّ موضع الفرق بين «جاء الطالبُ» و«رأيت الطالبَ». وتعرض البطاقة حركة آخر الحروف وحامل علامة الإعراب إن اختلفا. يبقى التطويل في موضعه، ويُترك ما كُتبت حركته على التطويل نفسه للمراجعة. وعند تطابق النصّ المرجعي يظهر شرح موضع الشاهد قبل اقتراح المحلّل الآلي.

اختر «الأواخر» لاقتراح حركة الإعراب، أو «كامل» لتشكيل الكلمة، أو «داخلي» لاستثناء الحركة الإعرابية المقترحة. فعّل «تشكيل الحروف الخالية من الحركات فقط» للإبقاء على كل حرف مشكول كما كتبته. افتح «الإعراب والمراجعة» ثم اختر الكلمة في موضعها لتفحّص الوجه المقترح وعلامته وتعليله. يمكنك اعتماد قراءة أخرى أو الرجوع عن الاختيار دون المساس بالأصل. قد يكون السياق محدودًا في النصوص الطويلة.

من «الشواهد ومصادرها» افتح «شواهد الإعراب في القرآن». اجمع بين الكلمة والوظيفة والحالة والعلامة أو اختر «النصب بالكسرة». ابحث عن «الكبرى» وافتح الموضع الرابع من الآية ٢٣ في سورة طه لتقارن بين وجهين في الإعراب مع اتّحاد الرسم.

ابحث في «الشواهد ومصادرها» بالنص أو القاعدة. تضمّ النسخة ٨٤ موضعًا مشروحًا. النص القرآني من [مشروع تنزيل](https://tanzil.net/). الشروح المتاحة محدودة وتحتاج إلى مراجعة مستقلة. راجع موضع الشاهد ومصدره قبل الاستشهاد به.

للقراءة من المرجع، اختر **التحقق برقم السورة والآية** ثم **إعراب ألفاظ الآية**. يشمل [فهرس مساق](docs/qa/offline/numbered-grammar.md) ٧٧٬٧٩٧ موضعًا من ٧٧٬٨٠٠. في ثلاثة مواضع حُجب التحليل لاختلاف الرسم. وإذا طابقت آيةً كاملة مستقلة، وجدت إعراب المرجع في بطاقة كل موضع إلى جانب التحليل الآلي المنفصل عنه.

افتح «ورشة الخطوط» واختر ملفًا محليًا أو جرّب خطّ كتاب المرفق. تحتفظ النسخة المحفوظة من الخطّ المرفق بترخيصه. تحقّق من إذن التعديل والتصدير، وعاين الوجه والاسم قبل حفظ نسخة جديدة. إن تعذّر تحويل الخط فبإمكانك نسخ النص المشكول من المحرّر. لا يحتاج التحليل والتحويل إلى حساب أو اتصال. احتفظ بالأصل عند التصدير إلى ملف ⁦PDF⁩، فقد تتغيّر الحركات أو المسافات عند النسخ منه.

## Privacy and support · الخصوصية والمساعدة

[سياسة الخصوصية · Privacy policy](docs/app-store/privacy.md) · [المساعدة · Keyboard help](docs/app-store/support.md)

## Development

Open [ios/Tashkeel.xcodeproj](ios/Tashkeel.xcodeproj) and select the **Tashkeel** scheme. The deployment target is iOS 17. No package installation, font installation, server, shared group or developer team is needed for the simulator. For device signing configure your own team and matching identifiers for both targets. The submission build is 1.0.0 (2).

See [the iOS build and test guide](ios/README.md) and [changes in the fork](CHANGELOG.md). The unchanged TTF and the upstream MIT and SIL Open Font License notices ship with both products. The iOS icon is original. The rest of this page documents the upstream font project.

---

# Tashkeel Kitab (v2)

**Live Modern Standard Arabic & 100% exact 6,236-ayah Quran diacritization inside an OpenType font file — zero JavaScript, zero server, zero text mutation.**

- **Live playground & downloads:** [tashkeel-kitab.ieasybooks.com](https://tashkeel-kitab.ieasybooks.com/)
- **Desktop font:** [TashkeelKitab.ttf](https://tashkeel-kitab.ieasybooks.com/TashkeelKitab.ttf) (`10.16 MB`)
- **Web font:** [TashkeelKitab.woff2](https://tashkeel-kitab.ieasybooks.com/TashkeelKitab.woff2) (`1.75 MB`)

Type plain undiacritized Arabic or any Quranic verse anywhere you can load a font — `<textarea>`, web pages, or desktop editors — and harakat + dagger alif (`ٰ`) appear live via **293,810 compiled OpenType `GSUB` rules** prepended before [Kitab](https://ieasybooks.com)'s native Arabic joining, ligatures (`لا` / `الله`), and `GPOS` mark positioning. Any haraka you type manually is preserved untouched while the font still matches the rest of the word, and copying the text leaves clean undiacritized Arabic on your clipboard.

## Verified HarfBuzz Accuracy (v2)

Evaluated end-to-end by shaping raw undiacritized text directly through real HarfBuzz (`uharfbuzz`) using `dist/TashkeelKitab.ttf` on:
1. **All 6,236 Quran ayat** (standard keyboard Imla'i spelling, 8 harakat + dagger alif `ٰ`)
2. **5M-word MSA held-out test set** (`250,043` words / `8,540` segments, split strictly by document `split_group`)
3. **Fadel et al. Tashkeela `test.txt`** (`107,291` classical words, 8-mark comparison)

| Benchmark | Full Char Acc *(incl. no-diac)* | No-Case Char Acc *(incl. no-diac)* | Full Word Acc | No-Case Word Acc | Speed |
|---|---:|---:|---:|---:|---:|
| **All 6,236 Quran Ayat** (`77,800` words / `330,709` chars) | **100.00%** | **100.00%** | **100.00%** *(6,236/6,236 ayat)* | **100.00%** | `1.21 ms/ayah` (`10,288 w/s`) |
| **5M MSA Held-Out Test** (`250,043` words) | **93.73%** *(DER 6.27%)* | **96.91%** *(DER 3.09%)* | **77.77%** | **92.20%** | `3.94 ms/seg` (`7,429 w/s`) |
| **Tashkeela Held-Out Test** (`107,291` words) | **90.47%** | **93.95%** | **72.85%** | **87.10%** | `4.74 ms/seg` (`9,063 w/s`) |

- **Longest Quran verse (Ayat al-Dayn, 2:282 — 129 words):** shapes in **`9.62 ms`** with zero HarfBuzz ops cutoffs.
- **Font stats:** `1.75 MB` WOFF2 · `10.16 MB` TTF · `2,210` glyphs · `137` GSUB lookups · `293,810` compiled rules · `18` diacritic classes (standard 8 harakat + shadda combos + `U+0670` dagger alif).

## Usage in CSS

```css
@font-face {
  font-family: "Tashkeel Kitab";
  src: url("https://tashkeel-kitab.ieasybooks.com/TashkeelKitab.woff2?v=2") format("woff2");
  font-display: swap;
}

@font-palette-values --aid-blue {
  font-family: "Tashkeel Kitab";
  base-palette: 0; /* 0: Blue, 1: Black Ink, 2: White Ink, 3: Amber, 4: Emerald */
}

.arabic-editor {
  font-family: "Tashkeel Kitab", serif;
  font-palette: --aid-blue;
  /* Optional: internal vowels only (96.91% MSA accuracy, keeps shadda & dagger alif) */
  /* font-feature-settings: "ss01" 1; */
}
```

### OpenType Features
- **Default (`ccmp`):** Full live auto-diacritization (5M MSA + 100% 6,236-ayah Quran + general Arabic syntactic case rules)
- **`ss01` (`font-feature-settings: "ss01" 1`):** Internal vowels only — hides word-final case endings while keeping shadda and dagger alif (`ٰ`)
- **`ss02` (`font-feature-settings: "ss02" 1`):** Hide all harakat including dagger alif (preserves hamzas on `أ`/`إ`)
- **`COLR` / `CPAL` (`font-palette`):** Built-in color palettes for writing-aid blue (`0`), black ink (`1`), dark-mode white (`2`), warm amber (`3`), and emerald (`4`)

## Architecture

1. **Pass 0–1 (Word Boundaries & Length-Preserving Manual-Mark Guard):** Tags word starts (`L1..L9`) and ends (`E`), and locks any letter followed by a user-typed Unicode haraka into `DL2..DL9`/`DM`/`DE` so partially vocalized words (e.g., `بِسم`, `كُتِب`) still trigger full lexicon/Quran rules on the remaining letters.
2. **Pass 2Q (`23,663` Exact Quran Rules):** Four priority tiers (`52` long/disambiguators → `23,388` 3-word left-first `(2,0)/(1,1)/(0,2)` → `209` 2-word ayat → `14` standalone 1-word ayat after bigrams) covering all 6,236 Imla'i ayat at 100.00% without interfering with surrounding MSA prose.
3. **Pass 2A/2B (`63,000` Word Bigrams):** `39,000` prev-word + `24,000` next-word contextual bigrams from 5M MSA + Tashkeela OOV backoff.
4. **Pass 2S (`193` Format 3 Syntactic Case Rules + `109` Particle Tags):** General Arabic grammar rules for prepositions + `الـ`, attached `بالـ/للـ/كالـ`, idafa heads, `إن/أن/لكن`, `أن/لن/كي`, and `لم` (including `التقاء الساكنين`) that generalize to unseen OOV words.
5. **Pass 3 (`126,113` Redundancy-Pruned Lexicon):** Extracted from the top 180,000 MSA words + 25,000 Tashkeela OOV words — stores only positions differing from the character model.
6. **Pass 4–5 (`80,732` Boundary-Aware Character 1–5-grams + Cleanup + Native Kitab Shaping):** Hierarchical backoff cascade for unseen words, followed by cleanup into Kitab's untouched `ccmp`/`init`/`medi`/`fina`/`rlig` and `GPOS` anchors.

## Rebuild & Evaluate

Place local training text splits (`data/msa5m_train.txt`, `data/msa5m_test.txt`, `data/quran_imlaei_6236.tsv`, optional Tashkeela backoff) in `data/` (gitignored), then run:

```sh
uv venv --python 3.12 .venv
uv pip install --python .venv/bin/python "fonttools[woff]" uharfbuzz brotli
.venv/bin/python scripts/build_font.py
.venv/bin/python scripts/eval_font.py
```

Build the website locally:

```sh
bun install
bun run build
```

### Preserve word context on the web

Open **Try-Kitab-Bayan.html** from the private font bundle in a local browser. Compare the seven examples, edit your own passage, or preview a second font from the device. The page embeds both Kitab faces, keeps deliberate spacing and makes no network requests. The marks drawn by a font disappear when the underlying text is pasted with an ordinary face. Use the editor or keyboard to copy actual Unicode marks.

افتح ملف **Try-Kitab-Bayan.html** من حزمة الخط في المتصفّح دون اتصال. جرّب الأمثلة السبعة أو اكتب نصّك وقارن ضبطه بخطّ من جهازك. يمكنك العودة إلى نصّك بعد استعراض الأمثلة. الحركات التي يرسمها الخط وحده لا تنتقل مع النص إلى خطّ عادي. استخدم المحرّر أو لوحة المفاتيح لنسخ الحركات مع الحروف.

To generate a fresh copy, place the verified workshop receipt beside the WOFF2 output and supply its expected font digest independently. The output path must be new.

```sh
python3 -B scripts/make_font_trial.py "$PROOF/KitabBayan-Regular.woff2" \
    --sha256 "$EXPECTED_WOFF2_SHA256" --output "$DEST/Try-Kitab-Bayan.html"
```

Keep neighboring Arabic words in the same styled text run. Enable `font-kerning: normal` and `text-rendering: optimizeLegibility` on a WOFF2 preview. For a canvas set `ctx.fontKerning = "normal"` and `ctx.textRendering = "optimizeLegibility"` after assigning the font. For ordinary prose with line breaks use `white-space: pre-line`. Preserve formatting instead for tabs and deliberate extra spaces. In WebKit, preformatted text can lose context even when canvas output agrees. Hosts that shape each word independently can lose the context needed to distinguish جاء الطالبُ from رأيت الطالبَ. The Unicode editor remains usable with a host that cannot join the run.

## Build with a different Arabic base font

The porting tool applies the automatic diacritization rules from the checked-in Tashkeel Kitab font to a local static TrueType font. It uses the base font’s outlines, Arabic joining and mark positioning. In this build, only full automatic tashkeel is added. The base font keeps its own stylistic sets and the port omits Kitab’s color palettes.

For Traditional Arabic, place the Regular font (`trado.ttf`) in `data/font-port/` once your license covers modifying the font and creating the TTF and WOFF2 outputs. Use an output family name allowed by that license. For a local test, substitute a compatible open-licensed font such as [Amiri Regular](https://github.com/aliftype/amiri/releases).

```sh
uv run --no-project --python 3.12 --with 'fonttools[woff]==4.69.1' \
  python scripts/port_font.py --base-font data/font-port/trado.ttf --family 'Tashkeel Naskh'

uv run --no-project --python 3.12 --with 'fonttools[woff]==4.69.1' --with uharfbuzz==0.57.0 \
  python scripts/check_font_port.py --base-font data/font-port/trado.ttf \
  --ttf data/font-port/output/TashkeelNaskh-Regular.ttf --family 'Tashkeel Naskh'
```

The check compares both output formats with explicitly vocalized text shaped by the base font. It covers Arabic predictions, manually entered marks, and native layout. The app, playground and downloads use the pinned Kitab build.

### Contextual case endings · ضبط أواخر الكلمات بالسياق

The optional contextual model distinguishes readings such as **جَاءَ الطَّالِبُ**, **رَأَيْتُ الطَّالِبَ** and **عَلَى الطَّالِبِ**. It uses the roles of nearby words to infer subject, object, genitive and adjective agreement. Explicit vowels take priority. Ambiguous sentences still need proofreading. The installed font works offline. The marks appear during rendering and copying preserves the original text.

تستعين هذه النسخة بسياق الجملة لضبط الفاعل والمفعول به والمضاف إليه والصفة. إذا كتبتَ حركةً بيدك فلها الأولوية. يعمل الخط محليًا، وتبقى الحركات التلقائية في العرض فقط. راجع المواضع التي تحتمل أكثر من إعراب.

Train once for both weights. Keep the input data and the generated model under the ignored `data/` directory. The reference run uses Python 3.12, `fonttools[woff]==4.69.1` and `uharfbuzz==0.57.0` in the virtual environment described above.

1. Save the [Fadel training split](https://github.com/AliOsm/arabic-text-diacritization/blob/e083579c03e489936200b69d792fd426bb576743/dataset/train.txt) and [QCRI Wikipedia corpus](https://github.com/qcri/advancing-arabic-diacritization/tree/b677f2e35818fe1cc8c71c06a250416e5e4622d1/Wikipedia_Diacritized_Corpus) as `data/fadel-train.txt` and `data/wiki-train.jsonl`. Reserve the test files for evaluation.
2. Save [Tanzil Simple Plain v1.1](https://tanzil.net/download/) as `data/tanzil-plain.txt` in text format with verse numbers. The trainer checks the 6,236 numbered lines, joined with LF and no trailing newline, against SHA-256 `1879cf5a4271e0d0c6da082b071ef81eb5b51ce7f6f31e21ff3e6ff5da7bed6d`. This reference protects existing readings where prose rules would conflict.
3. Use the licensed base files in the example below or substitute another compatible font. For Bold, use `tradbdo.ttf` and verify `TashkeelNaskhContext-Bold.ttf` with the same family name.

```sh
.venv/bin/python scripts/train_context.py \
  --train data/fadel-train.txt data/wiki-train.jsonl \
  --verses data/tanzil-plain.txt --output data/case-model.json --jobs 4
.venv/bin/python scripts/port_font.py --base-font data/font-port/trado.ttf \
  --case-model data/case-model.json --family 'Tashkeel Naskh Context'
.venv/bin/python scripts/check_font_port.py --base-font data/font-port/trado.ttf \
  --ttf data/font-port/output/TashkeelNaskhContext-Regular.ttf \
  --family 'Tashkeel Naskh Context' --contextual --verses data/tanzil-plain.txt
```

The verifier compares glyph IDs, advances and offsets in the TTF and WOFF2 with the original face rendering explicit Unicode marks. For linguistic evaluation, port the same model to `base/Kitab-Regular.woff2` under a separate family and use the resulting TTF with `scripts/eval_font.py --font … --tash-test …`. Its Unicode decoder uses Kitab glyph names. The evaluator reports word-ending matches, correctly predicted final kasras and excess final kasras separately. Regenerate the model when the grammar changes.

Corpus credits include [Fadel et al.](https://arxiv.org/abs/1905.01965), [Mohamed and Mubarak, EMNLP 2025](https://aclanthology.org/2025.emnlp-main.846/) and the [Tanzil Project](https://tanzil.net/).

### Longer context for local fonts · سياق أوسع للخطوط المحلية

The optional second pass learns when a neighboring word or a sequence of grammatical classes improves a reading. For example, **مِنْ طَلَبِ الْعِلْمِ** and **مَنْ طَلَبَ الْعِلْمَ نَجَحَ** start with the same letters. An additional predicate can change the reading of all three words. The grammar also handles case before attached pronouns and the audible final fatḥa in **رَأَيْتُ الْقَاضِيَ**. The resulting font runs offline. The sequence compiler uses an adjacent letter to narrow the search in six character passes, then checks the full context. See the [rendering comparison and timing procedure](docs/qa/offline/reproduce-fonts.md#checking-an-indexed-sequence-build). Longer lookups increase file size and shaping time. Punctuation and font changes can break the context.

تستعين الطبقة الإضافية بما يسبق الكلمة وما يليها، وتراعي حركة الحرف قبل هاء الضمير كما في **كِتَابُهُ** و**فِي كِتَابِهِ**. وقد تتغيّر القراءة مع اكتمال الجملة. يتطلّب اختيار المعنى الصحيح مراجعة الكاتب، خصوصًا إذا انقطع السياق بعلامة ترقيم أو بتغيير الخط.

Start with the first model above. Use the Kitab **prior** for training because its glyph names allow direct measurement of the predicted marks. The extra dependencies are for training and its tests. The port and its verifier still use FontTools and uharfbuzz alone.

```sh
.venv/bin/python scripts/port_font.py --base-font base/Kitab-Regular.woff2 \
  --family 'Kitab Context Proof' --case-model data/case-model.json --output-dir data/proof

# Optional supplementary prose. Supply UTF-8 text, one sentence per line.
# Include every held-out source in the exclusions, with WikiNews under --news.
.venv/bin/python scripts/filter_prose.py --train data/supplement-*.txt \
  --exclude data/fadel-val.txt data/fadel-test.txt data/held-out.txt \
  --news data/news14.txt data/news24.txt --output data/filtered.txt

uv pip install --python .venv/bin/python numpy==2.6.0 scikit-learn==1.10.0
.venv/bin/python scripts/test_sequence.py
OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 \
  .venv/bin/python scripts/refine_context.py --prior data/case-model.json \
  --reference-font data/proof/KitabContextProof-Regular.ttf \
  --train data/fadel-train.txt data/wiki-train.jsonl data/filtered.txt \
  --verses data/tanzil-plain.txt --output data/sequence.json --jobs 4
.venv/bin/python scripts/port_font.py --base-font data/font-port/trado.ttf \
  --case-model data/sequence.json --family 'Tashkeel Naskh Bayan'
.venv/bin/python scripts/check_font_port.py --base-font data/font-port/trado.ttf \
  --ttf data/font-port/output/TashkeelNaskhBayan-Regular.ttf \
  --family 'Tashkeel Naskh Bayan' --sequence --verses data/tanzil-plain.txt
```

Repeat the last two commands for Bold. Without supplementary prose, skip the filter and omit `data/filtered.txt`. The filter removes short and duplicate lines and excludes training lines sharing five consecutive normalized words with a held-out passage. It preserves the retained Arabic marks verbatim. The additional classical texts used locally came from the [Rababa split of Tashkeela](https://github.com/interscript/rababa-tashkeela-full/tree/7447d84878280d68df0bee392a59ea5c0fa0b9a3). Check the applicable corpus and font terms for your use. Keep private inputs and generated models local.

The numbered verse reference is used to build safeguards, so its check measures preservation. Use held-out prose to measure accuracy. Changing the grammar requires regenerating the model. These paths leave the keyboard, site font and pinned Kitab files unchanged.

## License

Code and site: MIT. Font outlines (`TashkeelKitab.ttf` / `.woff2`, `Kitab-Regular.woff2`, IBM Plex UI fonts): SIL Open Font License 1.1. A project of [iEasyBooks](https://ieasybooks.com) — sister font to [Poetry Kitab](https://poetry-kitab.ieasybooks.com/).

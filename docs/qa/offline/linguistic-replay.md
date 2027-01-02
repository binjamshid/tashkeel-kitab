# Arabic reading and grammatical evidence

The editor distinguishes a spelling decision from a grammatical explanation. A high-scoring vowel is evidence about the reading. Identifying a subject, its governing verb and the reason for its case requires separate evidence. A spelling copied from a source is never a training label for grammatical roles.

## What changes a reading

- Explicit marks and individually accepted readings take precedence. The original Unicode text, including mark order and punctuation, stays available throughout review.
- The parser tracks argument slots, relative clauses, governors, agreement and ambiguity. The noun pass locates the sign before an attached pronoun. It distinguishes a visible vowel, a letter sign and an estimated case. For example, the last mark in كِتَابَهُ belongs to the pronoun, while the accusative is on ب.
- Lexical cues distinguish such readings as the banner in رفع الحارس العلم and knowledge in طلب الطالب العلم. Unsupported readings remain reviewable. Arabic and English glosses explain the choices.
- A construction can depend on multiple words. In ما أجمل السماء, punctuation helps rank a question and an exclamation. A supplied case vowel can reverse that ranking. An incompatible pair stays visible for correction. For the grammatical distinction see [al-ʿUkbarī on ambiguity](https://shamela.ws/book/13786/46) and [al-Mubarrad on exclamations](https://shamela.ws/book/6965/1187).
- The review panel offers examples of the same rule separately from exact textual matches. The [evidence pack](../../../ios/Resources/Witnesses.json) records its source ranges, locators, analyses and competing views. The numbered text comes from the existing [Tanzil](https://tanzil.net/) asset. Links are bibliographic information. No lookup or analysis requires opening them.
- The keyboard reads only the pending word and at most two preceding words. An accepted word is never retroactively edited. The keyboard and the full editor have different information, so their accuracy must be measured independently.

For conventional pausal reading the panel describes the sound without altering the text. See the account of [nunation at a pause](https://shamela.ws/book/11750/131) and [the feminine ending](https://shamela.ws/book/11750/132). This is prose guidance. It does not provide a separate Quranic recitation.

### Tests for competing constructions

Each pair checks the complete interpretation. A matching final glyph alone earns no credit when the grammatical role is wrong.

| Contrast | Structural check | Reference for the reading |
|---|---|---|
| ما أحسن زيدًا / ما أحسنُ زيدٍ / ما أحسنَ زيدٌ | Exclamatory object, elative in construct, or negated predicate with an overt subject. Typed endings outrank punctuation. | [Ibn al-Nāẓim, p. 326](https://shamela.ws/book/18115/324) and [al-ʿUkbarī](https://shamela.ws/book/13786/46) |
| أَكْرِمْ زيدًا / أَكْرِمْ بزيدٍ | The imperative addresses a listener. In the exclamation the bāʾ marks the grammatical subject with a surface genitive. | [Ibn al-Nāẓim, p. 327](https://shamela.ws/book/18115/325) |
| ما أجملها / ما أجملُها | Rank the attached pronoun as an object or a genitive. The carrier stays on the stem. | [Ibn al-Nāẓim on pronominal attachment](https://shamela.ws/book/18115/324) |
| كم صفحةً / كم صفحةٍ | Interrogative and declarative readings have different specifications. Keep both where feasible. | [Ibn al-Nāẓim, pp. 526–527](https://shamela.ws/book/18115/524) |
| يا طالب العلم / يا أيها الطالب | A construct vocative differs from the nominative noun following أيّ. | [Ibn ʿAqīl, 3/269](https://shamela.ws/book/9904/942) |
| المدير نفسه / المعلمة نفسها / الطلاب كلهم | Require a definite antecedent, a matching attached pronoun and agreement in case. Distinguish جميعًا without an attached pronoun. | [Al-Taṭbīq al-Naḥwī, p. 378](https://shamela.ws/book/9976/368) and [p. 379](https://shamela.ws/book/9976/369) |
| ما جاء إلا زيد / ما جاء القوم إلا زيدٌ / جاء القوم غير زيد | An open argument slot, apposition in a complete negative sentence and the genitive following غير are separate decisions. | [Ibn al-Nāẓim on exceptions](https://shamela.ws/book/18115/208) and [Ibn ʿAqīl on غير](https://shamela.ws/book/9904/612) |
| نَعَمْ / نِعْمَ / حَبَّذَا | A direct answer cannot be silently changed into praise. The compound form contains a verb and a demonstrative on the reading shown. | [Ibn al-Nāẓim, p. 339](https://shamela.ws/book/18115/337) |
| كُلْ / كُلَّ يومٍ | In a time expression the quantifier can bear the accusative before its genitive complement. | [Al-Taṭbīq al-Naḥwī, p. 233](https://shamela.ws/book/9976/223) |

These limits matter in fresh text. A nominal dictionary entry does not exclude a fully evidenced verbal homograph. The last tāʾ of نَبَتَ is part of the root. The feminine tāʾ of حَضَرَتْ can take a linking kasra. In لم يكنِ الطالبُ غائبًا the verbal mood, connecting mark, copular subject and predicate must agree. No spelling correction may add or remove the medial wāw.

## Input rights and evaluation boundaries

Use locally authorized files, outside the checkout. Keep training inputs, traces, raw examples and experimental weights out of the public distribution until cleared. The reference app keeps its pinned assets. Private staging can add the verified contextual font, sentence weights, optional selector, syntax estimates and smaller prefix model. An absent optional provider selects the fallback. A present mismatched resource fails verification.

| Data | Role in the experiments | Limits |
|---|---|---|
| [Fadel et al. corpus](https://github.com/AliOsm/arabic-text-diacritization/tree/e083579c03e489936200b69d792fd426bb576743/dataset) | Classical text for fitting, validation and a separate diagnostic | Retain the existing training notice. The diagnostic informed engineering and cannot be counted as blind evidence. |
| [QCRI Wikipedia data and WikiNews](https://github.com/qcri/advancing-arabic-diacritization/tree/b677f2e35818fe1cc8c71c06a250416e5e4622d1) | Modern text for a mixed experiment, and separately aligned news readings for comparison | The authors identify the Wikipedia vowels as machine-generated. They are neither human gold nor evidence for grammatical roles. Keep weights local pending clearance. |
| [Arabic PADT r2.17](https://github.com/UniversalDependencies/UD_Arabic-PADT/tree/e9744f8efb593ce746c46df3edfbfb102957b38a) | The optional morphology experiment uses only the official training partition. The development split diagnoses coverage. Reserve the test split for a frozen candidate. | Derived from the Prague Arabic Dependency Treebank, Hajič et al., 2009. The [annotation license](https://github.com/UniversalDependencies/UD_Arabic-PADT/blob/e9744f8efb593ce746c46df3edfbfb102957b38a/LICENSE.txt) is CC BY-NC-SA 3.0. This experiment is for local noncommercial research. The UD conversion does not adjudicate classical Arabic explanations. |

For the PADT experiment, the noncommercial local package includes the matching attribution and license. The source annotations remain separate from the product. No materials from the official development or test splits contribute to fitting the syntax model. Its case and mood heads receive the morphological tags of unambiguous host tokens. A dependency prediction alone cannot assign an Arabic governor. Inference requires a compatible part of speech and visible sign. A role requires further evidence, such as the actual preposition or a compatible preceding predicate. These decisions are flagged for review.

## Reproduce fitting

Use the [existing preparation steps](scorer.md) for cleaned Fadel text and [the combined preparation](reproduce-fonts.md) for the mixed corpus. Keep the Fadel portion first. Python 3.12, NumPy 2.6.0 and PyTorch 2.16.0 were used for development. PyTorch is needed only to fit weights. The following commands assume dependencies and data are already available. The Python scoring tools use the versions in the offline CI job. Output directories must be new.

```sh
python -B scripts/train_sentence.py --device mps --epochs 12 --seed 42 \
  --train "$DATA/fadel-clean.txt" --validation "$DATA/fadel-val.txt" --output "$RUN/classical"
python -B scripts/train_sentence.py --device mps --epochs 12 --seed 42 \
  --train "$DATA/context-train.txt" --validation "$DATA/fadel-val.txt" \
  --first-register "$DATA/fadel-clean.txt" --output "$RUN/mixed"
python -B scripts/train_keys.py "$DATA" "$RUN/keys" --device mps --epochs 14
python -B scripts/train_structure.py "$PADT/ar_padt-ud-train.conllu" "$RUN/syntax" --device mps --epochs 24
```

The sentence and keyboard loaders remove duplicate training lines and reserve a hash bucket of approximately 5%. The mixed validation set combines the Fadel validation file with a separate slice of at least 100,000 reserved words after the classical prefix. The keyboard draws up to 500,000 pending compositions per epoch, masks all positions after the composition and computes loss only on its current letters. The syntax model independently reserves entire sentences from its training split. It fits part of speech, case or mood, coarse relation and bounded head distance. No training occurs on a user's device.

The sentence and prefix criteria minimize the sum of letter and final-cluster error rates on validation. Choose the best recorded checkpoint, never the run that looks best on the diagnostic. The syntax experiment weights validation accuracy for part of speech, coarse relation, state and head distance by 1, 0.5, 1.5 and 0.25 respectively. Preserve the recorded weight hashes. Different hardware and floating-point kernels may change a fresh training run.

For an additional prefix experiment use `train_keys.py` with `--start-from`, the matching `--digest`, a new output directory and `--epochs 16`. The loader verifies a byte-identical weight round trip before starting a new optimizer with a lower initial rate and a separate seed. Compare the resulting checkpoint with the first run.

The optional whole-word selection tree is a separate experiment. Run [fit_selection.py](../../../scripts/fit_selection.py) on disjoint calibration rows and exclude the diagnostic prose and news. Selection folds use an independent hash prefix. Each source must have both training and held-out rows. Report results per source and reject a policy that masks a regression. The selector cannot be installed against a different predictor digest.

## Evaluate the installed paths

Run from the repository root. Use an absolute path for each input. In addition to the public controls, exercise a real isolated stage with its matching Swift pins and the bundle verifier. The public and private configurations are separate test surfaces.

```sh
python -B scripts/quality_ci.py
python -B scripts/quality_ci.py --swift
python -B scripts/quality_ci.py --swift --stage "$STAGE"
python -B ios/Tools/verify_offline.py "$APP"
```

The Swift job runs the actual language XCTest classes and refuses missing, skipped or failed tests. It replays the 28 ending decisions in four modes and verifies both the index and editor against all 6,236 numbered verses. It also requires exact reproduction after an explicit user choice for each withheld reading that needs marks. A choice cannot turn a fragment or a competing reference into a confirmed attribution. The synthetic contrast matrix varies word order, voice, argument identity, suffix, noun class and case. It checks both the grammatical carrier and the visible output, including the endings-only form. It is deliberately excluded from accuracy estimates.

For private diagnostics compile [measure_corpus.swift](../../../ios/Tools/measure_corpus.swift), [measure_keyboard.swift](../../../ios/Tools/measure_keyboard.swift) and [compare_sentence.swift](../../../ios/Tools/compare_sentence.swift) as separate executables. Include the local resources for witness and policy checking alongside the corpus probe.

```sh
for probe in measure_corpus measure_keyboard compare_sentence; do
  xcrun swiftc -swift-version 5 -Xcc -DACCELERATE_NEW_LAPACK -O -whole-module-optimization \
    ios/Shared/Arabic*.swift ios/Shared/EngineGlyph.swift ios/Shared/TashkeelEngine.swift \
    "ios/Tools/$probe.swift" -o "$RUN/$probe"
done
cp ios/Resources/ArabicScorer-policy.json ios/Resources/Witnesses.json ios/Resources/tanzil-plain.txt "$RUN/"
for resource in "$SENTENCE" "$KEYS" "$SYNTAX"; do
  python -B scripts/check_sentence.py "$resource" "$RUN/compare_sentence"
done
python -B scripts/measure_editor.py "$DATA/fadel-test.txt" --editor "$RUN/measure_corpus" \
  --font "$FONT" --sentence "$SENTENCE" --syntax "$SYNTAX"
python -B scripts/measure_news.py "$DATA/news-test.diac" --editor "$RUN/measure_corpus" \
  --font "$FONT" --editor-font "$FONT" --sentence "$SENTENCE" --syntax "$SYNTAX"
python -B scripts/measure_keys.py "$DATA/fadel-test.txt" --probe "$RUN/measure_keyboard" --keys "$KEYS"
python -B scripts/measure_keys.py "$DATA/news-test.diac" --news --probe "$RUN/measure_keyboard" --keys "$KEYS"
python -B scripts/measure_padt.py "$PADT/ar_padt-ud-dev.conllu" --split dev \
  --editor "$RUN/measure_corpus" --font "$FONT" --sentence "$SENTENCE" --syntax "$SYNTAX"
```

The PADT reader reconstructs surface tokens with a single intervening space. It keeps fused tokens for context and reports their excluded parts separately. It scores intact nouns, adjectives, numerals, proper names and imperfect verbs with an annotated state. It counts unrecognized, contradictory and uncertain cases separately. Literal ending comparisons require an aligned vocalized spelling. Report total targets, analyses offered, correct analyses, flagged results and coverage. Conditional precision alone conceals abstentions. These diagnostics do not replace the [independent review protocol](README.md).

### Checking state, role and attachment separately

Use the same frozen candidate for the two official Arabic PADT partitions and for [Arabic PUD r2.17](https://github.com/UniversalDependencies/UD_Arabic-PUD/tree/2865170299b7bc25ae742fd5a0c62ca62022170c). The [PUD treebank](https://universaldependencies.org/treebanks/ar_pud/index.html) contains 1,000 translated test sentences. PUD is reserved for evaluation. Its [license](https://github.com/UniversalDependencies/UD_Arabic-PUD/blob/2865170299b7bc25ae742fd5a0c62ca62022170c/LICENSE.txt) and attribution remain with the local copy. Do not use any of these annotated test sets for fitting. There is no aligned Vform on the PUD targets. Do not treat missing spelling labels as correct empty endings.

```sh
python -B scripts/measure_padt.py "$PUD/ar_pud-ud-test.conllu" --split pud-test \
  --editor "$RUN/measure_corpus" --font "$FONT" --sentence "$SENTENCE" --syntax "$SYNTAX"
```

The state report includes every eligible occurrence. Macro F1 is the arithmetic mean of class F1 over labels with reference support. For each class, F1 is twice the correct predictions divided by reference occurrences plus predictions. A conflict or missing analysis remains in the reference denominator.

The [attachment comparison](../../../scripts/syntax_metrics.py) covers a defined subset of nominal occurrences. It requires unsegmented words and an identifiable surface head. It separately reports the number excluded from that subset.

- For postverbal nominative subjects, require explicit active or passive voice. Count an accusative direct or indirect object under the object family.
- For a genitive noun immediately preceded by an independently written governing preposition, follow the UD `case` child back to the preposition. Blindly using the noun's dependency parent would give the wrong Arabic governor.
- For a genitive complement require an adjacent head annotated in construct. Adjectives and overtly coordinated nominals require a matching case on the reference head.
- A joint hit requires the right role family, exact UTF-16 head offset and right case for the **same** occurrence. A conflict gets no credit. Report unflagged results separately without dropping proposals marked for review from the main counts.

The comparison has a narrower scope than Arabic iʿrāb. It measures a specific mapping and cannot certify valency, implicit governors, all verbal constructions, sign choice or the quality of a bilingual explanation. Neither corpus supplies sealed independent editorial approval.

### Optional meter and rhyme evidence

Open **Grammar and review → Check poetic meter**. The analyzer reads the current full preview. The original and the readings already accepted by the writer remain unchanged. A single half-line can show several matching meters. For pairs the first half uses ʿarūḍ endings and the second uses ḍarb endings. Shared results must fit every half-line. A repeated final consonant is shown only across two or more second halves. Determining all the letters and movements of the rhyme requires more evidence.

The scanner expands shadda, nunation, long vowels and madda, handles the solar and lunar article, elides a connecting alif in supported positions and lengthens a final moving consonant for scansion. The binary display uses 1 for a moving consonant and 0 for an unvowelled position. See the explanations of [prosodic spelling](https://shamela.ws/book/11298/9), [connection and omission](https://shamela.ws/book/11298/11), and [rhyme letters](https://shamela.ws/book/11298/138). The table covers selected used forms of the sixteen meters. The full treatment of [al-Ṭawīl](https://shamela.ws/book/11298/23), the [distinction between al-Hazaj and shortened al-Wāfir](https://shamela.ws/book/11298/67), and [required changes in al-Muḍāriʿ](https://shamela.ws/book/11298/104) illustrate why a single idealized sequence per meter is insufficient.

This aid supports two to twenty-four words per half-line, up to eight half-lines and at most 4,096 UTF-16 units. Separate halves by a line break, `//`, an ellipsis or an explicit divider. Unresolved sounds, unsupported characters, incomplete pairs, protected source text and a truncated search suppress suggestions. The analyzer can suggest a single word change from the editor's existing compatible alternatives when it fits the remaining halves. It declines to rank a partially searched set. Only a deliberate tap requests a new preview, which reruns ordinary analysis. A matching rhythm cannot authenticate an attribution or justify changing an attested form. Independent verse, license, pause, rhyme and recitation checks remain separate.

### Additional provider controls

The two keyboard formats have independent headers, byte lengths and digests. TKKEYS01 uses 64 recurrent states per direction and 621,542 bytes. TKKEYS02 uses 112 states and 1,671,206 bytes. Both consume only the pending word and up to two left words. Neither is an editor model. Use the same verification commands as above, including differential CPU checks and the simulator performance run, for either artifact. The larger development trial uses the following command.

```sh
python -B scripts/train_keys.py "$DATA" "$RUN/wide" --wide --epochs 20 --samples 1250000 --device mps
python -B scripts/measure_keys.py "$DATA/news-test.diac" --news --probe "$RUN/measure_keyboard" --keys "$KEYS" --committed
```

Without `--committed`, the keyboard receives the two preceding unmarked words. With it, it receives only the words that it previously proposed itself. It never sees the right context or the reference marks. Every row carries a mode identifier so a stale probe cannot silently pass as a different test. Fit metrics describe the predictor alone. The real extension also applies the lexical, case and manual-mark rules.

For the separate class imbalance experiment add `--balance-voices` to the syntax training command, using a new output directory. The passive-subject weight is the training ratio of active to passive subjects, bounded between 1 and 16. Report correct, expected and predicted counts on the reserved training validation split and compare the integrated result on development input. Keep a predicted subject distinct from voice. In a longer clause the rendered verb and agreement with the independent state estimate can support a tentative passive subject, even when the relationship predictor supplies only a general subject label.

### Continuing a fit from fixed bytes

The editor and both prefix layouts can start a new local fit from their own checked export. No executable model object is deserialized. Each input must have its own expected digest, magic number, byte length, finite parameters, zero embedding padding and an exact byte round trip. The optimizer starts afresh. Check the source hashes in both training records. No part of the news, classical or treebank test sets belongs in this step. Use the training environment with NumPy 2.6.0 and PyTorch 2.16.0.

```sh
python -B -m unittest discover -s scripts -p test_training_restore.py
python -B scripts/train_keys.py "$DATA" "$RUN/prefix2" --wide --device mps --epochs 20 --samples 2200000 \
    --start-from "$RUN/wide/epoch-20.bin" --digest "$KEYS_SHA256"
python -B scripts/train_sentence.py --train "$DATA/context-train.txt" --validation "$DATA/fadel-val.txt" \
    --first-register "$DATA/fadel-clean.txt" --output "$RUN/sentence2" --seed 43 --device mps --epochs 10 \
    --start-from "$RUN/mixed/epoch-12.bin" --digest "$EDITOR_SHA256"
```

Compare the validation criterion of the new export with that of its predecessor before changing the staged provider. Keep correct and excess kasras visible. A smaller average error cannot excuse a regression on the mandatory examples.

### When the same letters support different grammatical relationships

The 84 annotated passages have separate word ranges and bibliographic locators. A related example on a word card does not attribute the user’s sentence to a source. A two-word warning can match an indexed example exactly and still be too short to establish attribution. The numbered source file remains unchanged. The pack integrity command checks all 70 loci and nine deliberate corruptions or omissions. These are editorial annotations awaiting independent assessment.

| Contrast | How to check it | Grammatical reference |
|---|---|---|
| فليكتب الطالب and جاء الطالب ليكتب | The command takes the jussive. The following article can make the final consonant carry a linking kasra. Purpose triggers a subjunctive with implicit أن. Compare the pre-suffix vowel of فليكتبه and ليكتبه. | [Command in 65:7](https://shamela.ws/book/86/2460), [pronunciation after wāw and fāʾ](https://shamela.ws/book/2163/1992), [purpose in 16:44](https://shamela.ws/book/2163/2670) |
| ما كان الطالب ليهمل درسه and إن الطالب ليكتب الدرس | The lām after a negated copula reinforces denial. The lām with fatḥa in the predicate of إنّ leaves the imperfect indicative. Compare both with the preposition in للطالب كتاب. | [Negation in 8:33](https://shamela.ws/book/2163/1671) and [emphasis in 16:124](https://shamela.ws/book/22916/4816) |
| والله غفور and والله لقد نجح الطالب | In the first continuation the noun starts a statement. In the second the oath particle governs the genitive. Isolated والله retains both choices. In 12:91 inspect the different roles of the same name in a single verse. | [Al-Darwīsh on the oath and its reply](https://shamela.ws/book/2163/2226) |
| بسم الله and الحمد لله | Keep the original spelling. Distinguish the construct complement from the name governed by lām. The two analyses of ربّ in 1:2 have the same visible ending. | [Al-Jadwal on 1:1](https://shamela.ws/book/22916/12) and [al-Darwīsh on 1:2](https://shamela.ws/book/2163/11) |
| سبحان الله and كفى بالله شهيدًا | Check the implicit verb behind the verbal noun. In the second example distinguish the surface genitive from a subject in nominative position. Inspect the alternative readings of the accusative. | [The source analysis on 30:17](https://shamela.ws/book/86/1766) and [al-Jadwal on 4:70](https://shamela.ws/book/22916/1075) |
| إنّ زيدًا لقائم and إنْ زيدٌ لقائم | Contrast the full particle with the light form. Treat the lām as a marker on the predicate instead of generating a genitive. | [Ibn Jinnī](https://shamela.ws/book/6987/36) and [Ibn ʿAqīl](https://shamela.ws/book/9904/377) |
| ما كتب الطالب؟ and ما كُتُبُ الطالبِ؟ | Choose the nominal reading of كتب in the first question. The following noun should move from a subject to a genitive complement. A typed genitive constrains both words. | [Al-Darwīsh on the interrogative object in 2:133](https://shamela.ws/book/2163/188) |
| ما المعلم غائبًا and ما المعلم غائبٌ | Keep the nominative subject. In the first reading the negative particle governs the accusative predicate. A nominative predicate supports the non-governing reading. | [Ibn Hishām on governing mā](https://shamela.ws/book/11825/267) and [Ibn al-Athīr on the alternative and the reinforcing bāʾ](https://shamela.ws/book/17905/730) |
| ما الطالب إلا مجتهد and ما الطالب بغائب | In the restriction, expect a nominative predicate. With the reinforcing bāʾ the displayed kasra does not determine whether the syntactic position is accusative or nominative. | [Restriction and government](https://shamela.ws/book/11825/269) |
| الكتابُ قرأتُه and الكتابَ قرأتُه | In the first reading the verbal clause supplies the predicate. In the second, the accusative has an implied governor. The pronoun already occupies the object position of the written verb. Do not assign a printed offset to the missing verb. | [Al-Badīʿ, vol. 1, p. 146](https://shamela.ws/book/17905/307) and [al-Darwīsh on 36:39](https://shamela.ws/book/2163/4308) |
| إياك أحترم and إياك والكذب | Only the former has an overt governing verb. Preserve explicit feminine address and offer both addresses when the spelling allows them. | [The separate pronoun in 1:5](https://shamela.ws/book/22916/17) and [Ibn Hishām on warnings](https://shamela.ws/book/11825/533) |
| إذا الشمس أشرقت and إذا الكتاب كُتِبَ | On the implied-verb analysis the following verb explains the ellipsis. Check the nominal’s role against active or passive voice. | [Ibn Jinnī on omitted predicates](https://shamela.ws/book/9986/797) and [al-Darwīsh on 84:1](https://shamela.ws/book/2163/5580) |
| الطالبان غائبان and ما الطالبان غائبين | An oblique dual ends in ـَيْنِ and an oblique sound masculine plural in ـِينَ. إعراب is carried by the preceding letter. An ordinary final ن in العين or القانون remains part of the stem. | [Dual and plural yāʾ](https://cp.alukah.net/books/files/book_16791/bookfile/ajrom100nahw.pdf#page=30) |
| في النادي and على الكرسيِّ | Distinguish a long ī from a doubled yāʾ. The former can have an estimated case. A short written kasra on the latter is visible. | [Al-Jawjarī on defective nouns](https://shamela.ws/book/9134/200) |
| ينتمي, لن يخشى, ينتظرون and لم ينتظروا | Separate an estimated vowel from retained or dropped nūn. Never add or remove a base letter to satisfy a mood. | [Ibn Hishām on weak verbs](https://shamela.ws/book/6969/69), [al-Jadwal on 2:120](https://shamela.ws/book/22916/240) and [the five verbs](https://ensb.dz/wp-content/uploads/2024/11/bertouli_Final.pdf#page=88) |

The short-construction tests require matching verbal valency, compatible explicit marks and the supported word order. A two-word resumption requires a compatible object pronoun. The conditional test covers the nominal plus perfect pattern. In longer or unfamiliar clauses the local syntax model offers tentative readings. Its relation estimates alone cannot establish a grammatical governor.

### Verbal nouns, clause links and intended results

The new cases are synthetic development probes. Compare each complete clause with its own punctuation, spelling and mark controls. The named references are separate illustrations for a reader. They supply no part of the predicted text. The two analyses of a participant after wāw, for example, can survive the same spelling and differ in case. A user may also have intended personification. Always preserve a compatible supplied vowel when it reverses the likely agent.

| Contrast | Check | Source |
|---|---|---|
| شرح الدرسَ المعلّمُ شرحًا واضحًا | The action has a patient, a verbal noun specifying its manner and a modifier. Reversing the two cases changes the participants. Compare a bare reinforcing source, a modification and a count. | [4:164](https://shamela.ws/book/22916/1231), [48:1](https://shamela.ws/book/86/2237), [69:14](https://shamela.ws/book/86/2502) |
| وقف التلميذ احترامًا للمعلم | The proposed motive needs a shared actor and time. An attached lām governs its own noun. Distinguish the motive from a specification or a state. | [Motive conditions](https://books.rafed.net/view/1857/page/574), [17:31](https://shamela.ws/book/86/1247), [19:4](https://shamela.ws/book/9617/2209) |
| لولا المطر لجف الزرع and لولا تجتهد | The nominal condition can have an omitted predicate. The reply lām precedes a verb. Before an imperfect, context can distinguish an invitation and urging. | [2:251](https://shamela.ws/book/9617/252), [22:40](https://shamela.ws/book/9617/2588), [27:46](https://shamela.ws/book/9617/3153) |
| اجتهد تنجحْ and اجتهد فتنجحَ | An intended result can imply a condition. Distinguish the subjunctive with causal fāʾ and an independent indicative statement. Check loss of nūn, the spelling in تفز and تفوز, and the hamza of اقرؤوا. | [14:31](https://shamela.ws/book/86/1143), [20:81](https://shamela.ws/book/86/1392), [63:10](https://shamela.ws/book/9617/5099) |
| سرت والنهرَ and سار الرجل والضيفُ | The first word after wāw can be an accompaniment, a shared participant or a topic with its own predicate. Check the difference between the position of a clause and the case of a noun within it. | [10:71 and its competing analyses](https://shamela.ws/book/22916/2470), [4:43](https://shamela.ws/book/2163/785) |

Apply these rules only to complete short spans with known forms. Both the governed noun and its governor must fit. A different voice, an incompatible mark, a missing letter, an unsupported continuation or a mismatched suffix invalidates the proposed combination. The general reader may still propose an uncertain reading. Classical, modern and educational coverage requires independent measurement.

### A genitive competing with a default nominal parse

A short bare phrase can initially receive the generic topic and predicate analysis. In the development audit most nominal conflicts were in one of those two roles. A lexical reading that ends in kasra does not determine its syntactic role. Require a nominal head, a compatible genitive reading, and strong support for an adjacent construct or a modifier with a genitive head. The [syntax guard](../../../ios/Shared/ArabicSyntax.swift) checks the predicted class and case at 0.85 or above, the link at 0.65 and its target at 0.60. These are selection thresholds for a proposal. They are not calibrated linguistic probabilities. Never use this exception on vocalized input, a linked reading or a non-final carrier.

The development decision required a gain of at least 0.75 percentage point in nominal case accuracy, at least 90% agreement on newly offered cases, no new unflagged errors, no loss in the joint role metric or mood, and unchanged visible predictions. The comparison first ran on the development partition. After the candidate and control binaries were frozen, the same test ran on the two evaluation partitions. The role and case figures refer to the annotated subset supported by the [treebank evaluator](../../../scripts/measure_padt.py).

| Partition | New case proposals | Correct additional cases | Joint case, role and head before | Joint after | Changed sentence strings |
|---|---:|---:|---:|---:|---:|
| Arabic PADT development | 84 | 81 | 4,306/5,869 | 4,366/5,869 | 0/909 |
| Arabic PADT test | 47 | 47 | 4,623/6,008 | 4,652/6,008 | 0/680 |
| Arabic PUD test | 46 | 44 | 1,999/3,548 | 2,019/3,548 | 0/1,000 |

Each new reading carries a review flag. No previously correct case was lost. The two wrong additional PUD proposals and three wrong development proposals remain errors. The comparison measures the change between two analyses using the same text reader. A treebank dependency is not by itself a classical grammatical explanation.

# Offline verse grammar

A reader can open **Sources and examples → Verify by surah and verse → Word-by-word grammar**. The same source appears above the automatic analysis when a complete isolated verse agrees with the typed letters and vowels. A number lookup reads the selected source independently of the editor. It cannot assign an analysis to an unrelated passage.

من **الشواهد ومصادرها** اختر **التحقق برقم السورة والآية** وأدخل الرقمين ثم افتح **إعراب ألفاظ الآية**. لكل موضع بطاقته، ولو تكررت الكلمة. يعرض المحرّر كذلك إعراب مساق عند التحقق من آية كاملة مستقلة. لا يغيّر فتح المرجع النصّ، ولا يثبت أن العبارة المقتطعة منقولة من آية بعينها.

## Evidence and scope

The text is the existing, unchanged [Tanzil](https://tanzil.net/) numbered edition. The annotation provider is [MASAQ v5](https://doi.org/10.17632/9yvrzxktmr.5) by Majdi Sawalha, Sane Yagi, Faisal Alshargi, Bassam Hammo and Abdallah Alshdaifat. See the [published dataset](https://data.mendeley.com/datasets/9yvrzxktmr/5), [DOI metadata](https://api.datacite.org/dois/10.17632/9yvrzxktmr.5), [original annotation study](https://doi.org/10.1016/j.dib.2024.111211) and [adaptation notice](../../../ios/Resources/MASAQ-LICENSE.txt). The dataset and its DOI record specify CC BY 4.0. The source text retains its separate terms. Use this specific upstream version for reproduction.

[The builder](../../../scripts/verse_grammar.py) reads 157,676 rows from the pinned CSV, joins their source IDs to 77,800 numbered word positions, and emits only codes, labels and position mappings. No verse strings, English glosses, model weights or answers from an evaluation set go into the index. The [bilingual glossary](../../../scripts/verse_labels.tsv) translates labels and groups some morphological subtypes. A segment analysis can differ from an orthographic split. For example, a source may restore an unwritten alif when describing a stem. The app displays the original word separately and does not invent a character offset for that alif.

The publisher's word-number field sometimes combines a vocative and its addressee. Use the 77,797 sequential source IDs instead. The unmarked source spelling must match the base letters of the corresponding token. No hamza, alif maqṣūra, tāʾ marbūṭa, or other letter is folded for attribution.

| Alignment | What happens |
|---|---|
| 6,230 verses | Exact ordered base-letter tokens for the entire verse. |
| 2:181, 8:6, 13:37 | The source writes بعدما under one ID. Two recorded segments agree exactly with the two tokens. Each position receives only its own segment. |
| 5:31 word 14, 17:32 word 3, 39:56 word 5 | The spellings differ. Withhold the source record for that position. Verify the subsequent positions independently. |

The result covers 77,797 of 77,800 positions across all 6,236 references. The matching count of source IDs and assigned positions is coincidental. Each of three IDs supplied two positions and three IDs supplied none. The label on a recorded pronoun can describe a syntactic position even when its own form is fixed. The detail view distinguishes this from a declinable noun or imperfect verb and flags unusual pairs for review. Extra source annotations are kept separate. Citation does not establish a unique correct parse.

## Reproduction

Obtain the original CSV through the versioned Mendeley record above. Preserve it outside Git. The downloaded CSV has 18,650,409 bytes. Its complete SHA-256 is pinned in the builder. No download happens during use, compilation or CI.

```sh
python -B scripts/verse_grammar.py
python -B scripts/verse_grammar.py --source "$DATA/MASAQ.csv"
python -B scripts/verse_grammar.py --source "$DATA/MASAQ.csv" --write "$RUN/new-index.json"
cmp "$RUN/new-index.json" ios/Resources/VerseGrammar.json
python -B -m unittest discover -s scripts -p test_verse_grammar.py
```

A missing digest, label, segment, locator, out-of-order ID or changed spelling fails the build. The app requires the digest of both the pack and its credit. The keyboard bundle must omit both. The [simulator verifier](../../../ios/Tools/verify_simulator.py) checks resource placement after each build. The [witness replay](../../../ios/Tools/check_witnesses.swift) checks the numbered edition, the word offsets and every automatically protected editor occurrence. A conflicting or ambiguous passage has no automatic reference attribution. Never substitute an inferred label when presenting a withheld record.

## Independent measurements of what the reader writes and what it explains

The following diagnostic uses the three public JSONL files from [Mohamed Awadalla's evaluation](https://github.com/MoAwadalla/irab-tashkeel-pilot/tree/4c2736f98632dcc62a4e4bd334664fbec8e5a31d). Keep the [license](https://github.com/MoAwadalla/irab-tashkeel-pilot/blob/4c2736f98632dcc62a4e4bd334664fbec8e5a31d/LICENSE) with any local copies. The verse subset adapts MASAQ v5, credited above. The upstream documentation identifies model-authored modern and classical labels and incomplete manual review. These materials cannot replace a sealed evaluation by Arabic specialists.

```sh
python -B scripts/case_agreement.py "$DATA/irab-pilot" --stage "$STAGE" > "$RUN/agreement.json"
```

The [Swift driver](../../../scripts/measure_agreement.swift) sees each plain sentence only. It returns the letters' marks and grammatical decisions as separate fields for all occurrences. [The scorer](../../../scripts/case_agreement.py) checks the exact dataset hashes and count of each split before reporting aggregates. It aligns using word number, exact token and UTF-16 offset. Overt ending scores inspect the carrier before an attached pronoun, accept either position of accusative nunation around a support alif, and allow the connecting kasra on the specified jussive cases. Case and sign must both match the same target. A stricter count also checks the role family, expected nunation, carrier and absence of a displayed conflict. Unresolved analyses remain in the denominator.

Report source coverage in its own columns. The Quran cases and the reference lookup use the same underlying annotation source. Agreement there can detect an indexing or translation fault. It is not evidence of grammatical generalization. No pilot answer, ID or sentence list is compiled into the app, and no pilot result is used to tune the reader.

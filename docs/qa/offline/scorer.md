# Offline Arabic scorer

The editor and keyboard share one CPU model. Pass a contiguous run of original words and aligned pinned-font predictions to `ArabicScorer(url:)` and `predict(_:baseline:leftOnly:)` before grammar. Keep source and protected passages separate. Callers own segmentation, the visible degraded state, grammar, provenance and which occurrences can be edited. A failed load returns nil. Keep literal writing and the pinned engine available.

## Reproduce locally

Use the authorized Fadel et al. Tashkeela files referenced in the [repository training notes](../../../README.md). The original paths below are examples under ignored local storage. The iOS resources contain the compact statistical model and its training-source notice. Training prose stays local. Record the source revision, permission for training and distinct permission for redistributing derived weights before packaging. Keep the aggregate report beside the private training inputs.

From the repository root with Python 3.12 and the pinned evaluation packages cached locally, run

```sh
uv run --offline --no-project --python 3.12 python -B -m unittest discover -s scripts -p 'test_scorer*.py'
uv run --offline --no-project --python 3.12 --with fonttools==4.69.1 --with uharfbuzz==0.57.0 \
  python -B scripts/filter_prose.py --train data/fadel-train.txt \
  --exclude data/fadel-test.txt data/fadel-val.txt --news data/news-test.diac --output data/fadel-clean.txt
uv run --offline --no-project --python 3.12 --with fonttools==4.69.1 --with uharfbuzz==0.57.0 \
  python -B scripts/scorer.py --train data/fadel-clean.txt --diagnostic data/fadel-test.txt \
  --output data/ArabicScorer.bin --report data/scorer-report.json
shasum -a 256 data/ArabicScorer.bin
git rev-parse HEAD
```

Without `--diagnostic` the trainer uses only Python's standard library. The development file affects overlap counts and scores only. The script records file hashes, script hash, Python and evaluation versions, row counts, model size and SHA-256. Record the Git revision with the report. Repeat with a second output path and compare model bytes using `cmp`. Bundle only **ArabicScorer.bin** in each approved target and verify its SHA-256 in the release manifest. The Swift code requires Foundation only. It has no networking, runtime training, persistence, executable model or shared container.

## Split and interpretation

- Read UTF-8 with an optional BOM. Keep the first occurrence of each line after removing supported marks and collapsing whitespace for its identity. Before segmentation, reserve a line when the first four SHA-256 bytes of its bare identity, interpreted little-endian, are divisible by 20. Exclude this stable bucket from fitting. There is no random seed or shuffle.
- Split runs at punctuation, line breaks and characters outside the engine alphabet, supported marks, spaces and tabs. Invalid clusters and tokens longer than 32 letters interrupt context. Train on the 36 engine bases, seven vowel/sukūn labels and optional shadda. Score the eight-mark convention, with dagger alif outside the predicted labels. Preserve existing dagger-bearing clusters during inference. Never fold or replace a letter.
- Fadel test is **development only**. The report counts diagnostic occurrences with exact bare segment overlap, distinct shared bare five-grams and diagnostic segments with any such overlap. These remain in the descriptive totals. The original font's exposure, work boundaries, related editions and near-duplicates are unresolved. The reserved line bucket cannot establish source independence. No sealed-set, grammatical carrier, annotation agreement or generalization claim follows from this diagnostic.

## Model and checks

The trainer estimates distributions of whole-word readings by spelling and adjacent pairs, including a separate left feature for the preceding word's first supplied vowel. A first-order character model conditions internal labels on the previous emitted label and a five-letter window within the word. This statistical hybrid is a candidate for evaluation. It does not identify a grammatical role or authenticate an excerpt.

Each feature retains up to eight readings. Ties sort by label bytes. Quantization floors each retained probability times 255. Discarded and rounded mass counts against confidence. Reject incompatible readings using typed vowels and shadda separately. Use the marginal vote on each letter only with enough compatible support.

| Evidence | Minimum observations | Minimum vote |
| --- | ---: | ---: |
| Typed left context, bare left or editor right | 5 | 82% |
| Whole word | 8 | 90% |
| Internal character transition | 32 | 98% |

Typed left context takes precedence. Opposing confident bare neighbors retain the baseline. Otherwise try neighbor, word and then internal character evidence. Character transitions never decide the last letter. Preserve explicit scalar order and append only missing compatible marks. Unsupported or misaligned inputs retain their original words. Weak evidence keeps aligned baseline marks subject to typed constraints.

The keyboard must call with `leftOnly: true`, supply a baseline shaped exclusively from accepted preceding words and current composition, and consume only the current prediction. Earlier occurrences remain read-only. Editor right context is disabled in this mode, even if a following word is present in the array.

The little-endian TKSCOR01 file contains an eight-byte magic, UInt32 entry count, CRC-32 of the remainder, sorted UInt64 FNV-1a feature keys and UInt32 offsets relative to the payload. Each row holds UInt16 capped support, UInt8 word length, UInt8 reading count, then a probability byte and one label per letter per reading. Swift validates the 8 MiB limit, checksum, ordering, offsets, row bounds, mass, labels and complete consumption before lookup. CRC checks accidental corruption. The signed bundle and external SHA-256 manifest establish which artifact was approved.

## Paired diagnostics and remaining checks

The harness shapes bare runs with the pinned HarfBuzz reference. For the keyboard, it reshapes each prefix using at most two preceding words and keeps only the current output. For each budget it reports the unscored font, lexical corrections, character corrections, lexical plus context, full floating-point probabilities and the decoded quantized model. The float comparison uses the same candidate limits and capped support. All variants use the same baseline for abstentions.

Use letter errors divided by letters for DER and word errors divided by words for WER. Internal DER excludes the final letter of each word from both counts. Subtract ending errors from letter errors and words from letters. Internal word errors omit endings. The report also tracks required marks and endings, false final marks, correct and excess final kasras, and individual fixes and regressions against the corresponding font path. Zero denominators have no score. Endings here mean the last written cluster. See the [offline protocol](README.md) for the separate carrier, evidence and release gates.

The synthetic Python fixture pins the exact Swift test bytes and exercises typed active/passive readings, abstention, character transitions, corrupt input and both context budgets. Run `ArabicScorerTests` after adding the shared file and test file to their targets. Verify the actual Fadel model against Python outputs on both Swift surfaces, measure cold load, memory and warm latency on hardware, test missing and corrupt resources, and check independent evaluation and licensing before release. No Fadel scores, device results or release approval are asserted here.

## Calibrate whole-word choices

The validation-only selector compares complete readings from the pinned face, ranked model and syntax layer on disagreements. A fully recognized clause keeps grammar. In unresolved contexts, role, mark and confidence groups use the best supported candidate under a weighted ending and spelling loss. A disagreement with a proposed kasra needs independent support before replacing it. Explicit marks and verified text retain precedence. Disagreement with a proposed explanation is shown for review.

Generate local candidate traces with the same normalized segments as the evaluator. Trace files are private developer data. Never package them or print passages in reports. Use a prepared environment containing the pinned font dependencies and an empty scratch directory. No network is needed.

```sh
xcrun swiftc -swift-version 5 -whole-module-optimization -O \
  ios/Shared/{TashkeelEngine,EngineGlyph,ArabicGrammar,ArabicScorer}.swift \
  ios/Tools/calibrate_analysis.swift -o data/calibrate
for split in val test; do
  PYTHONPATH=scripts python -B -c 'import sys; from pathlib import Path; from eval_font import load_eval_segments; [print(t) for t,_ in load_eval_segments(Path(sys.argv[1]))]' "data/fadel-$split.txt" \
    | data/calibrate dist/TashkeelKitab.ttf ios/Resources/ArabicScorer.bin > "data/$split.rows"
done
python -B scripts/calibrate_editor.py data --output data/ReadingPolicy.json
cmp data/ReadingPolicy.json ios/Resources/ArabicScorer-policy.json
python -B scripts/measure_editor.py data/fadel-test.txt
```

The fit excludes validation rows sharing five-word windows with the diagnostic. The development diagnostic informed engineering decisions. It must never be reported as the independent blind set. Short repeated fragments and exposure in other pretrained components remain possible. The selection replay processes normalized whole segments. The final Swift path adds bounded windows, original-position locks and witness protection. Report their counts separately.

For larger local experiments, `--fit-budget` takes an integer byte budget up to 8 MiB. If necessary, retain complete rows by decreasing training support and resolve ties by stable key. This drops whole low-support feature rows without truncating an individual word’s alternative readings. The reader still rejects oversized or corrupted artifacts. A new artifact must be remeasured with both left-only and complete context and receive its own asset approval. The initial cleaned Fadel model needs no pruning.

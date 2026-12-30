# Offline neural candidate comparison

This development experiment compares character models trained from scratch against one another. Keep the [production scorer comparison](scorer.md) separate. The experiment does not change a shipped font, model, editor or keyboard.

## Run locally

Use Python 3.12 and the cached NumPy 2.6.0 package. NumPy supplies CPU matrix operations and non-pickle array storage under its BSD licence. No pretrained weights, remote service or corpus downloader are involved. Use authorized local Fadel splits from the [training notes](../../../README.md#contextual-case-endings--ضبط-أواخر-الكلمات-بالسياق). Keep text, role files, reports and weights in ignored local storage. Record permission to train and separately verify redistribution rights before considering any derived model for delivery.

Run from the repository root on the integrated revision containing [scorer.py](../../../scripts/scorer.py).

```sh
uv run --offline --no-project --python 3.12 --with numpy==2.6.0 \
  python -B -m unittest discover -s scripts -p 'test_neural*.py' -v

uv run --offline --no-project --python 3.12 --with numpy==2.6.0 \
  python -B scripts/neural_compare.py \
  --train data/fadel-train.txt --diagnostic data/fadel-test.txt \
  --epochs 2 --seed 42 --batch-size 512 --output data/neural-run
```

Choose a new output directory for each run. For a smaller development run add `--max-train-words 50000 --epochs 1` in place of the two-epoch budget. The cap stops after the segment containing the threshold. Diagnostic evaluation still uses the whole selected file. This deterministic prefix can be unrepresentative. Omit the cap for the full fitting split. Smaller batches lower temporary memory use and change optimization.

The complete run writes `report.json` after rechecking input hashes. An interrupted directory without a report is incomplete. Record the Git revision, source file hashes, NumPy, Python and OS versions, seed, budget, actual word counts and artifact hashes with the run. Repeat to a second directory and compare matching NPZ files with `cmp`. The report includes a run timestamp. Shuffling and initialization use seeded NumPy generators and single-thread CPU settings. Different math libraries and hardware can change floating-point rounding.

## Compared models

| Axis | Alternatives |
| --- | --- |
| Character encoder | `conv` learns a five-character convolution with two positions on each side. `rnn` trains forward and backward tanh recurrences through each complete current word. |
| Word context | `left` reads at most two preceding words. `both` adds up to two following words. Each neighboring word supplies its first and last two letters with boundary padding. Neither mode reads across a scorer segment boundary. |
| Mark classifier | `joint` shares one mark classifier for all letters. `split` trains different classifiers for internal letters and the final written letter, sharing the encoder. |
| Weight storage | Each candidate exports float32 and symmetric per-tensor int8 weights. Both are reopened and scored. Int8 storage is dequantized to float32 for computation. There is no integer inference speed claim. |

The eight fits yield sixteen scored files without role data. Each uses 12-dimensional learned character embeddings, a 32-unit hidden layer, cross-entropy and Adam at 0.003. All trainable layers receive gradients. The RNN uses 32 units per direction. Equal-length words form shuffled batches. The mark inventory has 15 classes including no mark and shadda combinations, excluding shadda with sukūn. Left context permits the entire current composition, including letters after the target character within that word. It cannot inspect a following word. Both modes operate on bare input without the pinned font, a dictionary or grammar fallback.

Each `TKNEURAL01` NPZ stores model settings, character and vowel order, tensors, and scales for int8. Use `neural_model.Model.load(path, digest)` with the SHA-256 recorded for the file. The loader checks the digest and tensor compatibility with pickle disabled. Keep the local report separate from any signed release manifest.

## Optional annotated roles

Fadel vowel labels alone do not establish roles. By default the report has zero role classes, no trained role classifier and null role accuracy. No error-detection supervision is provided. Never use rules, vowel-derived guesses, the diagnostic intents or a model's own output as training labels.

If independently reviewed, authorized annotations exist, add `--train-roles PATH` and optionally `--diagnostic-roles PATH` pointing to distinct UTF-8 JSONL sidecars. Each record must contain these fields.

| Field | Required value |
| --- | --- |
| `segment` | Unique one-based ordinal from `scorer.segments(path, Counter(), fit=True)` for training or `fit=False` for diagnostic, after line filtering and segmentation. |
| `bare_sha256` | SHA-256 hex digest of that segment's bare words joined by single ASCII spaces and encoded as UTF-8, without a newline. |
| `roles` | One reviewed role name per word or JSON null for unannotated occurrences. Omit entirely unannotated segments. |
| `reviewed`, `source` | Boolean true and a nonempty provenance reference. Validate provenance and reviewer agreement independently. |

At least two distinct training labels are required. The runner checks ordinals, alignment, hash and label count. A capped run must only include annotations inside its fitting prefix. With role data, four extra `joint-roles` fits add a classifier on the final hidden state and weight its mean annotated cross-entropy by 0.25. The eight mark-only controls remain. Missing roles are masked. Unseen diagnostic roles count as incorrect, and a missing diagnostic role set leaves accuracy null. The role vocabulary comes only from training and is stored in the local model.

## Read the evidence

- The runner reuses the scorer's segmentation, label mapping, deduplication and training reservation. The diagnostic file never contributes to fitting or the choice of epoch. Identical files, wholly overlapping bare segments and empty or unmarked splits fail. Partial exact segment overlaps and shared five-word windows are counted and retained in the descriptive totals for comparability. Work, author, edition, near-duplicate and source-family independence remain unverified.
- Compare the same file hashes and diagnostic word and letter counts across runs. Pair `left` with the keyboard baseline and `both` with the editor baseline. The statistical path can rely on a pinned font. Record that difference alongside the training budgets. No baseline results are included here.
- All rates in JSON are fractions with raw counts alongside. DER counts misclassified letters including no-mark positions. Internal DER excludes the last written letter. Required DER counts only gold marked positions. WER requires every letter in the word to match. Ending accuracy requires an exact final label including shadda or absence. Required ending accuracy omits gold nulls. Dagger alif is outside the label inventory. Zero denominators have null rates. Ending ECE is the count-weighted absolute confidence versus accuracy gap across ten equal-width bins. No calibration set or confidence correction is fitted.
- The separate `probes` entry uses the [28 targeted decisions](endings.tsv) and [existing checker](endings.py), including pre-suffix and support-alif cases. Only explicitly targeted vowels are graded. Typed clusters are copied intact after prediction. The encoder receives no typed-mark features, so passing a preservation target does not demonstrate passive disambiguation. The probes are synthetic and source overlap is unknown.
- These diagnostics cannot certify generalization, role or grammatical carrier accuracy throughout the corpus, typed-context reasoning, on-device conversion, physical performance or release readiness. The [independent evaluation and integration gates](README.md) remain open. No trained model or corpus score is claimed by the focused tests.

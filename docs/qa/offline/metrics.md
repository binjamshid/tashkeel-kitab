# Offline quality tools · schema 1

Use the [verification protocol](README.md) for acceptance and the [gate register](gates.tsv) for release evidence. These tools keep diagnostic parity, linguistic scoring and evidence review separate. No corpus, reviewed annotations, witness pack or device results ship with the tools.

## Focused checks

From the repository root, use Python 3.12 and the same dependencies as the existing evaluators and trainer. Prepare wheels and Python before disconnecting. The public workflow runs only the following checks with checked-in inputs and synthetic controls.

```sh
uv run --offline --no-project --python 3.12 --no-build \
  --with 'fonttools[woff]==4.69.1' --with uharfbuzz==0.57.0 \
  --with numpy==2.6.0 --with scikit-learn==1.10.0 \
  python -B scripts/quality_ci.py
# macOS with Swift
uv run --offline --no-project --python 3.12 python -B scripts/offline_host.py
# Repeat for a privately staged provider mix
uv run --offline --no-project --python 3.12 python -B scripts/offline_host.py --stage "$STAGE"
```

The Python lane requires all 165 controls, including diagnostics, ingestion, grammar, quality, scorer, neural, font trial, desktop conversion and package tests. The macOS lane runs 235 tests including the six workshop and 66 input session tests. It reopens desktop and web output and compares every transient class in GDEF with the rule pack. For TKP2 both the sequence and sense modes must carry exactly two transient marks. It also replays 28 targeted decisions for rules, hybrid, selected text and incremental typing. The large synthetic control uses generated strings and checks the join and arithmetic only. Both jobs require the immutable report checksum, original font digest, exact Full output for 21 inputs and the same failed targets. The 15 known failures remain visible. The existing strict diagnostic, real font port checks, 49,217-case comparison, XCTest and simulator work remain separate. Review test-count or baseline changes explicitly.

The [macOS host check](../../../scripts/offline_host.py) opens temporary listeners on IPv4 and IPv6 loopback, verifies that a local child can connect, then repeats the exact requests with the operating system denying network access. It requires a permission failure in both cases. An absent listener or a timeout fails the check. It then runs the existing Swift language, keyboard, workshop, verse and pinned-output checks under the same sandbox. This checks that process tree only. A simulator launched by its system service requires separate evidence. The hosted Swift job uses this wrapper after the development tools have been prepared.

## Local evaluation

Keep restricted data under an access-controlled directory outside Git. Use opaque IDs and public taxonomy codes. Freeze inputs, reviewer records, exclusions and hashes before selection. Keep separate run records per face, context budget, model, parser and prior. The examples assume a local Python 3.12 environment with the dependencies above and an existing private directory in `QA`.

```sh
python -B scripts/quality_data.py "$QA/corpus.jsonl"
python -B scripts/quality_score.py --surface editor --context sentence \
  --corpus "$QA/corpus.jsonl" --critical "$QA/critical.json" --gold "$QA/gold.jsonl" \
  --candidate "$QA/editor.jsonl" --baseline "$QA/prior.jsonl"
python -B scripts/quality_evidence.py "$QA/gates.tsv" --commit "$(git rev-parse HEAD)"
```

Each command writes a JSON object to stdout. Inspect `failures` even when retaining reports from a failed run. Exit 0 means the specified check passed, 1 means unmet gates and 2 means invalid input or usage. Missing dependencies are infrastructure failures. No public job uploads reports. IDs use 1–100 ASCII letters, digits or `_.:-`. Use UTF-8 JSON Lines, one object per line, no blank lines, duplicate keys or duplicate IDs. All positions below count from zero. Spans are half-open Unicode scalar ranges in the unchanged source sentence. Convert UTF-16 ranges before emitting the inputs.

### Independent review without showing predictions

Open [review.html](review.html) directly from disk. **Try a practice sentence** uses artificial text and cannot export answers. No service, browser storage or font download is involved. The CI browser job uses a separate, artificial two-word packet to exercise review, invalid marks, saving and restoring drafts, disagreement resolution and rejection of that tiny corpus. A passing software check supplies no human evidence.

Prepare the private input following the corpus schema below. Leave `reviewers` and `adjudication` absent until the specialists have actually reviewed the passages. Preserve every split and its original order. Keep the agreed rubric, license records and the mapping from opaque IDs to people under separate control.

```sh
python -B scripts/quality_review.py prepare "$QA/unreviewed.jsonl" --out "$QA/review.json"
python -B scripts/quality_review.py compare "$QA/unreviewed.jsonl" "$QA/one.json" "$QA/two.json" --out "$QA/resolve.json"
python -B scripts/quality_review.py finish "$QA/unreviewed.jsonl" "$QA/one.json" "$QA/two.json" "$QA/decision.json" --out "$QA/reconciled"
```

1. Give each specialist the same review packet and the agreed codebook. Keep their sessions and response files separate. They see the evaluation passages, anonymous occurrence IDs and offsets. The source catalog, register, split, training text, model output and the other person's answers are omitted. A passage can identify its own author. Apply access and privacy restrictions to every copy, including drafts.
2. For each word, select a letter and vowel or type the accepted reading. Use **Sentence word IDs** for overt heads and governors. Preserve the original letters, marks and their order. Record every accepted alternative. A change revokes confirmation. A draft contains incomplete text and cannot be submitted as a finished review.
3. Compare both responses against the original input. The comparison file contains both opinions only where the responses differ. An adjudicator opens it in the same page, reviews the disagreements and supplies a decision record ID. The decision is bound to both response digests and is required even for complete agreement. These digests detect mismatched files. They cannot verify identity, expertise or independence.
4. Finish in a new directory. The tool writes `corpus.jsonl`, `gold.jsonl` and `review.json` with digests and the corpus audit. A structurally valid but incomplete corpus is preserved and returns status 1. Invalid input returns 2. Source changes require fresh packets. Do not edit the generated assignments to force a pass.

### Corpus and gold

* **Corpus** has one record per source sentence or poetry line before chunking. Required fields are `id, text, split, register, doc, work, author, edition, family, license`. Use globally unique catalog IDs, including edition and recension family. The license ID points to a reviewed local rights record. Include every split in `train, development, calibration, diagnostic, blind, challenge`. Blind and challenge rows require `reviewers` containing two distinct specialist IDs, and an `adjudication` ID. A challenge also has `parent` pointing to a blind row with the same lineage and register, and a unique `variant` code per parent.
* **Independence** checks split boundaries on all five lineage fields, duplicate exact and folded passages, and shared five-token windows. Folding uses Unicode compatibility decomposition and removes marks, formatting and tatweel before Arabic token matching. Each overlap count is the number of later conflicting rows on that axis. Reject the run and curate exclusions separately. Derived challenges may overlap blind material. They never increase independent counts. Record unknown pretrained exposure, near versions, cross-sentence overlap and rights judgments in the human DATA review. The audit operates on supplied sentences, so submit complete passages before chunking and keep related versions in the same family.
* **Critical** is a JSON object keyed by all five registers, each with a nonempty array of distinct predeclared critical construction codes. The scorer requires 100 blind occurrences per listed construction. It also requires at least 1,000 independent sentences with unambiguous targets in each of `msa, classical, educational`, 500 lines in `poetry` and a separate minimum of 100 in `dialect`. The dialect minimum and 100-observation metric guards are conservative tooling defaults. Keep quotation preservation out of generalization counts.
* **Gold** requires an occurrence for every supported Arabic word in blind and challenge sentences. Each row contains `id, sentence, span, construction, oov, mandatory, unresolved, suffix, readings, witness`. Use booleans for the three flags. The suffix is a base-letter index or null. It must follow the carrier and align with a clitic cut. A reading has `form, carrier, role, state, sign, status, head, governor, cause, rationale, segmentation`. The carrier is a base-letter index, even for a nonvocalic sign. Label the reviewed anchor for deletion or an estimated realization. Segmentation is the ordered list of internal base-letter cuts. Use `gen` for genitive state, a separate sign code for its realization, and `visible, estimated, local, none` for status. Use stable occurrence or implicit-element codes for head and governor. Use a reviewed rubric ID for rationale. Free-text explanation quality requires an independent human grade.
* **Predictions** require exactly the gold ID set. Each row has `id, confidence, abstain, readings, witness`. Use top-reading confidence in [0,1]. An abstention supplies a reason code and confidence below 0.98. Otherwise use null. Supply one to three ranked distinct complete readings, including the actual emitted form first. For `editor` use all reading fields. For `keyboard` and `font` use only `form, carrier` and null witness. The adapter must derive the observed carrier from the aligned output or the runtime's declared decision. Never fill missing decisions from the gold. Use separate files for candidate and prior. Compare like surfaces and budgets.
* **Witness** is null for ordinary text. Anchor each reviewed passage and grammatical point once on a contained occurrence. Use only `class` for `outside, conflict, unavailable, illustrative`. For `verified, partial, possible` also require `source, edition, locator, span, locus, argument, variants`. Use catalog IDs, a contained locus, and a sorted nonempty list of unique accepted variant IDs. Compare the entire record. Distinguish an omitted reference from an explicit refusal. Mark required exact items mandatory. Actual edition contents, nested or competing references beyond this single anchored record and reverse lookup still require the witness matrix.

The following paired rows demonstrate the schema for a synthetic occurrence in a sentence containing only `كتابه`. They are deliberately too small for a release run.

```json
{"id":"o","sentence":"s","span":[0,5],"construction":"noun","oov":false,"mandatory":true,"unresolved":false,"suffix":4,"readings":[{"form":"كِتابُهُ","carrier":3,"role":"subject","state":"nom","sign":"damma","status":"visible","head":"root","governor":"implicit","cause":"nominative","rationale":"rule1","segmentation":[4]}],"witness":null}
```

```json
{"id":"o","confidence":0.99,"abstain":null,"readings":[{"form":"كِتابِهُ","carrier":3,"role":"subject","state":"nom","sign":"damma","status":"visible","head":"root","governor":"implicit","cause":"nominative","rationale":"rule1","segmentation":[4]}],"witness":null}
```

The suffix and final cluster match. The carrier, required mark and whole reading fail. The incorrect kasra counts as excess.

### Reading the report

* `schema, surface, context, sha256, seed, draws, data, comparisons, slices, macro, failures` identify a CLI score. `data` has split sizes, blind counts, documents, overlap counts and audit failures. `comparisons[group]` has candidate and baseline counts, document count, deltas, intervals and failures. Groups separate each register, adjudicated ambiguity and editor partial retrieval. Only blind unambiguous cases enter register floors.
* A count block has `rows, numerator, denominator, rates`. Null means zero denominator. DER counts incorrect mark clusters per eligible base and WER counts words with any error. `_marked` restricts to marked bases, `_internal` excludes the grammatical carrier while retaining suffix letters. Word scoring uses the supported Arabic alphabet, tanwīn, short vowels, sukūn, shadda and dagger alif. Canonical mark order is equivalent for scoring. The original bases and typed marks must still be present in scalar order. Punctuation, surrounding text, unsupported scripts, structural edits and revision preservation require the TEXT checks on full output.
* `last` measures the last cluster, `carrier` requires the correct index and cluster, `required` excludes null targets and `suffix` compares the complete marked suffix. `null_fp` counts inappropriate marks. Per-mark precision and recall use Unicode code point keys. Correct and excess kasra rates include per-thousand views. `genitive` measures correct carrier realization for genitives regardless of sign. `role:CODE` and `state:CODE` use twice true positives over gold plus predicted counts for F1. Macro F1 averages represented codes. `whole` requires every field to agree.
* Ambiguous probes require a coherent alternative. Their fields never supply piecemeal credit to unambiguous metrics. Top-1 requires commitment. Top-3 tests options even when abstaining. Mandatory failures, false attributions and committing on required unresolved cases block the run. Confidence bins, Brier score, expected calibration error, selective risk and coverage use complete-reading correctness. High confidence starts at 0.98.
* `slices` separates blind and challenge data by register, construction, length, OOV, partial marking, final base, surface, context and applicable challenge variant. Surface totals give micro counts. `macro` averages defined rates across each axis and reports contributing strata. Slices are descriptive. Release comparisons resample paired source documents 2,000 times with seed 20261230. Report candidate, baseline and candidate-minus-baseline percentile intervals at 95%. Missing groups, fewer than two documents, fewer than 100 observations on a gated metric or undefined bootstrap denominators fail. Apply the [protocol floors](README.md#metrics-and-acceptance) to lower bounds separately per prose register. A supported regression fails even above a floor. Existing excess kasras must decrease without loss of correct kasras or genitives.

## Evidence bundle

Copy the template TSV locally. Preserve its columns, all 21 unique gate IDs and required evidence descriptions. Record pending, blocked, failed or passed for each. Every passed row needs all fields, UTC as `YYYY-MM-DDTHH:MM:SSZ`, the exact 40-character commit, artifact and fixture SHA-256 values, platform/OS/host/locale, procedure, reviewer and defect/retest record. Use `none` for no defect. Set `expected_actual_count` to summed `expected/actual/passed` counts. Set `evidence` to `relative/receipt.json#SHA256`. Keep every referenced file nonempty beneath the register directory.

Each JSON receipt contains `schema` equal to 1, `gate, commit, artifact, fixture, proof, cases`. Artifact and fixture are paths matching the register digests. Proof is a separate file descriptor with `path, sha256`. Each entry in `cases` is keyed by scenario and contains positive integer `expected, actual, passed` counts that must agree. The [scenario inventory](../../../scripts/quality_evidence.py#L17) lists required names and minima. Include additional tests in the same format. Keep raw evidence with the receipt.

* DATA adds `inputs` with file descriptors for `corpus, gold, critical` and an array `pairs`. Each pair has `surface, context` and descriptors for `candidate, baseline`. Replays must pass for all three surfaces. Include every tested face and budget.
* QUR uses the actual approved numbered reference as its fixture. The existing validator checks the pinned hash and 77,800 words. TTF, WOFF2 and editor each require 6,236 successful reference checks. Retain per-verse results as proof.
* PERF proof is a JSON list of target records. Each needs `target, surface, cold_ms, warm_ms` with at least 30 cold and 1,000 warm positive measurements. Editor requires `words` equal to 250. Font requires a paired `baseline_ms` array. The validator checks nearest-rank warm p95 against 50 ms, 1,000 ms or 1.25 times baseline p95 respectively. Retain raw load, memory, energy and sustained-run traces for review.

The validator checks structure, local file integrity, declared counts and the stated replay checks. It cannot establish who ran a command, inspect a device from a receipt, independently license a work, or authenticate an attestation. Review raw records and all required platform combinations before closing a gate. A clean register confers no approval to publish.

### Paired development comparisons

Use [paired_readings.py](../../../scripts/paired_readings.py) on the local diagnostic files. The reference is the original face. For text modes the reference uses the same Swift executable and tables with its optional providers absent. This isolates the effect of the optional assets at a given code revision. Rebuild a prior revision separately for a historical product comparison.

```sh
python -B scripts/paired_readings.py "$DATA/news-test.diac" --news --mode font --font "$FONT"
python -B scripts/paired_readings.py "$DATA/news-test.diac" --news --mode editor --probe "$RUN/measure_corpus" \
    --font "$FONT" --sentence "$EDITOR" --syntax "$SYNTAX"
python -B scripts/paired_readings.py "$DATA/fadel-test.txt" --mode direct --probe "$RUN/measure_keyboard" --keys "$KEYS"
python -B scripts/paired_readings.py "$DATA/fadel-test.txt" --mode committed --probe "$RUN/measure_keyboard" --keys "$KEYS"
```

Run each surface separately on both registers. News accepts any complete aligned alternative. The classical measurement ignores dagger alif, matching the corresponding diagnostic. Compare both-correct, both-wrong, recovered and lost final clusters. Include null targets, required marks and an additional check of fatḥatan before a support alif. A support alif can be correct even when the consonant has lost its vowel. The internal metrics omit the written final cluster. Neither those metrics nor the last-cluster results identify the complete grammatical carrier. The two corpora lack independent document IDs for these comparisons. The paired 95% intervals use 2,000 resamples of whole original input lines with the fixed seed, retaining every segment on its original line. Only the reviewed, document-level scorer above can qualify a release.

### Selecting an editor update

Select on the validation files only. The first pass needs the same local training environment as [train_sentence.py](../../../scripts/train_sentence.py). Each export must descend from the same selected editor fit. The selector checks the two training sources and both validation digests, scores ordinary and overlapping windows, and attributes each letter to exactly one window. It tests the saved improvements and a bounded set of averages of recent improvements. The original stays selected when no option reduces both letter and ending errors without losing correct kasras or adding excess kasras in **each** register and window arrangement.

```sh
python -B scripts/select_registers.py --original "$RUN/mixed" --continuation "$RUN/sentence2" \
    --validation "$DATA/fadel-val.txt" --reserved "$DATA/wiki-reserved.txt" --out "$RUN/choice" --device mps
for register in classical modern
do
    corpus="$DATA/fadel-val.txt"
    if [ "$register" = modern ]; then corpus="$DATA/wiki-reserved.txt"; fi
    python -B scripts/paired_readings.py "$corpus" --mode editor --probe "$RUN/measure_corpus" \
        --font "$FONT" --syntax "$SYNTAX" --prior-sentence "$EDITOR" \
        --sentence "$RUN/choice/ArabicSentence.bin" > "$RUN/choice/$register.json" || exit 1
done
python -B scripts/select_registers.py confirm "$RUN/choice/replay.json" \
    "$RUN/choice/classical.json" "$RUN/choice/modern.json"
```

Here `$EDITOR` is the preceding sentence binary. The reserved modern input uses the training file format. Only the separate WikiNews test uses `--news`. Run confirmation only for a replacement. It requires matching validation sources, executables, lexical tables, fonts and model identities, reconciles the changed word counts and rejects a higher word error count. It prints the eligible model digest on success. Repeat the targeted language checks on the assembled app. Model selection and release qualification are separate decisions.

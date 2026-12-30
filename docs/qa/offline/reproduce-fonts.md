# Local contextual font qualification

Use Python 3.12 with the [training dependencies](../../../README.md#contextual-case-endings--ضبط-أواخر-الكلمات-بالسياق). The inputs stay under ignored local storage. Verify notices and permitted uses before training and again before distributing any derivative. The research proof used the Fadel training, test and validation files at the linked revision and the QCRI Wikipedia corpus and WikiNews 2024 multi-reference file at [b677f2e](https://github.com/qcri/advancing-arabic-diacritization/tree/b677f2e35818fe1cc8c71c06a250416e5e4622d1). Name the inputs `fadel-train.txt`, `fadel-test.txt`, `fadel-val.txt`, `wiki-train.jsonl` and `news-test.diac`. The numbered Tanzil Simple Plain 1.1 file is bundled verbatim. Preserve the [Tanzil Project](https://tanzil.net/) attribution, link and embedded notice. Protected references must match the exact pinned edition.

Choose a fresh output folder. Never reuse a stale prior after changing the grammar. The selector, training and deployment tests are independent. Do not use these development diagnostics in place of the sealed expert-reviewed corpus.

```sh
set -eu
d=data
v=ios/Resources/tanzil-plain.txt
python -B scripts/prepare_offline_prose.py "$d"
python -B scripts/train_context.py --jobs 5 --train "$d/context-train.txt" --verses "$v" --output "$d/case-model.json"
python -B scripts/port_font.py --base-font base/Kitab-Regular.woff2 --family 'Kitab Context Proof' --case-model "$d/case-model.json" --output-dir "$d/proof"
python -B scripts/refine_context.py --jobs 5 --train "$d/context-train.txt" --verses "$v" --prior "$d/case-model.json" --reference-font "$d/proof/KitabContextProof-Regular.ttf" --output "$d/sequence.json"
python -B scripts/port_font.py --base-font base/Kitab-Regular.woff2 --case-model "$d/sequence.json" --family 'Kitab Bayan' --output-dir "$d/proof"
font="$d/proof/KitabBayan-Regular.ttf"
python -B scripts/check_font_port.py --base-font base/Kitab-Regular.woff2 --ttf "$font" --family 'Kitab Bayan' --sequence --verses "$v"
python -B docs/qa/offline/endings.py --kitab-ttf "$font"
python -B scripts/eval_font.py --font "$font" --tash-test "$d/fadel-test.txt" --out-json "$d/diagnostic.json"
python -B scripts/measure_shaping.py "$font" > "$d/timing.json"
```

The Apple portable pack uses the original prefix by default. For a local contextual build, pass `--case-model data/sequence.json` to both the generation and check commands for [the rule exporter](../../../scripts/export_workshop.py). Keep the matching generated Swift pin and compressed asset together. Record and review the exact compressed digest before revising the shipping asset manifest. Do not change the pinned Kitab TTF. Compile [the local round-trip checker](../../../ios/Tools/check_workshop.swift) with the FontWorkshop shared Swift files and matching pin. Pass the compressed pack path followed by each base file authorized for conversion. This check runs the same Core Text verification as the app and reopens WOFF2. It does not publish the result.

For the desktop build, supply `WORKSHOP_MODEL` and its reviewed `WORKSHOP_MODEL_SHA256` together as described in [the workshop guide](../../../desktop/README.md). Check the app in an isolated offline environment and retain the original and output digests, reports and notices.

For a nonpublishing simulator candidate that leaves the repository defaults intact, use the following inside the pinned environment. Replace the shell variable with a digest you independently verified on the actual compiled pack. Keep the directory off the checkout and do not use this flow to replace an existing app archive.

```sh
python -B scripts/stage_apple_workshop.py --directory "$PRIVATE_STAGE" \
  --case-model data/sequence.json --approved "$APPROVED_COMPRESSED_DIGEST"
```

The isolated directory contains the Apple targets, required resources and verifier. Build its simulator targets, run the same tests and confirm the installed app and extension with its copy of verify_offline.py. This is separate from store signing or a release. Do not publish the private model, test corpora or build inputs.

Use [measure_news.py](../../../scripts/measure_news.py) with the WikiNews multi-reference file, the compiled Kitab proof and a locally compiled [measure_corpus.swift](../../../ios/Tools/measure_corpus.swift) next to Witnesses.json, tanzil-plain.txt and ArabicScorer-policy.json. It records the input digest, token exclusions and the comparison for each path. Each token must agree with a whole reference. Word-level alternatives cannot be spliced into a synthetic answer. Cases with different underlying letters are separated and counted. This diagnostic has a different annotation convention from Fadel. Never average the two to mask a regression.


### Enhanced editor candidate

The optional `--editor-font` argument of stage_apple_workshop.py accepts only the locally qualified KitabBayan-Regular.ttf proof. Its independent digest, byte count, glyph count and PostScript name are checked alongside the original engine's independent pin. An absent optional resource selects the original provider. If a present proof fails validation, use the literal view and report the broken package. Do not replace that resource with a user-selected or unverified face. End-user font conversion never installs a new predictor.

Run `scripts/measure_editor.py` with `--font` and `scripts/measure_news.py` with `--editor-font` to compare the same compiled proof in the editor. Keep the news script's `--font` option for the standalone face under comparison. The interpreter paths and candidate IDs must be logged separately. The proof is a build-specific local asset. A new build requires requalification, never an automatic change to expected digests.

### Checking an indexed sequence build

Use the same base, family, training data, grammar, compiler dependencies and model for both builds. Save the earlier TTF before rebuilding. The sequence path partitions the six large character passes by a mandatory neighboring class. Each nested lookup still checks the complete original context. The pinned TTF and the original workshop pack stay unchanged.

```sh
python -B scripts/compare_shaping.py "$PREVIOUS_TTF" "$CANDIDATE_TTF" "$FADEL_TEST" "$NEWS_TEST"
python -B scripts/measure_shaping.py "$CANDIDATE_TTF"
python -B scripts/quality_ci.py --swift
```

The first command compares glyph IDs, source clusters, advances and offsets on 1,010 synthetic inputs and both local corpora. It rejects identical files, empty inputs and missing glyphs. Compare two builds of the same design. The timing command instead pairs the candidate against the original public TTF. Keep each run's complete JSON, including misses. Repeat on an idle host and report the load conditions separately. Run the verse and port checks above on both output formats as well.

The Swift check queries the local witness index with the marks removed from all 6,236 numbered verses. It requires every source to appear with the right span and validates each protected word against the exact bytes of its source. It withholds automatic protection for passages under four words or with competing references. The same check also compares the editor’s full output byte for byte with each supplied verse and every eligible restoration. For a private proof replay, compile [check_witnesses.swift](../../../ios/Tools/check_witnesses.swift) with the shared Arabic sources, EngineGlyph and TashkeelEngine using the Swift job in [quality_ci.py](../../../scripts/quality_ci.py). Place the same three checked resources next to the executable and pass the pinned proof TTF from the repository root. The keyboard, mixed excerpts and end-user export have separate tests.

### Meaning and typed-vowel checks

Keep the unmodified sequence JSON for repeatability. Generate a separate input for the supported homograph groups. This checks the original 1,430 numbered safeguards and leaves the trained labels untouched.

```sh
python -B scripts/sense_rules.py --model "$DATA/sequence.json" --output "$RUN/senses.json"
python -B scripts/port_font.py --base-font base/Kitab-Regular.woff2 --family "Kitab Bayan" \
  --case-model "$RUN/senses.json" --output-dir "$RUN/proof"
python -B scripts/check_font_port.py --base-font base/Kitab-Regular.woff2 --family "Kitab Bayan" \
  --ttf "$RUN/proof/KitabBayan-Regular.ttf" --senses --verses ios/Resources/tanzil-plain.txt
```

The enhanced workshop rule pack uses TKP2 mode 3. Earlier modes retain their original checks. An outer lookup restricts manual marks to exact word boundaries. A nested lookup reads a nearby supplied mark, including either order of shadda and short vowel. An unmarked target receives the implied mark only when the supported alternatives agree. For instance the yāʾ in الدِّين remains a long vowel even if a neighboring expression normally favors الدَّيْن. A user-supplied mark on yāʾ itself takes precedence.

Recheck the compressed bytes and Core Text round trip before staging. For a private research build keep the complete matching pack and model notices. Supply each optional weight and its independent digest as a pair.

```sh
python -B scripts/stage_apple_workshop.py --directory "$STAGE" \
  --case-model "$RUN/senses.json" --approved "$PACK_SHA" \
  --editor-font "$RUN/proof/KitabBayan-Regular.ttf" \
  --sentence "$SENTENCE" --sentence-sha256 "$SENTENCE_SHA" \
  --keyboard "$KEYS" --keyboard-sha256 "$KEYS_SHA" \
  --syntax "$SYNTAX" --syntax-sha256 "$SYNTAX_SHA" --syntax-license "$PADT/LICENSE.txt"
```

Only the small, separately trained prefix model is eligible for the keyboard. It receives no following words and can return a suggestion only at the active occurrence. The app-only assets remain outside the extension. The [replay guide](linguistic-replay.md) describes the separate data, rights and qualification boundaries.


### Repeating a sequence fit

The number of corpus workers controls HarfBuzz extraction only. The two seeded K-means steps run inside a scoped single-thread numerical context supplied by threadpoolctl, a dependency of scikit-learn. Processing identical encoded observations twice with twelve OpenMP workers produced different word-class assignments. Even a small difference affects downstream references. The focused regression forces a multithreaded host before fitting and confirms the caller's settings are restored afterward.

On 30 December, two fits under host thread limits of three and eight both learned 10,550 initial transitions, 11,548 readings and 453 collocations. The sense overlay added 680 readings and retained 1,430 numbered safeguards. Both resulting JSON files matched the first proof byte for byte with SHA-256 `954d8ff66ba4d14862978b90a46afc5b715d0f37ed0be8ae54ec72d33bee8721`. The different parallel result with 1,431 guards is excluded. A new platform or toolchain must repeat the check before reusing a prior artifact approval.

### Browser shaping and copying

The [layout check](../../../scripts/check_web_fonts.py) compares the portable face on raw words with its unmodified original on explicitly marked text. It compares pixels at the same position on the canvas, in ordinary page content and in an editable text area. Each input also has to differ visibly when the original face receives the raw text. Read the selected text back without normalization. The native [WebKit harness](../../../ios/Tools/check_webkit.swift) runs outside the app and keyboard with a nonpersistent data store, restricted navigation and a document policy that blocks remote loads. The Playwright contexts are disconnected and reject attempted page requests.

Use a private test directory on the host's internal drive for the browser binaries, caches and temporary files. With Python 3.12, the font compiler's dependencies and Playwright 1.64.1 with its matching browsers prepared locally, run the following. On macOS the last command uses the installed WebKit framework. The public Linux job builds an uncolored portable face with the unchanged v2 rules and runs both Chromium and Firefox on the 19 original examples. Enhanced checks add 80 contextual examples and retain the same imperative distinction used by the HarfBuzz checker.

```sh
python -B scripts/check_web_fonts.py base/Kitab-Regular.woff2 "$PUBLIC_WOFF2" --pinned --engine chromium --engine firefox
python -B scripts/check_web_fonts.py base/Kitab-Regular.woff2 "$BAYAN_WOFF2" --engine chromium
python -B scripts/check_web_fonts.py base/Kitab-Regular.woff2 "$BAYAN_WOFF2" --engine apple
```

For a host that uses the automatic canvas default, add `--automatic-canvas` to run and strictly compare that path as well. On the development Mac an unconfigured Chromium canvas rendered only 14 of 80 contextual examples identically. Setting normal font kerning and optimizing legibility fixed the canvas. WebKit's preformatted layout still shaped words separately with `pre`, `pre-wrap` and `break-spaces`. It preserved context in these examples with `pre-line`, which retains line breaks but can collapse runs of spaces. The demo switches back to preserving whitespace when there are tabs, indentation, repeated spaces or an unfinished trailing space. The underlying text remains intact. A host that cannot shape the complete run still needs the Unicode output for those contexts.

### Separate PDF drawing and copying

The [native writer](../../../ios/Tools/check_pdf.swift) and [comparison script](../../../scripts/check_pdf.py) exercise the fixed Kitab cases on macOS. Install Poppler on the test host for its raster and text readers. The two local Kitab files must be the approved faces. Keep the generated test pages private. Omit `--senses` for the 19-case public proof.

```sh
python -B scripts/check_pdf.py "$BAYAN_TTF" --sha256 "$BAYAN_SHA" --senses \
    --keep "$RUN/pdf-probe" > "$RUN/pdf.json"
```

Each page contains one synthetic line. Both native PDF and a separate test-only source layer compare the visual output of the unmarked candidate with the original font showing explicit marks. Each visual measurement compares every pixel of nonblank, unclipped page rasters. A repeated-word control must look different in the original unmarked face. It is counted in the copy checks but has no reference reading. The source-layer experiment draws the original shaped paths and supplies selectable characters from the input, limited to the BMP fixtures. It does not change the font or how third-party applications produce PDFs.

For the display font, copied Unicode must match the text that was actually supplied. Check Apple PDFKit and Poppler separately. Exclude only directional embeddings and page separators that Poppler generates for these fixtures. Do not normalize a supplied mark or an internal space. A single copy or rendering difference exits nonzero even if the page looks right. If a reader changes the text, keep the original editable document or Unicode text alongside the exported PDF.

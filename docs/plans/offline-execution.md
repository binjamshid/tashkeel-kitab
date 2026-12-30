# Offline Arabic implementation record

## 2026-12-30

**Scope.** Execute the full plan on iPhone and iPad simulators and emulators only, as directed by the owner. Use the installed iOS 27.2 runtime. Physical devices and installation on a user's phone are outside this run. Keep all 21 functional gates, evaluation safeguards and offline requirements. Mark host-specific checks unavailable where an emulator cannot supply evidence.

**Starting point.** main d1b6aee. The original Kitab face and integrity checks remain in place. The accepted baseline is the checked-in 28-target diagnostic. No sealed human-annotated corpus, licensed Traditional Arabic files or device-independent rendering results were provided at start.

**Plan challenge.** Keep the pinned validator separate from component-level locks. Pass marked preceding words and validate their bases. Track carrier separately from suffix. Require original source locators, exact edition matching and safe degraded states. Verify compatible output against each face before publishing. Exercise editor input above 4,096 UTF-16 units, revision barriers, resource membership, contaminated splits and fallback behavior independently.

**Work in progress.** The coordinator owns integration, input preservation, app review, resource membership, training, packaging and evidence. Separate worktrees cover the grammar, keyboard, concordance, scorer, quality tools, contextual lookups, Apple workshop and desktop converter. Input splits are prepared locally from the pinned Fadel and QCRI sources with test/validation exclusions. Keep all raw training data off Git. Verify the Tanzil edition against the trainer hash. Next integrate each lane, measure its actual outputs and record gaps before release.

### Integration checkpoint

- Added the offline Apple editor, role analysis, explicit mark constraints, selection review, pending-word choices, concordance, scorer, font workshop and keyboard integration. The original TTF remains pinned. The scorer was trained on 39,808 filtered Fadel lines with a held-back subset, 1,521,433 fit words, 124,765 features and 2,899,871 bytes. See the [training recipe](../qa/offline/scorer.md). The Fadel source and notice are from [the pinned repository](https://github.com/AliOsm/arabic-text-diacritization/tree/e083579c03e489936200b69d792fd426bb576743). Recheck separate distribution rights before shipping.
- The editor and keyboard diagnostic improvements are separate from the original font. Pinned behavior was unchanged on 21 inputs. Full-sentence rules, hybrid, keyboard selection and word-by-word typing each passed 28/28 ending decisions locally. Incremental typing originally missed three construct decisions. Offering a construct-head reading before committing predicted nunation fixed those tests. No past token is overwritten.
- The Python control lane ran 81 tests and the witness verifier checked 6,236 verses, 77,800 words, 12 loci and four negative controls. Archive and offline resource checks ran 13 tests. Simulator bundle digests match and Full Access is false. These results do not establish correctness on unseen prose, all host environments or expert agreement.
- The desktop workshop generated and inspected Unicode suggestions in both languages with network egress denied. A variable Noto Naskh Arabic face was inspected in both layouts. Reloading previously duplicated the face. The converter now resets that list. The pinned Amiri Regular proof passed 38 checks per TTF and WOFF2 plus native layout. Fonts used for development were retrieved separately from the Google Fonts repository under their included notices.
- In progress at this checkpoint: iOS runtime tests, independent rendering checks, full development-corpus measurements, neural comparison, new contextual font training and export. The initial simulator build attempts exposed a stale signature, duplicate declaration and a method-reference mismatch. These were repaired before retrying. Keep the release evidence register pending until each receipt has supporting results.

### Simulator and calibration checkpoint

The first iPhone Air Xcode run completed 123 tests with zero failures after the integration fixes. The separate four writer UI cases passed, including Arabic large type, English notices, entering Arabic text, copying a result, finding a rule and opening the workshop. The first keyboard host attempt could not find an enabled extension. The simulator setup flow used the system Keyboard settings list and left Full Access off. Recheck the actual extension separately. The macOS pinned-engine parity check compared 49,217 cases with zero differences and zero unavailable cases.

The packaged developer workshop started with outbound networking denied. Its Qt source interface processed the same synthetic input and loaded a variable face in both languages. Amiri Regular and Bold, TTF and WOFF2, each passed 38 prediction checks and the original layout checks. These are development fixtures, not permission to distribute an arbitrary user's fonts.

#### Fadel development diagnostics

Measured 2,500 segments, 107,291 words and 426,469 Arabic letters. These comparisons concern the last written letter, not a reviewed syntactic carrier or an expert assessment of explanations. The development set informed changes. Numbers cannot certify the blind quality gate.

| Path | Correct written endings | Wrong final kasras | Correct final kasras | DER | WER |
|---|---:|---:|---:|---:|---:|
| Pinned TTF | 85,967 | 11,169 | 19,584 | 9.53% | 27.15% |
| Initial Swift hybrid | 81,981 | 5,899 | 15,265 | 11.06% | 32.85% |
| Calibrated Swift editor | 89,435 | 9,690 | 19,920 | 7.61% | 21.87% |
| Contextual Kitab proof, first pass | 91,461 | 7,235 | 19,851 | 7.52% | 21.83% |

The first hybrid overruled useful readings when a clause was incompletely recognized. The validation-fitted selector preserves typed evidence and picks a whole reading. The [calibration recipe](../qa/offline/scorer.md) explains the paired comparison. The repeated statistical model was byte-identical. The diagnostic still contained 3,130 matching short segments under the scorer's segmentation. No five-word overlaps were found in that comparison. Attribution and independent validation still matter.

The eight neural pilots also ran with two epochs on filtered Fadel training data and both float and quantized evaluation. The best ending result among these short training runs was 81.718% for the quantized bidirectional recurrent split model. Keep the smaller-footprint inference alternatives as research candidates until the full accuracy and latency protocol is satisfied. No role training was inferred from unreviewed labels.

The first contextual Kitab proof passed the 6,236 numbered verse render checks and 100 Arabic shaping checks in both formats. Its 25/28 ending result missed the case and suffix of قرأت كتابه and a diptote. A change to portable glyph naming initially prevented the second pass. Verify numeric glyph ports using the exact artifact manifest, input hashes, native glyph prefix, character map and nonempty rendering counts. Re-run the stronger compiled font and keep failures visible.

### Host and converter checks

- The four editor UI flows passed on iPhone Air and iPad (A16). The tablet run also completed 151 unit and integration tests. The phone's 13 keyboard host tests exposed an Internal-mode regression for an isolated ambiguous word. Retain the written terminal vowel separately from a grammatical carrier when the role is unknown. After the fix, the same copy and paste test and the Endings host test passed. A separate 53-test iPhone run also passed. These runs overlap and their counts must not be added together.
- On the iPad simulator, the warm provider p95 for 1,000 samples was 40.49 ms for a 250-word preview and 0.51 ms for a three-word keyboard request. Each test also loaded the providers afresh 30 times. These are in-process measurements. Cold OS launch, energy, peak memory and sustained pressure still need evidence.
- The first contextual Kitab proof took 1.114 times the pinned shaping p95 on the paired 1,000-run sample. The desktop workshop previewed, converted and verified a variable Noto Naskh Arabic instance at weight 650 with network egress denied, retained the input digest, and validated the ZIP. TTF and WOFF2 each passed eight native and 38 additional checks. A temporary OpenType collection with CFF/CFF2 faces and a standalone CFF face passed desktop compilation. Synthetic containers supplement real user files only.
- Apple conversion first rejected Noto Naskh Arabic because U+0020 and U+00A0 share one glyph. The compiler now uses one compatible physical-space route while preserving the original character map. The contextual portable package passed desktop and web round trips for Kitab, Amiri Regular and Bold, and the Noto variable face using Core Text on macOS. Apple still excludes incompatible outline and variation tables. Check each declared support path separately.
- The first sequence attempt correctly stopped on conflicting verse readings. The full-reference regression reproduced collisions at two pairs of numbered positions with radius five. Radius six distinguishes all of them. The trainer must still verify rendered output for both formats. The on-device verified-reference viewer checks the exact supplied numbered text independently of annotation confidence.

### Sequence qualification

The second pass measured 5,003,868 words, 37,002 classified forms, 10,550 initial transitions, 11,548 readings and 453 collocations. Fixture 13 exposed a single-class history inserting unwarranted tanwīn. Require both left-context positions before using a class-only estimate to introduce nunation. Rebuilt 1,430 safeguards with the six-word window. The [reproduction guide](../qa/offline/reproduce-fonts.md) describes local asset staging and model checks.

The rebuilt Kitab Bayan proof passed 28/28 targeted endings, 154 Arabic checks, eight native-layout checks and all 6,236 numbered comparisons in each format. On the Fadel diagnostic it had 93,027 correct written endings (86.71%), 5,656 excess kasras, 19,906 correct kasras, DER 7.06% and WER 20.43%. The first paired shaping run took 1.306 times the pinned p95 against the proposed 1.25 limit. Keep that result visible, regardless of retests. The enhanced Apple rule pack reproduced the Kitab, Amiri and variable Noto round-trip tests. The Apple simulator build verified its matching assets, separately from the pinned public fallback.

The iPad completed all 13 keyboard host cases. On iPhone the warm editor and keyboard provider p95 values were 41.46 ms and 0.50 ms on the same synthetic workloads. These do not validate a real device. The packaged desktop executable completed its own worker, input and conversion checks with outbound networking blocked.

On 9,052 aligned WikiNews 2024 words the published prior had 1,504 ending errors, the sequence font had 1,231 and the initial calibrated editor had 1,626. The sequence font lost 42 correct final kasras on this register. These are development diagnostics and the loss is an open regression.

### Verification snapshot

The final public simulator run on iPhone Air passed all 31 selected engine, rules, font, witness and provider tests, 13 keyboard host tests and four editor UI cases. The iPad (A16) passed the 151-case regression run, four editor UI cases, the simulator setup check, both timing tests and all 13 keyboard host tests. The separate local candidate embeds the qualified sequence pack. The public checkout keeps the reproducible pinned workshop pack as the default and supports local staging of enhanced packs. The local desktop executable exercised its packaged export worker in a process with outbound network connections denied. No external service, store or deployed support page was updated.

The larger mixed-source experiment initially exceeded the 8 MiB resource budget. Retaining complete rows by support capped it at 8,388,605 bytes. It reduced WikiNews ending errors to 1,544 versus 1,626 for the original hybrid, but reduced correct endings on Fadel to 88,648 from 89,435. Keep it out of the default bundle. The WikiNews diagnostic permits whole alternative readings (753 multi-reference tokens), separates 17 unaligned tokens and segments at 1,547 boundary tokens. Differences from other published evaluation protocols are expected.

Paired sequence-font shaping p95 ratios were 1.306, 1.335 and 1.073. Two of the three missed the proposed limit. Do not claim a performance pass. See [all open qualification requirements](../qa/offline/qualification.md).

### Optional contextual editor

In the local research build only, the additional Kitab Bayan face can supply the editor's initial reading. This face is pinned independently and stays out of the extension. The original pin and offline fallback remain unchanged. The package verifier checks both the model and the correct app-only resources. The same-size replacement and truncated-face negative controls failed as required.

Comparing the stronger face with the compact Fadel scorer yielded 94,169 correct written endings of 107,291, 5,443 excess and 20,065 correct final kasras, DER 6.14% and WER 17.47%. WikiNews had 1,380 ending errors, 533 excess and 2,746 correct final kasras. The separately tested 8 MiB mixed-source alternative yielded 93,882 correct Fadel endings and 1,333 WikiNews ending errors. Retain the compact model for this candidate given the better Fadel ending result and smaller resource. It is still below the editor quality floor. Loss of correct kasras and internal-vowel regressions on news require further work. The grammatical role and explanation gates cannot be inferred from these spelling measurements.

The public build keeps the original Kitab resources as its default. Qualified local staging adds the enhanced workshop pack and the independently pinned editor face. Do not treat those private builds as approval to republish source materials or release an application. Use the blinded review process in the test protocol before making accuracy claims.

### Follow-up on font speed, editor endings and witness search

The original local sequence face missed all three repeated paired p95 checks (1.339, 1.321 and 1.300 against the unchanged public face, limit 1.25). The revised sequence compiler partitions six character lookups by one required neighboring class. It retains the full inner rules and their priority. The TTF grows from 16,601,512 to 16,772,212 bytes. The pinned public assets are unchanged.

The comparison rejected a deliberately different font at its first challenge. HarfBuzz 15 then matched both sequence builds on glyph IDs, clusters, offsets and advances for 1,010 challenges, 2,500 Fadel segments and 1,350 aligned WikiNews segments. Each output format passed 154 Arabic and eight native cases plus all 6,236 verse comparisons. The TTF passed 28/28 ending probes. Core Text round trips succeeded on Kitab, both Amiri weights and variable Noto Naskh. The workshop test's original synthetic prefix lacked the character passes. It now exercises all sixteen buckets per pass, including the extension header bounds.

The new Swift search check removed the supplied marks from every numbered verse, looked it up and checked the original range. All 6,236 sources were found. For 5,381 unambiguous passages the protected words matched the source bytes. The remaining 855 were short or had competing references and did not supply automatic replacements. This check runs in the Swift CI job alongside the existing synthetic probes.

The editor now separates adjacent combining marks in the policy lookup keys. Swift otherwise equates different orders under Unicode canonical equivalence. The pinned file retains its digest and all 419 entries can be addressed. The selector rechecks uncertain endings individually, protects typed evidence and keeps a certain genitive supported by the grammar and font. The iPhone Air simulator passed 22 analysis and witness tests. Repeat with the independently pinned indexed proof, record performance with no simulators running and compare the two diagnostic corpora before changing qualification status.

Three runs with competing workloads yielded paired warm p95 ratios of 1.111, 1.130 and 1.091. One had an absolute p95 of 85.58 ms against 75.71 ms during heavy simulator activity. With both simulators off, ratios were 1.066, 1.060 and 1.076, corresponding to 3.96, 2.52 and 4.86 ms against 3.71, 2.37 and 4.52 ms. Each run included 30 cold starts and 1,000 interleaved warm pairs. The latter three median cold loads were 1.98, 2.14 and 2.49 seconds. All six ratios met the unchanged warm target. Cold load, memory, energy, stalls and sustained typing require separate investigation.

Running the corrected editor with each of the two sequence faces independently gave identical aggregate results. On Fadel, 94,174 written endings were correct, 20,077 final kasras were correct and 5,451 were excess. The change gained five correct endings and twelve true kasras but introduced eight extra false kasras. WikiNews had 1,370 ending errors, 2,750 correct kasras and 533 excess. Retain those counts as a comparison for further calibration. Never combine these development strata into one score.

A private comparison refitted the selector with the indexed prior on 83,388 eligible validation tokens after overlap filtering, yielding 381 keys. It reached 94,346 correct Fadel endings, 5,288 excess and 20,015 correct kasras. The news results were 1,339 ending errors, 530 excess and 2,749 correct kasras. Relative to the earlier local editor this lost 50 correct Fadel kasras. Keep that alternative out of the bundle. The earlier ordered-key correction and the independent contextual pin do not depend on this refit.

A separate full editor replay exposed changes to 32 of 6,236 verbatim verse inputs, including 2:1, 2:134 and 2:141. The concordance had correctly withheld automatic protection on short or competing text. The editor then added predicted marks to the supplied reading. Keep an isolated byte-exact match literal even if several references share its wording. This does not assign a unique source, complete partial text, cover surrounding commentary or override an explicit user choice. The expanded Swift check now exercises the actual editor as well as the source index.

On both local editor configurations, all 6,236 verbatim inputs were preserved byte for byte. The editor restored the 5,381 eligible unmarked inputs exactly in both runs. The two corpus reports were unchanged after the preservation fix. All four enhanced Swift paths retained 28/28 target decisions. The public fallback still has its original 15 known misses in the strict diagnostic.

The indexed simulator build passed 27 analysis, workshop and witness tests plus four Arabic and English UI tests on each of iPad (A16) and iPhone Air, iOS 27.2. The package verifier checked the simulator archive after extraction and verified that the keyboard has no enhanced face or Full Access. The local Mac package passed signature verification, the model comparison and its worker export with outbound traffic denied. The focused Python run passed 94 tests, with a further 13 bundle and archive checks. All three packages remain private evaluation builds.

The warm shaping regression is resolved for the measured host. Keep PERF pending until the other resource checks are complete. END remains failed, nine gates remain blocked and eleven are pending. No gate was waived. Unreviewed diagnostic results and CI do not establish release qualification.

### General linguistic judgment

The owner clarified the quality target on 30 December 2026. Evaluate linguistic awareness across unfamiliar writing, including meaning, morphology, syntax and competing interpretations. No author-specific text collection was requested.

The previous local candidate read the same spelling as knowledge in both raising a flag and spreading knowledge. It also selected the same construction for a question and an exclamation. Preserve those contrasts, the typed active/passive distinction, the carrier before a pronoun and the distinction between a genuine quotation and an analogy. The [replay guide](../qa/offline/linguistic-replay.md) gives the protocols and source boundaries.

- Added local scope and agreement analysis, conditional and relative clauses, marked word order, counted nouns, grammatical signs, semantic families and bilingual explanations. Review now distinguishes the sign-bearing letter from the last printed letter and explains alternatives by sense where the stem supports a unique gloss.
- The app can point to a related source as an example without treating the user's wording as a quotation. Added twelve loci in the existing unmodified numbered text and an example from al-Mubarrad. Text and commentary locators remain separate. The index now has 25 annotated examples. Independent scholarly review is pending.
- The compact editor model reads both sides of the word. A separate keyboard experiment masks all future words and scores only the last composition. The optional local syntax provider can suggest a grammatical state using evidence independent of the editor's vowels. It reports a role only with additional local support.
- The first selector experiment shared a hash condition with the secondary reservation. Every secondary example consequently fell into validation. Discarded that policy, separated the hash domains and added a test that requires both training and validation representation.
- The first activated candidate made the subject or object genitive in eleven transitive contrasts despite a correct parsed role. A marked predicate now constrains its subject and object together. An early keyboard candidate also lost first-person suffixes and accusatives. The next pass preserves evidence from verb inflection and governed objects. No expected marks were changed.
- The indexed sequence compiler learned no new label IDs. An overlay adds 680 bounded sense readings, preserves the existing 1,430 reference guards and respects adjacent typed stems. The new Kitab proof passed 198 Arabic and eight native checks in each format, both sets of 6,236 verse comparisons and all 28 ending decisions. Warm p95 ratios across three paired trials were 1.171, 1.025 and 1.095. Core Text round trips passed for Kitab, Amiri Regular and Bold and variable Noto Naskh. The packaged Mac worker passed its export with outbound networking denied.

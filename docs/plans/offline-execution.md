# Offline Arabic implementation record

## 2026-12-30

**Scope.** Execute the full plan on iPhone and iPad simulators and emulators only, as directed by the owner. Use the installed iOS 27.2 runtime. Physical devices and installation on a user's phone are outside this run. Keep all 21 functional gates, evaluation safeguards and offline requirements. Mark host-specific checks unavailable where an emulator cannot supply evidence.

**Starting point.** main d1b6aee. The original Kitab face and integrity checks remain in place. The accepted baseline is the checked-in 28-target diagnostic. No sealed human-annotated corpus, licensed Traditional Arabic files or device-independent rendering results were provided at start.

**Plan challenge.** Keep the pinned validator separate from component-level locks. Pass marked preceding words and validate their bases. Track carrier separately from suffix. Require original source locators, exact edition matching and safe degraded states. Verify compatible output against each face before publishing. Exercise editor input above 4,096 UTF-16 units, revision barriers, resource membership, contaminated splits and fallback behavior independently.

**Work in progress.** The coordinator owns integration, input preservation, app review, resource membership, training, packaging and evidence. Separate worktrees cover the grammar, keyboard, concordance, scorer, quality tools, contextual lookups, Apple workshop and desktop converter. Input splits are prepared locally from the pinned Fadel and QCRI sources with test/validation exclusions. Keep all raw training data off Git. Verify the Tanzil edition against the trainer hash. Next integrate each lane, measure its actual outputs and record gaps before release.

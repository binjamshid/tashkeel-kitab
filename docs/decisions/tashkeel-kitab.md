# Tashkeel Keyboard decisions

## 2026-12

| Date | Topic | Decision | By | State | Source |
| --- | --- | --- | --- | --- | --- |
| 2026-12-26 | Keyboard product | Convert the Tashkeel Kitab fork into an iOS keyboard for use across apps. | owner | in force | docs/archive/plans/ios-keyboard.md:7 |
| 2026-12-26 | Interaction | Match the default Apple Arabic keyboard as closely as the extension APIs permit. | owner | in force | docs/archive/plans/ios-keyboard.md:9 |
| 2026-12-26 | Privacy and output | Convert predictions to Unicode on the device with the unchanged font and keep Full Access disabled. | agent | in force | README.md:3 |
| 2026-12-26 | Word entry | Start with Direct typing and keep a Full or Internal preview local until the user accepts it. | agent | in force | README.md:9 |
| 2026-12-26 | Final word | Require a distinct confirmation before submission so a pending word cannot accidentally send a message. | agent | in force | README.md:11 |
| 2026-12-26 | Tablet layout | Use a five-row grid with upper characters on full-size iPad and compact rows when floating. | agent | in force | README.md:13 |
| 2026-12-26 | Keyboard identity | Use the ar.binjamshid.TashkeelKitab identifier family and check the preferred language list before changing the prefix. | agent | superseded → 2026-12-26 Keyboard removal | docs/archive/plans/ios-keyboard-execution.md:45 |
| 2026-12-26 | Keyboard removal | Use binjamshid.TashkeelKitab with Arabic declared in the extension and compare preferred languages before enabling, while typing and after removal. | agent | in force | ios/README.md:5 |
| 2026-12-27 | Listing | Use تشكيل - Tashkeel Keyboard as the Arabic store name. | owner | in force | docs/app-store/release.md:3 |
| 2026-12-27 | Distribution | Keep the app free in every available country and region and release to all users automatically after approval. | owner | in force | docs/app-store/release.md:5 |
| 2026-12-27 | Internal testing | Distribute future Xcode builds automatically to the Tashkeel Internal group. | owner | in force | docs/app-store/release.md:7 |
| 2026-12-27 | Publication | Publish bilingual help and privacy documents on both the project repository and binjamshid.com. | owner | in force | docs/app-store/release.md:9 |
| 2026-12-29 | Standalone Arabic font | Use Traditional Arabic for the local desktop and web fonts and infer case endings from context while preserving explicit vowels. | both | in force | README.md:143 |
| 2026-12-29 | Contextual font verification | Compare each output against its original face shaping explicit vowels, including complete numbered verses, and report final kasra errors separately. | agent | in force | README.md:166 |
| 2026-12-30 | Offline operation | Provide all core functionality locally from first use, including models, reference material and font processing, without a service or Full Access. | owner | in force | docs/plans/offline-arabic.md:11 |
| 2026-12-30 | Word endings | Treat the last diacritic of every Arabic word as a required outcome with explicit tests for the written ending and its grammatical carrier. | owner | in force | docs/plans/offline-arabic.md:12 |
| 2026-12-30 | End-user fonts | Let end users process other fonts offline themselves, with explicit compatibility results and protection of the original file. | owner | in force | docs/plans/offline-arabic.md:13 |
| 2026-12-30 | Exceptions and شواهد | Distinguish edge cases and شواهد from ordinary prose in analysis and verification. | owner | in force | docs/plans/offline-arabic.md:14 |
| 2026-12-30 | Offline verification scope | Use simulators and emulators only for the offline plan’s iPhone and iPad gates, retaining the same functional checks and identifying unavailable host evidence. | owner | in force | docs/plans/offline-execution.md:5 |
| 2026-12-30 | Linguistic standard | Judge general Arabic linguistic awareness on new writing through meaning, syntax, morphology and ambiguity, with no author-specific corpus requirement. | owner | in force | docs/plans/offline-execution.md:104 |

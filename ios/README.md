# iOS integration

[Tashkeel.xcodeproj](Tashkeel.xcodeproj) has one shared app scheme. Its app embeds a single Arabic keyboard service. Both read the original [TTF](../dist/TashkeelKitab.ttf) directly from their own bundles. Neither registers it as a display font. [The engine](Shared/TashkeelEngine.swift) resolves Core Text glyph clusters and builds ordinary Unicode strings. [The editing session](Keyboard/Input/KeyboardInputSession.swift) keeps an optional word in memory until explicit acceptance. [The controller](Keyboard/KeyboardViewController.swift) is the only connection to the document proxy. No external API, signing entitlement or Full Access is needed for prediction.

The development identifier is `binjamshid.TashkeelKitab`, with the extension under `.Keyboard`. The extension declares Arabic with [PrimaryLanguage](https://developer.apple.com/library/archive/documentation/General/Reference/InfoPlistKeyReference/Articles/AppExtensionKeys.html). On the iOS 27.2 simulators a `com` prefix added a spurious language during activation, and an `ar` prefix caused a pre-existing Arabic language to disappear on removal. With the current identifier, the iPhone retained its original preferred languages through setup, typing and removal. Neither product writes language preferences.

## Offline bundles

The original TTF stays pinned as the fallback. The keyboard and app each contain a private copy of ArabicScorer.bin. Only the app contains the witness pack, numbered verse text and portable WorkshopRules.br. Regenerate rules with the pinned environment using `uv run scripts/export_workshop.py` and check determinism with `--check`. Verify the installed products with `uv run --no-project ios/Tools/verify_offline.py PATH_TO_SIMULATOR_APP`. Keep the iOS 17 minimum and Full Access disabled. Run AnalysisTests, ArabicGrammarTests, ArabicScorerTests, WitnessTests and FontWorkshopTests alongside affected input and layout selectors.

## Build and check

Use Xcode with an installed iOS simulator. Run the commands below from the repository root. Choose a destination that exists on your Mac. Do not use a shared simulator while someone else is testing it.

```sh
xcrun simctl list devices available
xcodebuild -project ios/Tashkeel.xcodeproj -scheme Tashkeel \
  -destination 'platform=iOS Simulator,name=iPhone Air' \
  -parallel-testing-enabled NO -only-testing:TashkeelTests/EngineTests \
  -only-testing:TashkeelTests/EngineGlyphTests \
  -only-testing:TashkeelTests/InputSessionTests test
uv run ios/Tools/generate_engine_fixtures.py --check
uv run ios/Tools/compare_core_text.py
```

The fixture command pins the tool versions and verifies output against the original HarfBuzz evaluator. The comparison command builds a temporary optimized macOS executable and checks the UTF-8 output for all one-, two- and three-letter combinations, 1,000 deterministic sequences, 225 word pairs and four length boundaries. It reports only counts and failing case numbers. Updating the font requires checking the embedded licence, byte count, checksum, glyph names, alignment and reference predictions together. Do not record a corpus accuracy result from these synthetic checks.

Use the same Xcode command with the applicable test selectors.

| Selector | What it exercises |
| --- | --- |
| `TashkeelTests/LayoutGeometryTests` | Key hit areas, popup bounds and size changes |
| `TashkeelTests/InputDirectionTests` | Cursor movement across Arabic, Latin and numerical text |
| `TashkeelTests/EngineLoaderTests` | Memory pressure and serialized loading of the original font |
| `TashkeelTests/LayoutPadKeysTests` | Five tablet rows, Shift, paired legends, Arabic marks, number layers and the stepped Return boundary |
| `TashkeelTests/LayoutActionTests` | Reachability, touch order, gestures and accessible activation |
| `TashkeelUITests/WriterUITests` | English and Arabic setup, licences and large text |
| `TashkeelUITests/KeyboardTypingUITests` | Cross-process typing in UIKit fields with the installed extension |

Before the last group, install the app and follow the setup steps in the [main guide](../README.md). Select Tashkeel on the device first. Missing extension access is a failed prerequisite. These cases use standard text fields in a Debug-only host. They do not overwrite the input view or bypass the system keyboard. An external submission can omit a pending word. Check the word before tapping an app's own Send button.

For a layout change, compare both keyboards on the same device, in the same orientation and field. Check the direction of Delete on the Arabic rows, the order of punctuation on the iPad number keys and both sides of the stepped Return key. The lower-left corner belongs to the neighboring character. The installed keyboard test taps both rows at the same horizontal position and verifies the host received a backslash followed by a newline. In floating mode Return becomes a single rectangle again.

## Inspect an unsigned device archive

```sh
xcodebuild -project ios/Tashkeel.xcodeproj -scheme Tashkeel \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$PWD/build/Tashkeel.xcarchive" CODE_SIGNING_ALLOWED=NO archive
uv run --no-project ios/Tools/test_verify_archive.py
uv run --no-project ios/Tools/verify_archive.py build/Tashkeel.xcarchive
```

An unsigned archive is suitable for local inspection. Signing, distribution, and choosing a publication version are separate steps. To inspect a signed build, pass `--signed --team TEAMID` and, for a different App ID prefix, `--app-id-prefix PREFIX`. Both products must have the expected team, identifier and keychain scope. The checker expects the development bundle identifiers and fails if the keyboard extension is missing, the font has changed, a localization is absent or additional access is requested.

## App Store release checks

Run the verifier with `--version 1.0.0 --build 2` in addition to `--signed --team TEAMID` for the submission archive. All three version records must match. The app and extension use only the system SHA-256 function to check the font’s integrity. Neither implements non-exempt encryption.

The app links to the [privacy policy](https://binjamshid.com/tashkeel/privacy.html) and [keyboard help](https://binjamshid.com/tashkeel/support.html) on user request. The extension has no browser links. The canonical [privacy](../docs/app-store/privacy.md) and [help](../docs/app-store/support.md) documents each contain both languages. Render a clean pair of standalone HTML files with `uv run --no-project python ios/Tools/render_store_pages.py OUTPUT` from the repository root. Use `--check OUTPUT` to verify a staged copy. The English links use the `#en` fragment.

## Assets and data

The [software notice](Resources/LICENSE.txt) is identical to [the upstream licence](../LICENSE). The [font notice](Resources/OFL.txt) uses the font’s embedded copyright and reserved names, followed by the [official SIL OFL 1.1 text](https://openfontlicense.org/documents/OFL.txt). The template downloaded for this fork has SHA-256 `1d361a8f8e8ce6e68457dcd93fb56e162e6baa3bbb7e7573a290d44399f6b57e`. To regenerate the original icon, run `xcrun swift ios/Tools/RenderIcon.swift`.

The editor accepts up to 262,144 UTF-16 units. It preserves word offsets while processing bounded windows, and the original font shaper remains capped at 4,096 UTF-16 units per call. The keyboard limits selection review to 512 units with visible boundaries. Its pending input is capped at 48 base letters and 144 units, with at most three compatible marks per letter. Longer words continue as typed. A selection above 512 units is never vocalized. Larger direct edits require a matching selection fingerprint. When a selection exceeds the 16 KiB verification bound, shorten the selection in the host before editing. The keyboard never reads the clipboard. Only the containing app's explicit Copy action writes to it.

## Verification history

See the [implementation and verification record](../docs/archive/plans/ios-keyboard-execution.md) for the tested revision, simulator coverage, reference accuracy and remaining device checks. The [archive index](../docs/archive/INDEX.md) links the original plan and both review records.

### Editor loading and interrupted work

The [writer](Shared/ArabicWriter.swift) loads the verified editor face or the pinned original, the scorer and the optional providers on its actor. The same reader supplies the Release editor timing workload. Corrupt optional weights leave the editor in its visible rules-only fallback. The [application regression](Tests/AnalysisTests.swift) compares each mode, word role, head, carrier, sign and uncertainty before and after releasing the reader. A second test constructs a temporary bundle with a damaged provider. No private weight is required in CI.

On the iPhone and iPad simulators run the two writer lifecycle UI tests in Debug. Only the simulator Debug host accepts the extra launch flag. The tests deliberately insert 3,200 identical synthetic sentences into the normal UIKit editor, switch the SwiftUI language, layout direction, appearance and text size while analysis is in progress, stop work and background the app. Both verify the original bytes after activation. They resume the task, replace its source with a different sentence, verify that the new preview wins, and paste the explicit copy into the unmodified Kitab sample face. They then relaunch and check for an empty draft. These tests exercise the app environment. They do not change the simulator's language settings or establish VoiceOver coverage.

The activation check includes waiting for accessibility and comparing all source bytes. A ten-second regression ceiling catches the previous delay of over twenty seconds. The result is distinct from first launch, cache warm-up and model inference.

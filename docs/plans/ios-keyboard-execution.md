# Tashkeel Keyboard execution record

26 December 2026 · Xcode 27.2 (27B52), Swift 6.4.2 in Swift 5 language mode, deployment target iOS 17.0. The installed simulator runtime was 27.2. All runtime observations below use synthetic text on simulators.

## Design and integration

The [implementation plan](ios-keyboard.md) was rewritten after [three independent design reviews](ios-keyboard-review.md). Four separately owned implementations covered text conversion, editing, the touch surface and the containing app. [Two implementation audits](ios-keyboard-audit.md) led to revisions 50f239d and 32f6044. The first generic arm64 archive passed inspection before simulator testing. The original compiler, evaluator, website, workflow and TTF remained unchanged from 813fc31.

| Milestone | Evidence |
| --- | --- |
| Initial integration, 5d836b5 | Checked the CGFont underlying each Core Text run and fixed an overly strict comparison between wrapper objects. Kept the original HarfBuzz vector alongside a separate manual-vowel example. The focused engine and editing run passed 48 cases. |
| Reproducible differential test, c357862 | The optimized native engine matched the upstream evaluator on 49,217 generated cases with no missing results. Run the comparison command in the iOS guide to repeat it. |
| First repair, 50f239d | A dedicated reproduction of stale Delete and a rolling context failed twice before the fix. All 62 focused cases including that reproduction passed after repair. |
| Second repair, 32f6044 | Two independent stale-selection regressions failed on the earlier revision. The repaired run passed 71 cases including the probes. Five archive-verifier tests passed. |
| Simulator fixes, 93c211e | Four failing keyboard control tests were traced to an unhosted UIKit environment and an incorrect grapheme prefix assertion. Exact scalar checks and a hosted window passed 23 layout and action tests. |
| Editor and phone layout, 5d0f5c4 | The editor received input but kept a stale empty preview. Tracking the actual first responder restored updates, dismissal and copy. A real password form used the system keyboard. A separate single-line field allowed confirmation without submission and a second deliberate Send action. |
| Disconnect, appearance and editing, 4d3c272 | A public Objective-C getter safely handles a temporarily missing document identifier. Removed an invalid read of an unset appearance override. Verified repeated dismissal and live light/dark transitions. UIKit can delete a haraka alone and asynchronously acknowledge a caret move. Regression tests failed on both cases before repair. The focused macOS run passed 72 cases. A 28-case iPhone run passed the real multi-position drag, emoji, deletion and native paste cases. |

## Simulator observations

- **iPhone Air.** The initial boot command reported a migration failure. The device subsequently reported Booted and ran the tests without an erase. Added Tashkeel through Settings, then selected it through the system switcher. Verified a separate extension process and output in ordinary text views and fields. The original input, preview and native Paste menu exposed different, inspectable strings. A selected word was replaced without changing the separators. A selection ending before an unselected vowel produced no candidate. The host could send only committed words. The keyboard did not request Full Access.
- **Phone reference.** Measured the standard Apple Arabic input source in the same field. At 420 × 912 points the portrait row pitch was 56 points and the keycap height was 45. The physical rows, bottom controls, Arabic digits, symbol pages, light and dark colors and manual-mark action follow the observed reference. The system owns the surrounding keyboard frame. The app uses a three-mode chooser and vowel previews in the suggestion area.
- **iPad Air 13-inch (M4).** The reference had five rows, a shorter number row, 68-point portrait and 88-point landscape letter pitches, Shift and upper legends. The tablet surface supports downward alternatives, Arabic and Latin input, Tab, Return, dismissal and orientation changes. The vowel controls use a dedicated row below the system editing toolbar. Floating mode uses the compact layout. Verified a single system globe when floating and a single extension globe when docked. The large keyboard entered a complete two-word phrase. An inferred final kasra was manually changed to a fatha and survived in both editor and preview.
- **English and Arabic.** The system listed “Tashkeel Keyboard — Tashkeel” and «لوحة التشكيل — تشكيل». A temporary change to the simulator language verified the actual Arabic extension labels, mirrored mode bar, upper key legends, preview, confirmation and Copy. The letter grid kept the same physical order. UI tests also exercised large text, both setup pages and access to the notices.
- **Performance.** One iPhone run measured a 9.147 ms font load, 0.138 ms warm median and 0.234 ms warm p95 on 120 short requests. A separate simulator sample during repeated typing measured a 36.7 MB peak physical footprint. These are development-host observations. Memory limits and latency must be checked separately on devices.

## Accuracy and limits

The native engine was also compared with the original evaluator on the plain text of 6,236 [public Imla’ei inputs](https://api.quran.com/api/v4/quran/verses/imlaei). The input response had SHA-256 `21faa1665da65908763433b4abe2d7f42db21983e7070f0b46ea6f9e3e65823d`. All 6,236 complete-passage outputs matched HarfBuzz byte for byte. Against the separate source’s normalized vocalization, 2,301 complete verses matched. Editorial marks differ, particularly sukun and shadda. The original training reference is absent. This is conversion evidence only. Live predictions have less context and require proofreading. The keyboard is not an authoritative edition.

The keyboard cannot intercept another app's own Send action or operate where iOS refuses third-party keyboards. Unconfirmed words can be lost on external dismissal. Apple’s private language model, proprietary gestures and exact system materials are outside the public extension interface. The local emoji panel is a subset. The product does not emulate a microphone.

On iPadOS 27.2 Simulator, switching Apple's own **Arabic** floating keyboard to Full terminated the test host twice. Repeating that exact transition in Apple's Settings search terminated Settings with the same first 13 exception frames in UIKit and TextInputUI. Apple's English keyboard returned to full width successfully, after which Tashkeel worked again. Retest this system transition on hardware. The extension itself survived the later floating, docked, language and field changes.

The checked archive is unsigned. There is no TestFlight, App Store, device, physical VoiceOver or iOS 17 runtime certification. The hosted workflow covers the existing website. The iOS checks described here are local.

## Tablet rerun

The real tablet initially showed a second globe in the floating frame. The first correction hid the switcher even on a narrow surface whose host explicitly requested it. Handling the floating presentation in the controller restored both cases. After dismissal, iPadOS may keep the software keyboard minimized while a field is focused. The UI checks reproduce the normal second tap when the view is positioned below the screen and still require tappable controls.

The repaired iPad run passed 37 targeted cases with zero failures or skips. These comprised 32 layout, control and key-model cases and five installed-extension scenarios covering direct input, digits, manual marks, a live word, the one-off literal form, flick-down, Shift, Latin input, internal marks, the actual iOS Paste menu and continuous cursor movement.


## Identifier and cross-app input

Isolated builds changed only the identifier prefix. With `com`, enabling the keyboard added a third preferred language, `com-OM`. Removing the entry restored the previous list. With `ar`, activation and typing left that list intact, but removing the keyboard on iPadOS also removed Arabic from Preferred Languages. The stock Arabic keyboard remained available. Restoring English then Arabic in Language & Region restarted the simulator’s test controller. Separate checks confirmed both lists were restored.

With `binjamshid.TashkeelKitab`, the iPhone switcher still identified the keyboard as Arabic. The extension entered كَتَبَ in a different host with the previous identifier. The original English and Arabic language list stayed byte-identical through activation, cross-app typing and removal. The four original keyboard entries were also identical after removal. All targets and the archive verifier use this identifier family. Neither the keyboard nor its containing app changes system language preferences.

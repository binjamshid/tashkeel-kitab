# iOS keyboard implementation audit and repair record

## First review · 5d836b5

This audit inspected the integrated sources before the first archive. The engineering sequence below follows its priorities. The underlying font, compiler and website are unchanged. A separate validation tool was added at c357862.

| Order | Observed risk | Repair and required evidence |
| --- | --- | --- |
| 1 | A held Delete could adopt an unexpected selection during a synchronous callback. | Reconcile the expected edit and delegate activity. Invalidate queued input on a surprising selection or movement. Test a same-field selection, a different field and a normal repeat. |
| 2 | A second finger could activate a covered key under an enlarged preview. | Give review exclusive input ownership. Cancel the remaining holds, timers and queued work. Test dismissal and attempts to activate covered keys. |
| 3 | Space drag could move a cursor after an unobserved insertion. | Separate an attempted insertion from a confirmed one. Do not move or retry after an ambiguous reply. Exercise delayed, ignored and confirmed writes. |
| 4 | A host exposing only a rolling suffix could invalidate rapid keystrokes. | Validate the insertion against a matching suffix with adequate overlap. Test small and longer windows and manually marked text. |
| 5 | A prediction arriving between pressing and releasing Space could change the word being accepted. | Bind acceptance to the displayed word and its edit history. Test cold and warm transitions plus overlapping printable edits. |
| 6 | A lifted touch identifier could be reused before its queue position drains. | Give each touch a distinct sequence and test reuse while an older key is held. |
| 7 | Scalar-only selection checks could split protected characters. | Check both edges in reconstructed bounded grapheme context. Test CRLF, paired regional indicators and combining sequences. |
| 8 | Long previews clipped, fallback status was hidden, repeated errors were suppressed and cursor direction was fixed. | Add navigable review, persistent fallback status, repeatable feedback and contextual writing direction. Test both directions, large text and interruption. |
| 9 | Archive checks omitted signing state, entitlements and symbol identity. | Check both executable signatures and entitlements, compare binary and dSYM UUIDs and verify bundle contents. |
| 10 | UI scenarios missed selection, independent Send, preview edits and explicit Copy. | Extend the native field host and UI cases. Run the installed extension and app after archiving. |

The audit requested a second independent inspection after repairs. Runtime findings and measurements belong to the execution record.

### First repair checkpoint

- A same-document selection during Delete and a three-letter rolling context both failed on the original implementation in a dedicated reproduction. The identical two assertions passed after repair. The focused macOS run passed 62 cases including this extra reproduction. The checked-in suite includes the separate callback, gesture, grapheme and rolling-window tests.
- The session now requires an observed insertion before a scrub advances. Delegate notifications during writes are reconciled against the expected change. The candidate visible when a delimiter is pressed is saved separately from the revision of later local edits.
- Review blocks other input while visible, offers scrolling, Close and accessibility actions, and clears pending touches on entry. Sequence numbers separate reused touch identities. The controller uses local writing direction and forwards repeated feedback. Runtime checks remain necessary.
- Four archive-verifier regressions passed, including wrong UUIDs and unknown signature states. The app, extension, tests and UI test sources type-checked for arm64 iOS 17 with the iOS 27.2 SDK. The native UI tests now include host submission, selection and editing after Copy.

## Second review · 50f239d

A fresh review confirmed the original held-Delete, rolling-context, revision, gesture-reuse, review-overlay, grapheme and unobserved-write reproductions were addressed. It identified additional interactions between components. The following fixes precede the first archive.

| Finding | Response | Verification |
| --- | --- | --- |
| Direction changes cancelled other taps. | Preserve the print queue and use the direction from the start of the scrub. | Test both release orders with synchronous rerender, Arabic after English, digits after Arabic and pending composition. |
| A second finger could slide beneath an alternate popup. | Keep only the owning contact and clear competing timers and queued actions. Block globe dispatch under the overlay. | Test popup coverage at the delete key, existing holds, simultaneous touches and cancellation. |
| Capture could turn an intended local undo into a deletion of selected host text. | Mark capture-time cancellation on the token, rerender the new generation and refuse stale actions. Allow fresh printable input if the key still matches. | Reproduced against the previous version. The identical probe passed after repair. |
| All selections beyond 512 units appeared identical. | Keep a bounded, ephemeral fingerprint for larger selections. Reject unverifiable replacements above 16 KiB. | Reproduced a changed 513-character selection. Check changed prefixes, suffixes, middle, and unchanged ranges. |
| A refreshed prediction disabled an active cursor scrub. | Validate the captured edit identity in the session. Use the visual direction from touch-down. | Cover refresh with and without a real edit. |
| Memory warnings could create concurrent font initializers. | Keep one initializer alive until its underlying work finishes. Discard invalidated results and reload on demand. | An injected suspended initializer observed one maximum concurrent load. |
| Signed checks accepted mismatched teams or extra keychain groups. | Verify the expected team and prefix, exact product identity and private keychain group. | Five verifier tests passed. Signed checks use fixtures. No signing credentials are used. |
| Setup names and restricted-field feedback were unclear. | Distinguish adding the containing app from switching to the keyboard. Announce field restrictions separately from missing context, once per transition. | Check English and Arabic catalogues and verify the rendered labels on simulator. |

The second focused macOS run passed 71 cases, including two extra independent reproductions against the prior revision. Those reproductions failed before the repair. UIKit layout and gesture cases require the simulator. The native keyboard cannot intercept another app's own submit action or establish that an unobservable edit occurred.

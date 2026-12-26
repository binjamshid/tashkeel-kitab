# Keyboard design review record

The starting point is the upstream v2 font at `813fc31dd3132eabd23ce709f4faeb1aaab9ff11`. The reviews below concern the design. Code audits, device evidence and benchmark results are separate gates.

## First pass · Editing and text fidelity

The first proposal used a marked word but did not specify who owned that text at each point. The review found that a document identifier and surrounding characters do not expose the marked range. It also asked for explicit commit ordering, protection of manual marks, a defined context window, proof of ligature handling, measurement on a stock keyboard, notice membership and minimum-runtime evidence.

Draft 2 specified exact UTF-8 comparisons rather than Swift canonical equality, raw marked input, a state transition table, protected graphemes, a 4,096-unit passage cap, separate predictions and preservation fixtures, named interruption tests, timing and layout checks. It kept the marked-span approach for another challenge. The real hosting check was placed immediately after the initial archive to respect the required test order.

## Second pass · Replaying text

An immediately committing host could echo a first letter accurately while losing the marked span. Replacing it with a growing word would duplicate characters. A second write after a focus change could reach another document. The reviewer also identified split selection boundaries, manual removals reappearing, confusion between one raw name and direct mode, stale predictions on fast acceptance, and preceding context that already contains vowels.

Draft 3 removed marked-text calls and recovery deletes. Direct typing uses native per-key insertion. In the two opt-in modes the entire provisional word stays visible on the keyboard. Accepting it is a single insertion, including ordinary punctuation or a space. A separate Return action needs renewed validation. Revisions, external transitions and document identity fence every write. Bare overrides, byte-exact edges, distinct mode actions and a literal fallback when a prediction is unavailable have independent regression cases.

## Review trace

Each pass read the complete revised plan in a fresh review context. No product source was written between the planning passes.

## Third pass · Confirmation, boundaries and real interaction

The third review accepted local composition subject to four changes. An unconfirmed final word can be absent when the user submits from the host. Automatic Return enablement can leave the first word stranded. Delayed touches can reach a different field. Empty and nil proxy context need separate treatment.

The implementation revision makes the pending checkmark explicit and active even in an empty field. It requires a fresh action to submit. It specifies cancellation by document generation, an edge decision table, conservative fallback and tests for a host's Send button. It separates proxy attempts from successful host observations, adds overflow handling for a manual mark and elongation, records a stock typing script, and protects source text and Copy against late results. Internal output is evaluated at the final base, which the upstream no-case metric omits. The unavoidable tradeoff is that an external dismissal can discard a still-unconfirmed word. Direct mode remains the initial state.

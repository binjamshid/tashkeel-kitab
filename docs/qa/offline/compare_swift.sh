#!/bin/sh
# Only synthetic inputs from the versioned fixture, never the user's text.
set -eu
cd "$(dirname "$0")/../../.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/kitab-endings.XXXXXXXX")
trap 'rm -f "$scratch/check.swift" "$scratch/outputs.json"; rmdir "$scratch"' EXIT
cat ios/Shared/EngineGlyph.swift ios/Shared/TashkeelEngine.swift > "$scratch/check.swift"
cat >> "$scratch/check.swift" <<'SWIFT'

let engine = TashkeelEngine(fontURL: URL(fileURLWithPath: "dist/TashkeelKitab.ttf"))!
let tsv = try String(contentsOfFile: "docs/qa/offline/endings.tsv", encoding: .utf8)
var outputs = [String: String]()
for line in tsv.split(separator: "\n").dropFirst() {
    let input = String(line.split(separator: "\t")[1])
    guard let result = engine.forms(for: input) else { fatalError("Missing result") }
    outputs[input] = result.full
}
precondition(outputs.count == 21)
FileHandle.standardOutput.write(try JSONEncoder().encode(outputs))
SWIFT
swift "$scratch/check.swift" > "$scratch/outputs.json"
uv run --offline --no-project --python 3.12 python -B docs/qa/offline/endings.py --outputs "$scratch/outputs.json" "$@"

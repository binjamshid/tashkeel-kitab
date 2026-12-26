import Foundation

/// Reads synthetic UTF-8 pairs on standard input. No submitted text is printed.
@main
enum ComparePredictions {
    static func main() {
        guard CommandLine.arguments.count == 2,
              let engine = TashkeelEngine(fontURL: URL(fileURLWithPath: CommandLine.arguments[1])) else {
            fatalError("Missing or incorrect TTF")
        }
        var seen = 0
        var mismatches = 0
        var unavailable = 0
        while let row = readLine() {
            autoreleasepool {
                seen += 1
                let parts = row.split(separator: "\t", omittingEmptySubsequences: false)
                precondition(parts.count == 2, "Malformed test input")
                guard let forms = engine.forms(for: String(parts[0])) else {
                    unavailable += 1
                    if unavailable <= 5 { print("No result for case \(seen)") }
                    return
                }
                if !forms.full.utf8.elementsEqual(parts[1].utf8) {
                    mismatches += 1
                    if mismatches <= 5 { print("Different prediction for case \(seen)") }
                }
            }
        }
        print("Compared \(seen) cases, \(mismatches) different, \(unavailable) unavailable.")
        if seen == 0 || mismatches != 0 || unavailable != 0 { exit(1) }
    }
}

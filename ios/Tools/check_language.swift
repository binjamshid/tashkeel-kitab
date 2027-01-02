import Foundation
import XCTest

/// Run the same XCTest methods as the app's language target on a Mac,
/// including negative tests. No simulator, private input or external model.
@main
struct CheckLanguage {
    static func main() {
        let suites: [(XCTestCase.Type, Int)] = [
            (ArabicGrammarTests.self, 25), (InflectionTests.self, 8), (SenseTests.self, 7),
            (NumberGrammarTests.self, 7), (ConstructionTests.self, 36), (ProsodyTests.self, 5), (JudgmentTests.self, 18),
            (SentenceTests.self, 8), (SyntaxTests.self, 12), (AnalysisTests.self, 25), (WitnessTests.self, 24),
            (FontWorkshopTests.self, 6), (InputSessionTests.self, 66)
        ]
        let tests = XCTestSuite(name: "Arabic language checks")
        var expected = 0
        for (group, count) in suites {
            let suite = group.defaultTestSuite
            guard suite.testCaseCount == count else {
                print("Unexpected test count in \(group), expected \(count) and found \(suite.testCaseCount)")
                exit(1)
            }
            tests.addTest(suite)
            expected += count
        }
        tests.run()
        guard let run = tests.testRun, run.executionCount == expected, run.skipCount == 0,
              run.failureCount == 0, run.unexpectedExceptionCount == 0 else { exit(1) }
        print("Verified \(expected) language tests with no skips.")
    }
}

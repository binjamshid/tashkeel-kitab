import XCTest
import Foundation

final class InputDirectionTests: XCTestCase {
    func testDirectionFollowsTheRunAtTheInsertionPoint() {
        XCTAssertTrue(CursorDirection.isRTL(before: "كتب", after: nil))
        XCTAssertFalse(CursorDirection.isRTL(before: "كتب Swift", after: ""))
        XCTAssertTrue(CursorDirection.isRTL(before: "Swift كَتَبَ ", after: nil))
        XCTAssertFalse(CursorDirection.isRTL(before: "كتب 123", after: nil))
        XCTAssertTrue(CursorDirection.isRTL(before: nil, after: "  العربية"))
        XCTAssertFalse(CursorDirection.isRTL(before: "\n", after: "English"))
        XCTAssertTrue(CursorDirection.isRTL(before: "English\n", after: nil))
        XCTAssertFalse(CursorDirection.isRTL(before: nil, after: nil, defaultRTL: false))
    }
}

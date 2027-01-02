import XCTest

final class EngineLoaderTests: XCTestCase {
    @MainActor
    func testMemoryWarningDiscardsStaleResultWithoutConcurrentReloads() async throws {
        let engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
        let started = expectation(description: "initial load began")
        let ready = expectation(description: "replacement is usable")
        var attempts = 0
        var concurrent = 0
        var maxConcurrent = 0
        var suspended: CheckedContinuation<Void, Never>?
        let loader = KeyboardEngineLoader {
            concurrent += 1
            maxConcurrent = max(maxConcurrent, concurrent)
            attempts += 1
            defer { concurrent -= 1 }
            if attempts == 1 {
                await withCheckedContinuation { continuation in
                    suspended = continuation
                    started.fulfill()
                }
                return nil
            }
            return engine
        }
        loader.onReady = { ready.fulfill() }
        loader.prepare()
        await fulfillment(of: [started], timeout: 4)
        loader.discard()
        loader.prepare()
        loader.prepare()
        await Task.yield()
        XCTAssertEqual(attempts, 1)
        XCTAssertNil(loader.engine)
        try XCTUnwrap(suspended).resume()
        await fulfillment(of: [ready], timeout: 4)
        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(maxConcurrent, 1)
        XCTAssertNotNil(loader.engine)
        XCTAssertTrue(loader.hasReducedSuggestions)
        loader.prepare()
        XCTAssertEqual(attempts, 2)
        loader.discard()
        XCTAssertNil(loader.engine)
        XCTAssertFalse(loader.hasReducedSuggestions)
        XCTAssertNil(loader.predictor)
    }
}

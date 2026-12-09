import XCTest

final class FormatterLifecycleTests: XCTestCase {
    func testTransformLaedtBeiBedarf() async throws {
        let stub = StubTextEngine(answers: ["Neu"], readyAfterPrepare: true)
        let f = Formatter(makeEngine: { stub })
        let out = try await f.transform("Alt", instruction: "x")
        XCTAssertEqual(out, "Neu")
        let n = await stub.prepareCount; XCTAssertEqual(n, 1)
    }
    func testZuLangerTextLaedtKeinModell() async {
        let stub = StubTextEngine(answers: ["x"], readyAfterPrepare: true)
        let f = Formatter(makeEngine: { stub })
        do {
            _ = try await f.transform(String(repeating: "a", count: TransformPrompt.maxLength + 1), instruction: "x")
            XCTFail("hätte werfen müssen")
        } catch {
            XCTAssertEqual(error as? TransformError, .tooLong)
        }
        let n = await stub.prepareCount; XCTAssertEqual(n, 0)
    }
    func testZweiGleichzeitigeAufrufeLadenEinmal() async throws {
        let stub = StubTextEngine(answers: ["A", "B"], readyAfterPrepare: true, delay: .milliseconds(50))
        let f = Formatter(makeEngine: { stub })
        async let a = f.transform("x", instruction: "i"); async let b = f.transform("y", instruction: "i")
        _ = try await (a, b)
        let n = await stub.prepareCount; XCTAssertEqual(n, 1)
    }
    func testEntlaedtNachLeerlauf() async throws {
        let stub = StubTextEngine(answers: ["Neu"], readyAfterPrepare: true)
        let f = Formatter(config: .init(idleUnloadSeconds: 0.05), makeEngine: { stub })
        _ = try await f.transform("Alt", instruction: "x")
        try await Task.sleep(for: .milliseconds(200))
        let u = await stub.unloadCount; XCTAssertEqual(u, 1)
    }
    func testBleibtGeladenWennAufbereitungAn() async throws {
        let stub = StubTextEngine(answers: ["Neu"], readyAfterPrepare: true)
        let f = Formatter(config: .init(idleUnloadSeconds: 0.05), makeEngine: { stub })
        await f.setKeepLoaded(true)
        _ = try await f.transform("Alt", instruction: "x")
        try await Task.sleep(for: .milliseconds(200))
        let u = await stub.unloadCount; XCTAssertEqual(u, 0)
    }
    func testReloadWirdNichtSofortWiederEntladen() async throws {
        let stub = StubTextEngine(answers: ["Neu"], readyAfterPrepare: true,
                                  prepareDelay: .milliseconds(150))
        let f = Formatter(config: .init(idleUnloadSeconds: 0.05), makeEngine: { stub })
        _ = try await f.transform("Alt", instruction: "x")   // Timer läuft an
        await f.reload()
        let ready = await f.isReady; XCTAssertTrue(ready)
        let u = await stub.unloadCount; XCTAssertEqual(u, 0)
    }
}

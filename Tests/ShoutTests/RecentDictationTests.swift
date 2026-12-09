import XCTest

final class RecentDictationTests: XCTestCase {
    private let r = RecentDictation(text: "Hallo Welt", bundleID: "com.a", insertedAt: 100)
    func testGiltInnerhalbVon60s() { XCTAssertTrue(r.isValid(now: 159, frontBundleID: "com.a")) }
    func testAbgelaufen() { XCTAssertFalse(r.isValid(now: 161, frontBundleID: "com.a")) }
    func testAndereApp() { XCTAssertFalse(r.isValid(now: 110, frontBundleID: "com.b")) }
    func testNachTippenUngueltig() { var x = r; x.invalidate(); XCTAssertFalse(x.isValid(now: 101, frontBundleID: "com.a")) }
    func testSchritteZaehlenZeichen() {
        XCTAssertEqual(RecentDictation(text: "a\nb 👍🏽", bundleID: nil, insertedAt: 0).leftSteps, 5)
    }
    func testBereichVorDemCursor() {
        XCTAssertEqual(RecentDictation.rangeBeforeCursor(value: "Vorher Hallo Welt", cursor: 17, text: "Hallo Welt"),
                       NSRange(location: 7, length: 10))
    }
    func testBereichMitEmojiInUTF16() {
        XCTAssertEqual(RecentDictation.rangeBeforeCursor(value: "👍 Hi", cursor: 5, text: "Hi"), NSRange(location: 3, length: 2))
    }
    func testKeinTrefferWennTextNichtVorDemCursorSteht() {
        XCTAssertNil(RecentDictation.rangeBeforeCursor(value: "Hallo Welt!", cursor: 11, text: "Hallo Welt"))
    }
}

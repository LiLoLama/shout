import XCTest

final class DictationTargetRewriteTests: XCTestCase {
    func testMarkierungMitCWirdAnweisung() {
        XCTAssertEqual(DictationTarget.forDictationKey(panelIsKey: false, activeNote: nil, frontBundleID: "com.a",
                                                       selection: "Text", selectionDictation: true),
                       .rewrite(source: .selection(text: "Text", editable: true), bundleID: "com.a"))
    }
    func testOhneCBleibtEsEinDiktat() {
        XCTAssertEqual(DictationTarget.forDictationKey(panelIsKey: false, activeNote: nil, frontBundleID: "com.a",
                                                       selection: "Text", selectionDictation: false),
                       .frontApp(bundleID: "com.a"))
    }
    func testLeereMarkierungIstKeine() {
        XCTAssertEqual(DictationTarget.forDictationKey(panelIsKey: false, activeNote: nil, frontBundleID: "com.a",
                                                       selection: "  \n", selectionDictation: true),
                       .frontApp(bundleID: "com.a"))
    }
    func testNotizPanelGehtVor() {
        let id = UUID()
        XCTAssertEqual(DictationTarget.forDictationKey(panelIsKey: true, activeNote: id, frontBundleID: "com.a",
                                                       selection: "Text", selectionDictation: true),
                       .scratchpad(noteID: id))
    }
    func testRewriteIstAnweisung() {
        XCTAssertTrue(DictationTarget.rewrite(source: .recentDictation(text: "x"), bundleID: nil).isInstruction)
    }
    func testRewriteHatKeinenFormatterTon() {
        let t = DictationTarget.rewrite(source: .recentDictation(text: "x"), bundleID: "com.a")
        XCTAssertNil(t.formatterBundleID)
        XCTAssertFalse(t.isFrontApp)
    }
}

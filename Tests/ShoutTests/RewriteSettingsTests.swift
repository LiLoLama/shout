import XCTest

@MainActor final class RewriteSettingsTests: XCTestCase {
    private func frisch() -> UserDefaults { let d = UserDefaults(suiteName: UUID().uuidString)!; return d }
    func testAllesStandardmaessigAn() {
        let s = RewriteSettings(defaults: frisch())
        XCTAssertTrue(s.keyActive); XCTAssertTrue(s.pillButtonActive); XCTAssertTrue(s.selectionDictationActive)
    }
    func testHauptschalterSchaltetAlleWegeAus() {
        let s = RewriteSettings(defaults: frisch()); s.isEnabled = false
        XCTAssertFalse(s.keyActive); XCTAssertFalse(s.pillButtonActive); XCTAssertFalse(s.selectionDictationActive)
    }
    func testWerteBleibenGespeichert() {
        let d = frisch(); RewriteSettings(defaults: d).pillButton = false
        XCTAssertFalse(RewriteSettings(defaults: d).pillButtonActive)
    }
    func testUmformenTasteHatVorgabe() {
        XCTAssertEqual(ScratchpadSettings(defaults: frisch()).combo(for: .rewrite), .rewriteDefault)
    }
    func testUmformenTasteKollidiertMitNotizTaste() {
        let s = ScratchpadSettings(defaults: frisch())
        XCTAssertNotNil(s.rejection(for: .scratchpadDefault, role: .rewrite, dictationKey: (0, 0, true)))
    }
}

import XCTest

@MainActor final class RewriteMenuTests: XCTestCase {
    private func eigene(_ n: Int) -> [NoteTransform] { (0..<n).map { NoteTransform(id: UUID(), name: "E\($0)", prompt: "P\($0)") } }
    func testEingebauteZuerstMitZahlen() {
        let items = RewriteMenu.items(custom: [], lastInstruction: nil)
        XCTAssertEqual(items.map(\.digit), [1, 2, 3, 4, 5])
        XCTAssertEqual(items.first?.kind, .builtin(.cleanUp))
    }
    func testAbDemZehntenKeineZahl() {
        let items = RewriteMenu.items(custom: eigene(6), lastInstruction: nil)
        XCTAssertEqual(items.count, 11)
        XCTAssertEqual(items[8].digit, 9); XCTAssertNil(items[9].digit); XCTAssertNil(items[10].digit)
    }
    func testLetzteAnweisungAmEndeOhneZahl() {
        let items = RewriteMenu.items(custom: [], lastInstruction: "freundlicher")
        XCTAssertEqual(items.last?.kind, .lastInstruction)
        XCTAssertEqual(items.last?.instruction, "freundlicher"); XCTAssertNil(items.last?.digit)
    }
    func testZifferFindetEintrag() {
        let items = RewriteMenu.items(custom: eigene(1), lastInstruction: nil)
        XCTAssertEqual(RewriteMenu.item(forDigit: 6, in: items)?.title, "E0")
        XCTAssertNil(RewriteMenu.item(forDigit: 7, in: items))
    }
}

import XCTest

final class LiveWordsTests: XCTestCase {

    private func woerter(_ texte: String...) -> [LiveWord] {
        texte.map { LiveWord(id: UUID(), text: $0) }
    }

    // MARK: - Letzte Wörter

    func testLetzteDreiWoerterMitSatzzeichen() {
        XCTAssertEqual(LiveWords.last(of: "Ich glaube, das klappt heute."), ["das", "klappt", "heute."])
    }

    func testWenigerWoerterAlsPlatz() {
        XCTAssertEqual(LiveWords.last(of: "  Hallo   Welt \n"), ["Hallo", "Welt"])
    }

    func testLeererTextGibtKeineWoerter() {
        XCTAssertEqual(LiveWords.last(of: " \n "), [])
    }

    // MARK: - Zuordnung

    func testErstesErgebnisBekommtNeueWoerter() {
        let neu = LiveWords.merge([], with: ["Hallo", "Welt"])
        XCTAssertEqual(neu.map(\.text), ["Hallo", "Welt"])
    }

    func testNeuesWortSchiebtDieAlterenNachLinksUndBehaeltIhreIDs() {
        let alt = woerter("das", "klappt", "heute")
        let neu = LiveWords.merge(alt, with: ["klappt", "heute", "bestimmt"])
        XCTAssertEqual(neu.map(\.text), ["klappt", "heute", "bestimmt"])
        XCTAssertEqual(neu[0].id, alt[1].id)
        XCTAssertEqual(neu[1].id, alt[2].id)
        XCTAssertFalse(alt.map(\.id).contains(neu[2].id))
    }

    func testZweiNeueWoerterAufEinmal() {
        let alt = woerter("eins", "zwei", "drei")
        let neu = LiveWords.merge(alt, with: ["drei", "vier", "fünf"])
        XCTAssertEqual(neu.map(\.text), ["drei", "vier", "fünf"])
        XCTAssertEqual(neu[0].id, alt[2].id)
    }

    func testKorrekturAnOrtUndStelleLaesstDieAnderenStehen() {
        let alt = woerter("keine", "großen", "Pro")
        let neu = LiveWords.merge(alt, with: ["keine", "großen", "Probleme"])
        XCTAssertEqual(neu.map(\.text), ["keine", "großen", "Probleme"])
        XCTAssertEqual(neu[0].id, alt[0].id)
        XCTAssertEqual(neu[1].id, alt[1].id)
        XCTAssertNotEqual(neu[2].id, alt[2].id)
    }

    func testUnveraendertesErgebnisBehaeltAlleIDs() {
        let alt = woerter("bis", "gleich", "dann")
        XCTAssertEqual(LiveWords.merge(alt, with: ["bis", "gleich", "dann"]), alt)
    }

    func testOhneGemeinsamkeitAllesNeu() {
        let alt = woerter("ganz", "etwas", "anderes")
        let neu = LiveWords.merge(alt, with: ["völlig", "neuer", "Satz"])
        XCTAssertEqual(neu.map(\.text), ["völlig", "neuer", "Satz"])
        XCTAssertTrue(Set(neu.map(\.id)).isDisjoint(with: alt.map(\.id)))
    }

    func testWachsendeReiheAmAnfang() {
        let alt = woerter("Hallo")
        let neu = LiveWords.merge(alt, with: ["Hallo", "zusammen"])
        XCTAssertEqual(neu.map(\.text), ["Hallo", "zusammen"])
        XCTAssertEqual(neu[0].id, alt[0].id)
    }

    func testLeeresNeuesErgebnisLeertDieReihe() {
        XCTAssertEqual(LiveWords.merge(woerter("a", "b"), with: []), [])
    }

    // MARK: - Sprache im Fenster

    func testStilleHatKeineSprache() {
        XCTAssertFalse(LiveWords.hasVoice(ArraySlice(repeating: Float(0.001), count: 24_000)))
    }

    func testKurzerLauterAbschnittZaehltAlsSprache() {
        var samples = [Float](repeating: 0, count: 24_000)
        for i in 20_000..<21_600 { samples[i] = i.isMultiple(of: 2) ? 0.05 : -0.05 }
        XCTAssertTrue(LiveWords.hasVoice(samples[...]))
    }

    func testLeeresFensterHatKeineSprache() {
        XCTAssertFalse(LiveWords.hasVoice([]))
    }
}

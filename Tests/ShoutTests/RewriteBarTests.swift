import XCTest
import AppKit

/// Die Leiste darf ihre Tasten nie angemeldet liegen lassen — sonst schluckt
/// shout. die Ziffern im ganzen System. Und `onClose` kommt genau einmal je
/// Öffnen, egal auf welchem Weg.
@MainActor
final class RewriteBarTests: XCTestCase {

    private var handler: [UInt16: () -> Void] = [:]
    private var angemeldet = 0

    private func leiste() -> (RewriteBar, RewriteBarKeys) {
        let keys = RewriteBarKeys(
            register: { [unowned self] kombi, h in
                self.handler[kombi.keyCode] = h
                self.angemeldet += 1
                return NSObject()
            },
            unregister: { [unowned self] _ in self.angemeldet -= 1 })
        return (RewriteBar(keys: keys), keys)
    }

    private let items = RewriteMenu.items(custom: [], lastInstruction: "freundlicher")

    func testOeffnenMeldetTastenAnSchliessenWiederAb() {
        let (bar, keys) = leiste()
        var zu = 0
        bar.onClose = { zu += 1 }
        bar.show(items: items, header: "Letztes Diktat", below: nil)
        XCTAssertTrue(bar.isOpen)
        XCTAssertTrue(keys.isActive)
        bar.close()
        bar.close()
        XCTAssertFalse(bar.isOpen)
        XCTAssertFalse(keys.isActive)
        XCTAssertEqual(angemeldet, 0)
        XCTAssertEqual(zu, 1)
    }

    func testZweitesShowOhneZweitesAnmelden() {
        let (bar, _) = leiste()
        var zu = 0
        bar.onClose = { zu += 1 }
        bar.show(items: items, header: "a", below: nil)
        let nachErstem = angemeldet
        bar.show(items: items, header: "b", below: nil)
        XCTAssertEqual(angemeldet, nachErstem)
        XCTAssertEqual(zu, 0)
        bar.close()
        XCTAssertEqual(zu, 1)
        XCTAssertEqual(angemeldet, 0)
    }

    func testLeereLeisteDannMitZielWechseltDieTasten() {
        let (bar, keys) = leiste()
        bar.show(items: [], header: RewriteBar.Header.nothing, below: nil)
        XCTAssertEqual(angemeldet, 1)
        bar.show(items: items, header: "Letztes Diktat", below: nil)
        XCTAssertEqual(angemeldet, 22)
        XCTAssertFalse(keys.isEscapeOnly)
        bar.show(items: [], header: RewriteBar.Header.nothing, below: nil)
        XCTAssertEqual(angemeldet, 1)
        bar.close()
        XCTAssertEqual(angemeldet, 0)
    }

    func testZifferWaehltEintragUndSchliesst() {
        let (bar, keys) = leiste()
        var gewaehlt: RewriteMenuItem?
        var zuVorher = false
        var zu = 0
        bar.onClose = { zu += 1 }
        bar.onPick = { gewaehlt = $0; zuVorher = !keys.isActive }
        bar.show(items: items, header: "x", below: nil)
        handler[RewriteMenu.digitKeyCodes[1]]?()       // „2“
        XCTAssertEqual(gewaehlt?.digit, 2)
        XCTAssertTrue(zuVorher, "Tasten müssen vor onPick frei sein")
        XCTAssertFalse(bar.isOpen)
        XCTAssertEqual(zu, 1)
    }

    func testEnterNimmtLetzteAnweisung() {
        let (bar, _) = leiste()
        var gewaehlt: RewriteMenuItem?
        bar.onPick = { gewaehlt = $0 }
        bar.show(items: items, header: "x", below: nil)
        handler[RewriteBarKeys.enterKeyCode]?()
        XCTAssertEqual(gewaehlt?.kind, .lastInstruction)
        XCTAssertEqual(gewaehlt?.instruction, "freundlicher")
    }

    func testZifferOhneEintragTutNichts() {
        let (bar, _) = leiste()
        var gewaehlt = false
        bar.onPick = { _ in gewaehlt = true }
        bar.show(items: items, header: "x", below: nil)
        handler[RewriteMenu.digitKeyCodes[8]]?()       // „9“ — nur fünf eingebaute
        XCTAssertFalse(gewaehlt)
        XCTAssertTrue(bar.isOpen)
        bar.close()
    }

    func testLeertasteSprichtNachDemSchliessen() {
        let (bar, keys) = leiste()
        var gesprochen = false
        var tastenFrei = false
        bar.onSpeak = { gesprochen = true; tastenFrei = !keys.isActive }
        bar.show(items: items, header: "x", below: nil)
        handler[RewriteBarKeys.spaceKeyCode]?()
        XCTAssertTrue(gesprochen)
        XCTAssertTrue(tastenFrei, "Die Leertaste muss für die Aufnahme frei sein")
        XCTAssertFalse(bar.isOpen)
    }

    func testOhneEintraegeKeinSprechen() {
        let (bar, _) = leiste()
        var gesprochen = false
        bar.onSpeak = { gesprochen = true }
        bar.show(items: [], header: RewriteBar.Header.nothing, below: nil)
        handler[RewriteBarKeys.spaceKeyCode]?()
        XCTAssertFalse(gesprochen)
        XCTAssertTrue(bar.isOpen)
        // Nur Esc ist angemeldet: Ziffern, Leertaste und ↩ bleiben der App davor.
        XCTAssertEqual(angemeldet, 1)
        XCTAssertEqual(bar.keyCodes, [RewriteBarKeys.escapeKeyCode])
        handler[RewriteBarKeys.escapeKeyCode]?()
        XCTAssertFalse(bar.isOpen)
        XCTAssertEqual(angemeldet, 0)
    }

    func testHinweisOhneEintraegeGehtVonSelbstZu() {
        let (bar, _) = leiste()
        let zu = expectation(description: "zu")
        bar.onClose = { zu.fulfill() }
        bar.show(items: [], header: RewriteBar.Header.nothing, below: nil)
        wait(for: [zu], timeout: RewriteBar.hintDuration + 2)
        XCTAssertEqual(angemeldet, 0)
    }

    // MARK: - Lage

    private let schirm = CGRect(x: 0, y: 0, width: 1440, height: 875)

    func testUnterEinerPilleObenMittig() {
        let pille = CGRect(x: 700, y: 830, width: 40, height: 30)
        let p = RewriteBar.place(size: CGSize(width: 432, height: 232), pill: pille, visible: schirm, inset: 16)
        XCTAssertTrue(p.downward)
        let sichtbar = p.frame.insetBy(dx: 16, dy: 16)
        XCTAssertEqual(sichtbar.midX, pille.midX, accuracy: 0.5)
        XCTAssertEqual(sichtbar.maxY, pille.minY - RewriteBar.gap, accuracy: 0.5)
    }

    func testUeberEinerPilleUnten() {
        let pille = CGRect(x: 700, y: 14, width: 40, height: 30)
        let p = RewriteBar.place(size: CGSize(width: 432, height: 232), pill: pille, visible: schirm, inset: 16)
        XCTAssertFalse(p.downward)
        XCTAssertEqual(p.frame.insetBy(dx: 16, dy: 16).minY, pille.maxY + RewriteBar.gap, accuracy: 0.5)
    }

    func testAmRandAufDenSchirmGeklemmt() {
        let pille = CGRect(x: 1390, y: 14, width: 40, height: 30)
        let p = RewriteBar.place(size: CGSize(width: 432, height: 232), pill: pille, visible: schirm, inset: 16)
        XCTAssertEqual(p.frame.insetBy(dx: 16, dy: 16).maxX, schirm.maxX, accuracy: 0.5)
    }

    func testOhnePilleObenMittig() {
        let p = RewriteBar.place(size: CGSize(width: 432, height: 232), pill: nil, visible: schirm, inset: 16)
        let sichtbar = p.frame.insetBy(dx: 16, dy: 16)
        XCTAssertTrue(p.downward)
        XCTAssertEqual(sichtbar.midX, schirm.midX, accuracy: 0.5)
        XCTAssertEqual(sichtbar.maxY, schirm.maxY - RewriteBar.topMargin, accuracy: 0.5)
    }

    // MARK: - Texte

    func testTexteSindUebersetzt() {
        Loc.shared.apply("en")
        defer { Loc.shared.apply("system") }
        for text in ["Umformen", "Markierung · %d Zeichen", "Letztes Diktat", "Nichts zum Umformen markiert",
                     "Sprechen: eigene Anweisung", "Letzte Anweisung: „%@“"] {
            XCTAssertNotEqual(Loc.t(text), text, "Keine englische Fassung für „\(text)“")
        }
        XCTAssertEqual(RewriteBar.Header.selection(characters: 214), "Selection · 214 characters")
    }
}

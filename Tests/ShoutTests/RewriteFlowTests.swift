import XCTest

@MainActor
final class RewriteFlowTests: XCTestCase {
    private let frisch = RecentDictation(text: "Hallo Welt", bundleID: "com.a", insertedAt: 100)

    // MARK: - Quelle der Umformen-Taste

    func testMarkierungUeberBedienungshilfenGehtVorUndKopiertNicht() async {
        var kopiert = 0
        let quelle = await RewriteFlow.source(axSelection: .selected(text: "markiert", editable: false),
                                              copy: { kopiert += 1; return "anders" },
                                              recent: frisch, now: 110, frontBundleID: "com.a")
        XCTAssertEqual(quelle, .selection(text: "markiert", editable: false))
        XCTAssertEqual(kopiert, 0)
    }

    func testGueltigesLetztesDiktatOhneKopieren() async {
        var kopiert = 0
        let quelle = await RewriteFlow.source(axSelection: .unsupported,
                                              copy: { kopiert += 1; return "ganze Zeile" },
                                              recent: frisch, now: 110, frontBundleID: "com.a")
        XCTAssertEqual(quelle, .recentDictation(text: "Hallo Welt"))
        XCTAssertEqual(kopiert, 0)
    }

    func testOhneMeldungDerAppKommtKopieAlsAenderbareMarkierung() async {
        var kopiert = 0
        let quelle = await RewriteFlow.source(axSelection: .unsupported,
                                              copy: { kopiert += 1; return "aus Slack" },
                                              recent: nil, now: 110, frontBundleID: "com.a")
        XCTAssertEqual(quelle, .selection(text: "aus Slack", editable: true))
        XCTAssertEqual(kopiert, 1)
    }

    func testAbgelaufenesDiktatFaelltAufKopieZurueck() async {
        let quelle = await RewriteFlow.source(axSelection: .unsupported, copy: { "kopiert" },
                                              recent: frisch, now: 200, frontBundleID: "com.a")
        XCTAssertEqual(quelle, .selection(text: "kopiert", editable: true))
    }

    func testDiktatInAndererAppZaehltNicht() async {
        let quelle = await RewriteFlow.source(axSelection: .unsupported, copy: { nil },
                                              recent: frisch, now: 110, frontBundleID: "com.b")
        XCTAssertNil(quelle)
    }

    func testNachTippenUndOhneKopieNichts() async {
        var r = frisch
        r.invalidate()
        let quelle = await RewriteFlow.source(axSelection: .unsupported, copy: { nil },
                                              recent: r, now: 110, frontBundleID: "com.a")
        XCTAssertNil(quelle)
    }

    func testNurLeerraumZaehltNicht() async {
        let quelle = await RewriteFlow.source(axSelection: .selected(text: " \n", editable: true), copy: { "  " },
                                              recent: nil, now: 0, frontBundleID: nil)
        XCTAssertNil(quelle)
        let kopiert = await RewriteFlow.source(axSelection: .unsupported, copy: { "  " },
                                               recent: nil, now: 0, frontBundleID: nil)
        XCTAssertNil(kopiert)
    }

    func testMeldetDieAppNichtsMarkiertKeinKopieren() async {
        var kopiert = 0
        let quelle = await RewriteFlow.source(axSelection: .noSelection,
                                              copy: { kopiert += 1; return "ganze Zeile" },
                                              recent: nil, now: 110, frontBundleID: "com.a")
        XCTAssertNil(quelle)
        XCTAssertEqual(kopiert, 0)
    }

    func testNichtsMarkiertNimmtDasLetzteDiktat() async {
        var kopiert = 0
        let quelle = await RewriteFlow.source(axSelection: .noSelection,
                                              copy: { kopiert += 1; return "ganze Zeile" },
                                              recent: frisch, now: 110, frontBundleID: "com.a")
        XCTAssertEqual(quelle, .recentDictation(text: "Hallo Welt"))
        XCTAssertEqual(kopiert, 0)
    }

    // MARK: - Wieder markieren

    func testBedienungshilfenZuerst() {
        var r = frisch
        r.invalidate()
        XCTAssertEqual(RewriteFlow.reselect("Hallo Welt", recent: r, now: 110, frontBundleID: "com.a",
                                            accessibility: { true }), .accessibility)
    }

    func testSonstPfeilschritteSolangeDasDiktatGilt() {
        XCTAssertEqual(RewriteFlow.reselect("Hallo Welt", recent: frisch, now: 110, frontBundleID: "com.a",
                                            accessibility: { false }), .shiftLeft(10))
    }

    func testKeinePfeilschritteNachTippen() {
        var r = frisch
        r.invalidate()
        XCTAssertEqual(RewriteFlow.reselect("Hallo Welt", recent: r, now: 110, frontBundleID: "com.a",
                                            accessibility: { false }), .impossible)
    }

    func testKeinePfeilschritteFuerAnderenText() {
        XCTAssertEqual(RewriteFlow.reselect("Anderes", recent: frisch, now: 110, frontBundleID: "com.a",
                                            accessibility: { false }), .impossible)
    }

    func testKeinePfeilschritteInAndererApp() {
        XCTAssertEqual(RewriteFlow.reselect("Hallo Welt", recent: frisch, now: 110, frontBundleID: "com.b",
                                            accessibility: { false }), .impossible)
    }

    // MARK: - C: Diktat über Markierung

    func testAenderbareMarkierungWirdAnweisung() {
        XCTAssertEqual(RewriteFlow.dictationSelection(active: true, explicitTarget: false, panelTakesIt: false,
                                                      frontIsSelf: false,
                                                      query: { (text: "Text", editable: true) }), "Text")
    }

    func testNichtAenderbareMarkierungBleibtDiktat() {
        XCTAssertNil(RewriteFlow.dictationSelection(active: true, explicitTarget: false, panelTakesIt: false,
                                                    frontIsSelf: false,
                                                    query: { (text: "Ausgabe", editable: false) }))
    }

    func testOhneMarkierungNormalesDiktat() {
        XCTAssertNil(RewriteFlow.dictationSelection(active: true, explicitTarget: false, panelTakesIt: false,
                                                    frontIsSelf: false, query: { nil }))
    }

    func testAbgeschaltetFragtDieBedienungshilfenGarNicht() {
        var gefragt = 0
        let faelle: [(Bool, Bool, Bool, Bool)] = [
            (false, false, false, false),   // C aus
            (true, true, false, false),     // festes Ziel
            (true, false, true, false),     // Panel nimmt es
            (true, false, false, true),     // shout. vorne
        ]
        for (aktiv, fest, panel, selbst) in faelle {
            XCTAssertNil(RewriteFlow.dictationSelection(active: aktiv, explicitTarget: fest, panelTakesIt: panel,
                                                        frontIsSelf: selbst,
                                                        query: { gefragt += 1; return (text: "x", editable: true) }))
        }
        XCTAssertEqual(gefragt, 0)
    }

    // MARK: - Texte von Steuerung und Einstellungen

    func testNeueTexteSindUebersetzt() {
        Loc.shared.apply("en")
        defer { Loc.shared.apply("system") }
        let texte = [
            "Umgeformt – liegt in der Zwischenablage",
            "Umformen aktiv",
            "Text in jeder App mit dem Sprachmodell umschreiben: als Mail, kürzer, als Liste oder nach eigener Anweisung. Aus heißt auch: kein Zauberstab in den Notizen.",
            "Umformen-Taste",
            "Text markieren, Taste drücken: An der Pille klappt die Leiste auf. Ohne Markierung wirkt sie auf das letzte Diktat.",
            "Taste",
            "Gilt in jeder App, solange shout. läuft.",
            "Umformen an der Pille nach dem Diktat",
            "Nach dem Einfügen zeigt die Pille ein paar Sekunden lang „Umformen“. Ein Klick öffnet die Leiste für dieses Diktat.",
            "Markierten Text per Diktat umformen",
            "Markieren und diktieren formt den Text um, statt ihn zu ersetzen.",
            "Erscheinen in der Umformen-Leiste und im Zauberstab der Notizen.",
        ]
        for text in texte {
            XCTAssertNotEqual(Loc.t(text), text, "Keine englische Fassung für „\(text)“")
        }
    }
}

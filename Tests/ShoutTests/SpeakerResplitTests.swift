import XCTest

final class SpeakerResplitTests: XCTestCase {
    private func seg(_ s: Double, _ e: Double) -> TranscriptSegment { TranscriptSegment(text: "x", start: s, end: e) }
    private func r(_ sp: Int, _ s: Double, _ e: Double) -> SpeakerRange { SpeakerRange(speaker: sp, start: s, end: e) }

    func testEinSprecherLiefertNil() {
        XCTAssertNil(SpeakerResplit.spans(of: seg(0, 30), ranges: [r(0, 0, 30)]))
    }
    func testZweiSprecherGrenzeInDerLuecke() {
        XCTAssertEqual(SpeakerResplit.spans(of: seg(0, 30), ranges: [r(0, 0, 12), r(1, 12.5, 30)]),
                       [TimeSpan(start: 0, end: 12.25), TimeSpan(start: 12.25, end: 30)])
    }
    func testKurzerEinwurfWirdGeschluckt() {
        XCTAssertNil(SpeakerResplit.spans(of: seg(0, 30),
                                          ranges: [r(0, 0, 10), r(1, 10, 10.6), r(0, 10.6, 30)]))
    }
    func testKurzerEinwurfAmAnfangHaengtAmNachfolger() {
        XCTAssertNil(SpeakerResplit.spans(of: seg(0, 30), ranges: [r(1, 0, 0.5), r(0, 0.5, 30)]))
    }
    func testBereicheWerdenAufDenAbschnittBeschnitten() {
        XCTAssertEqual(SpeakerResplit.spans(of: seg(30, 60), ranges: [r(0, 20, 40), r(1, 40, 75)]),
                       [TimeSpan(start: 30, end: 40), TimeSpan(start: 40, end: 60)])
    }
    func testUeberlappungTeiltInDerMitte() {
        XCTAssertEqual(SpeakerResplit.spans(of: seg(0, 20), ranges: [r(0, 0, 11), r(1, 9, 20)]),
                       [TimeSpan(start: 0, end: 10), TimeSpan(start: 10, end: 20)])
    }
    func testDreiWechsel() {
        let spans = SpeakerResplit.spans(of: seg(0, 30), ranges: [r(0, 0, 8), r(1, 8, 18), r(0, 18, 30)])
        XCTAssertEqual(spans, [TimeSpan(start: 0, end: 8), TimeSpan(start: 8, end: 18), TimeSpan(start: 18, end: 30)])
    }
    func testKeineBereicheImAbschnittLiefertNil() {
        XCTAssertNil(SpeakerResplit.spans(of: seg(0, 30), ranges: [r(0, 40, 50)]))
    }
    func testVerschachtelterSprecherErzeugtKeineNegativeSpanne() {
        XCTAssertEqual(SpeakerResplit.spans(of: seg(0, 30), ranges: [r(0, 0, 20), r(1, 5, 12), r(2, 12, 30)]),
                       [TimeSpan(start: 0, end: 12.5), TimeSpan(start: 12.5, end: 30)])
    }

    // MARK: - Stücke oder ursprünglicher Abschnitt

    private let original = TranscriptSegment(text: "Hallo zusammen. Ja, danke dir.", start: 0, end: 20)
    private func t(_ text: String, _ s: Double, _ e: Double) -> TranscriptSegment {
        TranscriptSegment(text: text, start: s, end: e)
    }

    func testAlleSpannenMitTextErgebenDieStuecke() {
        let a = [t("Hallo zusammen.", 0, 9)], b = [t("Ja, danke dir.", 10, 20)]
        XCTAssertEqual(SpeakerResplit.combine(original: original,
                                              results: [(TimeSpan(start: 0, end: 10), a),
                                                        (TimeSpan(start: 10, end: 20), b)]),
                       a + b)
    }
    func testGescheiterteSpanneBehaeltDenAbschnitt() {
        XCTAssertEqual(SpeakerResplit.combine(original: original,
                                              results: [(TimeSpan(start: 0, end: 10), [t("Hallo zusammen.", 0, 9)]),
                                                        (TimeSpan(start: 10, end: 20), nil)]),
                       [original])
    }
    func testLeereLangeSpanneZaehltAlsGescheitert() {
        XCTAssertEqual(SpeakerResplit.combine(original: original,
                                              results: [(TimeSpan(start: 0, end: 10), [t("Hallo zusammen. Ja, danke dir.", 0, 9)]),
                                                        (TimeSpan(start: 10, end: 20), [])]),
                       [original])
    }
    func testLeereKurzeSpanneIstErlaubt() {
        let a = [t("Hallo zusammen. Ja, danke dir.", 0, 19)]
        XCTAssertEqual(SpeakerResplit.combine(original: original,
                                              results: [(TimeSpan(start: 0, end: 19.5), a),
                                                        (TimeSpan(start: 19.5, end: 20), [])]),
                       a)
    }
    func testZuWenigTextBehaeltDenAbschnitt() {
        // 9 + 1 + 4 = 14 von 30 Zeichen — unter 70 %.
        XCTAssertEqual(SpeakerResplit.combine(original: original,
                                              results: [(TimeSpan(start: 0, end: 10), [t("Hallo zus", 0, 9)]),
                                                        (TimeSpan(start: 10, end: 20), [t("Ja, ", 10, 12)])]),
                       [original])
    }
    func testGenugTextAuchWennEtwasFehlt() {
        // 15 + 1 + 5 = 21 von 30 Zeichen — genau 70 %.
        let a = [t("Hallo zusammen.", 0, 9)], b = [t("danke", 10, 20)]
        XCTAssertEqual(SpeakerResplit.combine(original: original,
                                              results: [(TimeSpan(start: 0, end: 10), a),
                                                        (TimeSpan(start: 10, end: 20), b)]),
                       a + b)
    }
}

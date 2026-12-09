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
}

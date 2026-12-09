import XCTest

final class CohereTranscriptTests: XCTestCase {

    // MARK: - Sprache

    func testBekannteSpracheGehtDurch() {
        XCTAssertEqual(CohereTranscript.modelLanguage("de"), "de")
        XCTAssertEqual(CohereTranscript.modelLanguage("ja"), "ja")
    }

    func testAutomatischBleibtAutomatisch() {
        XCTAssertNil(CohereTranscript.modelLanguage(nil))
    }

    /// Türkisch kennt Transcribe 2 nicht — erzwingen ergäbe Unsinn, also
    /// erkennt das Modell selbst.
    func testUnbekannteSpracheWirdAutomatisch() {
        XCTAssertNil(CohereTranscript.modelLanguage("tr"))
    }

    // MARK: - Fenster

    func testKurzesDiktatIstEinFenster() {
        let samples = [Float](repeating: 0.1, count: 16_000 * 12)
        let fenster = CohereTranscript.windows(for: samples)
        XCTAssertEqual(fenster.count, 1)
        XCTAssertEqual(fenster[0].range, 0..<samples.count)
    }

    /// Kein Fenster darf über die 35-s-Grenze des Modells gehen, und
    /// zusammen müssen sie die Aufnahme lückenlos und ohne Überlappung decken.
    func testLangeAufnahmeLueckenlosUndUnterDerGrenze() {
        var samples = [Float](repeating: 0.2, count: 16_000 * 95)
        // Eine Pause bei 27 s: dort soll geschnitten werden.
        for i in (16_000 * 27)..<(16_000 * 27 + 8_000) { samples[i] = 0 }
        let fenster = CohereTranscript.windows(for: samples)

        XCTAssertGreaterThan(fenster.count, 3)
        for f in fenster {
            XCTAssertLessThanOrEqual(f.range.count, 16_000 * 35)
        }
        for (a, b) in zip(fenster, fenster.dropFirst()) {
            XCTAssertEqual(a.range.upperBound, b.range.lowerBound)
        }
        XCTAssertEqual(fenster.first?.range.lowerBound, 0)
        XCTAssertEqual(fenster.last?.range.upperBound, samples.count)
        // Geschnitten in der Pause, nicht stur bei 30 s.
        let schnitt = Double(fenster[0].range.upperBound) / 16_000
        XCTAssertEqual(schnitt, 27.25, accuracy: 0.3)
    }

    func testWinzigerRestFaelltWeg() {
        let samples = [Float](repeating: 0.1, count: 16_000 / 10)
        XCTAssertTrue(CohereTranscript.windows(for: samples).isEmpty)
    }

    // MARK: - Ergebnis

    func testFensterWerdenSegmenteMitZeitgrenzen() {
        let ergebnis = CohereTranscript.result(from: [
            .init(text: " Hallo zusammen.", offsetSeconds: 0, durationSeconds: 28.5),
            .init(text: "", offsetSeconds: 28.5, durationSeconds: 10),
            .init(text: "Wie geht's? ", offsetSeconds: 38.5, durationSeconds: 4),
        ], language: "de")

        XCTAssertEqual(ergebnis.text, "Hallo zusammen. Wie geht's?")
        XCTAssertEqual(ergebnis.segments, [
            TranscriptSegment(text: "Hallo zusammen.", start: 0, end: 28.5),
            TranscriptSegment(text: "Wie geht's?", start: 38.5, end: 42.5),
        ])
    }

    /// Stille ergibt bei Transcribe 2 leeren Text — und genau das soll
    /// ankommen, kein Platzhalter.
    func testStilleErgibtLeerenText() {
        let ergebnis = CohereTranscript.result(from: [
            .init(text: "", offsetSeconds: 0, durationSeconds: 15),
        ], language: "de")
        XCTAssertEqual(ergebnis.text, "")
        XCTAssertTrue(ergebnis.segments.isEmpty)
    }

    func testJapanischOhneLeerzeichen() {
        let ergebnis = CohereTranscript.result(from: [
            .init(text: "こんにちは。", offsetSeconds: 0, durationSeconds: 30),
            .init(text: "元気です。", offsetSeconds: 30, durationSeconds: 5),
        ], language: "ja")
        XCTAssertEqual(ergebnis.text, "こんにちは。元気です。")
    }
}

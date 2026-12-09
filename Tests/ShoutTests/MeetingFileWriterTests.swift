import AVFoundation
import XCTest

/// Ein Mitschnitt muss einen Absturz überstehen. Am 9.12.2026 war ein 40-minütiger
/// Zoom-Mitschnitt nach einem harten Beenden unlesbar, weil `AVAudioFile` das
/// Inhaltsverzeichnis der m4a erst beim Schließen schreibt.
final class MeetingFileWriterTests: XCTestCase {

    private var created: [URL] = []

    override func tearDown() {
        for url in created { try? FileManager.default.removeItem(at: url) }
        created = []
        super.tearDown()
    }

    private func temporaryURL(_ name: String) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("meetingwriter-\(name)-\(UUID().uuidString).m4a")
        created.append(url)
        return url
    }

    /// Hängt `seconds` Sekunden Sinuston in Häppchen an, wie sie aus dem Tap kommen.
    private func feed(_ writer: MeetingFileWriter, seconds: Double) throws {
        let chunk: AVAudioFrameCount = 1_600
        let rate = writer.format.sampleRate
        var phase = 0.0
        for _ in 0..<Int(seconds * rate / Double(chunk)) {
            let buffer = AVAudioPCMBuffer(pcmFormat: writer.format, frameCapacity: chunk)!
            buffer.frameLength = chunk
            let channel = buffer.floatChannelData![0]
            for i in 0..<Int(chunk) {
                channel[i] = Float(sin(phase)) * 0.3
                phase += 2 * Double.pi * 440 / rate
            }
            try writer.append(buffer)
        }
    }

    /// Liest die Datei so, wie die Transkription es tut, und gibt die Sekunden zurück.
    private func decodedSeconds(_ url: URL) async throws -> Double {
        let decoder = MediaDecoder(url: url)
        _ = try await decoder.open()
        var samples = 0
        while let block = try await decoder.next() { samples += block.samples.count }
        return Double(samples) / MediaDecoder.sampleRate
    }

    func testAbgeschlossenerMitschnittIstVollstaendig() async throws {
        let url = temporaryURL("fertig")
        let writer = try MeetingFileWriter(url: url, sampleRate: 16_000, bitRate: 32_000)
        try feed(writer, seconds: 12)
        writer.finish()

        let seconds = try await decodedSeconds(url)
        XCTAssertEqual(seconds, 12, accuracy: 0.1)
        // Auch AVAudioFile muss sie lesen können (Vorschau, Weitergabe an andere Apps).
        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(Double(file.length) / file.fileFormat.sampleRate, 12, accuracy: 0.1)
    }

    /// Kern des Ganzen: Die Datei wird nie abgeschlossen. Die Kopie enthält genau
    /// die Bytes, die ein `kill -9` mitten in der Aufnahme hinterlassen hätte.
    func testUnfertigerMitschnittBleibtBisAufDieLetztenSekundenLesbar() async throws {
        let url = temporaryURL("laufend")
        let writer = try MeetingFileWriter(url: url, sampleRate: 16_000, bitRate: 32_000)
        try feed(writer, seconds: 30)
        // Dem Schreiber einen Moment geben, wie es in Echtzeit ohnehin der Fall ist.
        try await Task.sleep(nanoseconds: 500_000_000)

        let snapshot = temporaryURL("abgebrochen")
        try FileManager.default.copyItem(at: url, to: snapshot)
        writer.cancel()

        let seconds = try await decodedSeconds(snapshot)
        XCTAssertGreaterThanOrEqual(seconds, 30 - 2 * MeetingFileWriter.fragmentSeconds,
                                    "Bei einem Absturz dürfen nur die letzten Sekunden fehlen")
        XCTAssertLessThanOrEqual(seconds, 30.1)
    }

    /// Eine Pause schreibt nichts — die Datei darf danach keine Lücke haben.
    func testZeitstempelZaehlenNurGeschriebeneFrames() async throws {
        let url = temporaryURL("pause")
        let writer = try MeetingFileWriter(url: url, sampleRate: 16_000, bitRate: 32_000)
        try feed(writer, seconds: 3)
        try await Task.sleep(nanoseconds: 300_000_000)    // „Pause"
        try feed(writer, seconds: 3)
        writer.finish()

        let seconds = try await decodedSeconds(url)
        XCTAssertEqual(seconds, 6, accuracy: 0.1)
    }
}

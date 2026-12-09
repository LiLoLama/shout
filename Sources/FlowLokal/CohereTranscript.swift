import Foundation

/// Die Transcribe-2-Modelle, wie sie im Modellkatalog und in den Einstellungen
/// (`asrModel`) stehen.
enum CohereModel: String, CaseIterable, Sendable {
    /// Cohere Transcribe 2.0 Nano (450M), INT8-Encoder, ~0,5 GB.
    case nano = "cohere-transcribe-2.0-nano"
    /// Cohere Transcribe 2.0 (2B), nur FP16, ~4 GB.
    case full = "cohere-transcribe-2.0"
}

/// Der Teil der Transcribe-2-Erkennung, der nichts von FluidAudio wissen muss:
/// wie die Aufnahme in Fenster zerfällt, welche Sprache das Modell bekommt und
/// wie aus den Fenstertexten ein `SpeechResult` wird.
///
/// Liegt bewusst getrennt von `CohereSpeechEngine`, damit es im Testziel
/// läuft — die Engine selbst braucht Core ML und die Modelle.
enum CohereTranscript {

    /// Höchstlänge eines Fensters. Das Modell verarbeitet höchstens 35 s am
    /// Stück; 30 s lassen der Pausensuche Luft, ohne die Grenze zu reißen.
    static let windowSeconds: Double = 30

    /// Wie weit vor dem Fensterende nach einer Sprechpause gesucht wird.
    static let searchSeconds: Double = 5

    /// Kürzere Reste werden nicht erkannt: Das Modell wirft bei zu wenig
    /// Audio („too short to extract mel features"), und in 0,3 s steckt
    /// ohnehin kein Wort, das ein Fenster davor nicht schon hätte.
    static let minimumSeconds: Double = 0.3

    /// Die Sprachen, die Transcribe 2 kennt. Alles andere — auch „auto" —
    /// heißt für das Modell: selbst erkennen.
    static let languages: Set<String> = [
        "en", "fr", "de", "es", "it", "pt", "nl", "pl", "el", "ar", "ja", "zh", "vi", "ko",
    ]

    /// Sprachen, die ohne Leerzeichen zwischen Wörtern geschrieben werden.
    /// Dort werden die Fenstertexte ohne Trenner zusammengesetzt.
    static let withoutSpaces: Set<String> = ["ja", "zh"]

    /// Sprache für das Modell: das Kürzel, wenn Transcribe 2 es kennt, sonst
    /// `nil` (= automatisch erkennen). Eine Sprache, die das Modell nicht
    /// kann, zu erzwingen, ergäbe nur Unsinn.
    static func modelLanguage(_ code: String?) -> String? {
        guard let code, languages.contains(code) else { return nil }
        return code
    }

    /// Zerlegt die Aufnahme in Fenster bis 30 s — geschnitten in der leisesten
    /// Stelle und **ohne Überlappung**, wie bei den Anbietern
    /// (`AudioWindows`). FluidAudios eigenes Gleitfenster überlappt um 5 s
    /// und muss die Doppelung danach wieder herausrechnen; im Vergleich vom
    /// 08.12.2026 stand genau an so einer Naht „bekommen. kommen“.
    static func windows(for samples: [Float], sampleRate: Int = 16_000) -> [AudioWindows.Window] {
        let minimum = Int(minimumSeconds * Double(sampleRate))
        return AudioWindows.split(samples, sampleRate: sampleRate,
                                  maxSeconds: windowSeconds, searchSeconds: searchSeconds)
            .filter { $0.range.count >= minimum }
    }

    /// Ein erkanntes Fenster.
    struct Piece: Equatable {
        let text: String
        let offsetSeconds: Double
        let durationSeconds: Double
    }

    /// Setzt die Fenster zum Ergebnis zusammen. Jedes Fenster mit Text wird
    /// ein Segment mit seinen echten Zeitgrenzen; Wortzeitmarken liefert
    /// FluidAudio 0.18.6 für Transcribe 2 noch nicht.
    static func result(from pieces: [Piece], language: String?) -> SpeechResult {
        let segments = pieces.compactMap { piece -> TranscriptSegment? in
            let text = piece.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return TranscriptSegment(text: text,
                                     start: piece.offsetSeconds,
                                     end: piece.offsetSeconds + piece.durationSeconds)
        }
        let separator = withoutSpaces.contains(language ?? "") ? "" : " "
        return SpeechResult(text: segments.map(\.text).joined(separator: separator),
                            segments: segments)
    }
}

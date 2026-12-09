import Foundation

/// Ein Wort im Live-Text der Pille. Die `id` bleibt gleich, solange das Wort
/// stehen bleibt — so rutscht es beim nächsten Wort nur nach links, statt neu
/// einzublenden.
struct LiveWord: Identifiable, Equatable {
    let id: UUID
    let text: String
}

/// Liest während der Aufnahme mit: etwa alle 0,4 s gehen die letzten Sekunden
/// an die Erkennung, und die letzten Wörter landen in der Pille.
///
/// Läuft nur, wenn die Erkennung schnell genug ist (Transcribe 2 Nano, siehe
/// `SpeechEngine.supportsLiveText`). Sonst liefert `transcribeLive` nichts und
/// die Pille zeigt weiter nur die Pegelbalken.
@MainActor
final class LiveCaption {

    /// So viele Wörter zeigt die Pille.
    nonisolated static let wordCount = 3
    /// So viel Audio geht je Durchgang an die Erkennung. Genug Zusammenhang für
    /// saubere Wörter, kurz genug für unter 0,1 s Rechenzeit.
    private static let windowSeconds = 5.0
    private static let interval: Duration = .milliseconds(400)

    private var task: Task<Void, Never>?
    private var words: [LiveWord] = []

    /// Startet das Mitlesen. `onWords` läuft auf dem Main-Thread.
    func start(recorder: AudioRecorder, transcriber: Transcriber,
               onWords: @escaping ([LiveWord]) -> Void) {
        stop()
        words = []
        task = Task { [weak self] in
            // Erst etwas Audio sammeln, sonst erkennt Nano aus 0,2 s nur Rauschen.
            try? await Task.sleep(for: .milliseconds(700))
            while !Task.isCancelled {
                let samples = recorder.recentSamples(seconds: Self.windowSeconds)
                if samples.count >= 8_000,
                   let text = await transcriber.transcribeLive(samples),
                   !Task.isCancelled, let self {
                    let neu = Self.merge(self.words, with: Self.lastWords(of: text))
                    if neu != self.words {
                        self.words = neu
                        onWords(neu)
                    }
                }
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        words = []
    }

    /// Die letzten Wörter eines erkannten Textes, ohne angehängte Satzzeichen
    /// am Wortende zu verlieren.
    nonisolated static func lastWords(of text: String) -> [String] {
        let alle = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return Array(alle.suffix(wordCount))
    }

    /// Ordnet die neuen Wörter den alten zu: Wörter, die stehen bleiben (das
    /// Ende der alten Reihe ist der Anfang der neuen), behalten ihre `id`.
    nonisolated static func merge(_ alt: [LiveWord], with neu: [String]) -> [LiveWord] {
        let alteTexte = alt.map(\.text)
        var ueberlappung = 0
        for k in stride(from: min(alteTexte.count, neu.count), through: 1, by: -1)
        where Array(alteTexte.suffix(k)) == Array(neu.prefix(k)) {
            ueberlappung = k
            break
        }
        // Gegenprobe: Hat die Erkennung nur ein Wort an Ort und Stelle
        // korrigiert („Pro“ → „Probleme“), passen die Positionen besser als
        // eine Verschiebung — dann bleiben die übrigen Wörter ruhig stehen.
        let gleichePositionen = zip(alteTexte, neu).filter { $0 == $1 }.count
        if alt.count == neu.count, gleichePositionen > ueberlappung {
            return zip(alt, neu).map { $0.text == $1 ? $0 : LiveWord(id: UUID(), text: $1) }
        }
        let bleibend = Array(alt.suffix(ueberlappung))
        let dazu = neu.dropFirst(ueberlappung).map { LiveWord(id: UUID(), text: $0) }
        return bleibend + dazu
    }
}

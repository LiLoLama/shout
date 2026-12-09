import Foundation

/// Liest während der Aufnahme mit: etwa alle 0,4 s gehen die letzten Sekunden
/// an die Erkennung, und die letzten Wörter landen in der Pille.
///
/// Läuft nur, wenn die Erkennung schnell genug ist (Transcribe 2 Nano, siehe
/// `SpeechEngine.supportsLiveText`). Sonst liefert `transcribeLive` nichts und
/// die Pille zeigt weiter nur die Pegelbalken.
@MainActor
final class LiveCaption {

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
            var letztesEnde: [Float] = []
            // Erst etwas Audio sammeln, sonst erkennt Nano aus 0,2 s nur Rauschen.
            try? await Task.sleep(for: .milliseconds(700))
            while !Task.isCancelled {
                let samples = recorder.recentSamples(seconds: Self.windowSeconds)
                // Nur rechnen, wenn neues Audio da ist (ein hängender Eingang
                // liefert immer dasselbe Fenster) und zuletzt jemand gesprochen hat.
                let ende = Array(samples.suffix(1_600))
                let neuesAudio = ende != letztesEnde
                letztesEnde = ende
                if samples.count >= 8_000, neuesAudio,
                   LiveWords.hasVoice(samples.suffix(24_000)),
                   let text = await transcriber.transcribeLive(samples),
                   !Task.isCancelled, let self {
                    let neu = LiveWords.merge(self.words, with: LiveWords.last(of: text))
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
}

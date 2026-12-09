import Foundation
import FluidAudio
#if os(macOS)
import HuggingFace
#endif

/// Cohere Transcribe 2 (2B oder Nano) als Core-ML-Modell über FluidAudio —
/// die Alternative zu WhisperKit (`LocalSpeechEngine`).
///
/// Warum es sie gibt (Vergleich vom 08.12.2026 an echten Meeting-Ausschnitten):
/// Transcribe 2 erfindet in der Stille nichts, wo Whisper „Vielen Dank."
/// schreibt, und trifft Fachwörter und Komposita deutlich öfter.
///
/// Erkannt wird im Modus **clean**: Füllwörter und Stottern („ähm",
/// „Diesel Diesel Dieselfahrverbot") lässt das Modell selbst weg und ändert
/// sonst nichts.
///
/// `actor` aus demselben Grund wie `LocalSpeechEngine`: Laden und Erkennen
/// laufen nie gleichzeitig.
actor CohereSpeechEngine: SpeechEngine {

    private let model: CohereModel
    private let allowDownload: Bool

    private var pipeline: CoherePipeline?
    private var loaded: CoherePipeline.LoadedModels?

    /// - Parameter allowDownload: `false` für den Ersatz-Erkenner, wenn ein
    ///   Anbieter scheitert — dann nur aus dem Cache, nie ein Download mitten
    ///   im Diktat (siehe `LocalSpeechEngine`).
    init(model: CohereModel, allowDownload: Bool = true) {
        self.model = model
        self.allowDownload = allowDownload
    }

    var isReady: Bool { loaded != nil }
    var displayName: String { ModelCatalog.asrName(model.rawValue) }

    /// Transcribe 2 teilt nur an festen Fenstern, nicht an Satzgrenzen.
    var segmentsAreCoarse: Bool { true }
    /// Nur Nano ist schnell genug, um zweimal je Sekunde mitzulesen.
    var supportsLiveText: Bool { model == .nano }

    private var checkpoint: CohereAsrConfig.Model {
        switch model {
        case .nano: return .transcribe2Nano
        case .full: return .transcribe2
        }
    }

    // MARK: - Ablageort

    /// Wohin die Modelle kommen. Ohne gewählten Basisordner FluidAudios eigener
    /// Ort (`Application Support/FluidAudio/Models`), mit gewähltem Ordner
    /// (z. B. externe Platte) ein Unterordner darin — derselbe Ort, den der
    /// Nutzer für alle Modelle bestimmt hat.
    ///
    /// Nicht in den Hugging-Face-Cache des Textmodells: FluidAudio legt die
    /// Dateien in einem eigenen Format ab, und der Modell-Scan dort soll
    /// keine halben Funde zeigen.
    private static func modelsDirectory() -> URL {
        #if os(macOS)
        let pfade = ModelPaths.laden(aus: .standard,
                                     vorgabe: { HubCache.default.cacheDirectory })
        if let gewaehlt = pfade.gewaehlterBasisordner {
            return gewaehlt.appendingPathComponent("FluidAudio", isDirectory: true)
        }
        #endif
        let support = FileManager.default.urls(for: .applicationSupportDirectory,
                                               in: .userDomainMask)[0]
        return support.appendingPathComponent("FluidAudio/Models", isDirectory: true)
    }

    /// Liegen alle drei Teile (Encoder, Decoder, Vokabular) schon auf der Platte?
    private static func isComplete(_ folder: URL) -> Bool {
        ModelNames.CohereTranscribe.requiredModels.allSatisfy {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
    }

    // MARK: - Laden

    func prepare(reset: Bool, onProgress: (@Sendable (Double) -> Void)?) async throws {
        // Auf Intel nichts Lokales — siehe `Hardware.lokaleModelle`.
        guard Hardware.lokaleModelle else { throw LocalSpeechEngineError.intelMac }
        if reset {
            pipeline = nil
            loaded = nil
        }
        if loaded != nil { return }

        let repo = checkpoint.repo
        let base = Self.modelsDirectory()
        let folder = base.appendingPathComponent(repo.folderName, isDirectory: true)

        // Liegt alles da, wird ohne Netz geladen — sonst ginge die lokale
        // Erkennung offline nicht. Erst wenn das Laden scheitert (z. B. ein
        // abgebrochener Download), wird nachgeladen.
        if Self.isComplete(folder) {
            do {
                try await load(from: folder)
                onProgress?(1)
                return
            } catch {
                guard allowDownload else { throw error }
                NSLog("shout: Transcribe 2 aus dem Cache nicht ladbar (\(error)) → neu laden")
            }
        }
        guard allowDownload else { throw CohereSpeechEngineError.notDownloaded }

        // Der Download meldet nur bis 0,5 — die zweite Hälfte reserviert
        // FluidAudio für das Kompilieren, das hier `loadModels` übernimmt.
        try await ModelHub.download(repo, to: base) { fortschritt in
            onProgress?(min(1, fortschritt.fractionCompleted * 2))
        }
        try await load(from: folder)
        onProgress?(1)
    }

    private func load(from folder: URL) async throws {
        let models = try await CoherePipeline.loadModels(encoderDir: folder,
                                                         decoderDir: folder,
                                                         vocabDir: folder,
                                                         model: checkpoint)
        pipeline = CoherePipeline()
        loaded = models
    }

    /// Eine Sekunde Stille, damit die ANE-Graphen vor dem ersten Diktat stehen.
    func warmUp(language: String?) async {
        guard loaded != nil else { return }
        _ = try? await transcribe(samples: [Float](repeating: 0, count: 16_000),
                                  language: language)
    }

    // MARK: - Erkennung

    func transcribe(samples: [Float], language: String?) async throws -> SpeechResult {
        guard let pipeline, let loaded else { throw TranscriberError.notLoaded }

        let code = CohereTranscript.modelLanguage(language)
        let sprache = code.flatMap { CohereAsrConfig.Language(rawValue: $0) }
        let sampleRate = Double(CohereAsrConfig.sampleRate)

        var pieces: [CohereTranscript.Piece] = []
        for fenster in CohereTranscript.windows(for: samples) {
            try Task.checkCancellation()
            let audio = Array(samples[fenster.range])
            let ergebnis = try await pipeline.transcribe(audio: audio,
                                                         models: loaded,
                                                         language: sprache,
                                                         transcriptMode: .clean)
            if ergebnis.cappedWindows > 0 {
                // Sehr dichtes Sprechen kann das Token-Budget eines Fensters
                // ausschöpfen; dann fehlt dessen Ende. Selten, aber sichtbar
                // machen statt still zu verlieren.
                NSLog("shout: Transcribe 2 hat ein Fenster bei %.1f s gekappt", fenster.offsetSeconds)
            }
            pieces.append(.init(text: ergebnis.text,
                                offsetSeconds: fenster.offsetSeconds,
                                durationSeconds: Double(audio.count) / sampleRate))
        }
        return CohereTranscript.result(from: pieces, language: code)
    }
}

enum CohereSpeechEngineError: Error {
    /// Nur-Cache-Modus (Ersatz-Erkenner), aber das Modell liegt nicht da.
    case notDownloaded
}

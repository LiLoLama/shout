import Foundation

/// Baut die Engines für `Formatter` und `Transcriber`.
///
/// Diese Datei ist der **einzige** Ort, der die konkreten Engines kennt, und sie
/// liegt bewusst NICHT im Testziel. Nur deshalb sind `Formatter` und
/// `Transcriber` frei von MLX- und WhisperKit-Bezügen und damit überhaupt in
/// Unit-Tests hängbar — vorher waren beide ungetestet.
///
/// Hier entscheidet sich später auch „auf diesem Gerät" gegen „Anbieter": Die
/// Fabrik liest die Einstellung und gibt die passende Engine zurück. `reload()`
/// am Router ruft sie erneut auf, damit ein Wechsel zur Laufzeit greift.
enum EngineFactory {

    /// `@Sendable`, weil die Router die Fabrik als Closure halten und sie aus
    /// ihrem eigenen Actor-Kontext aufrufen. Sie liest nur Einstellungen und
    /// baut einen neuen Actor — kein geteilter Zustand.
    @Sendable static func text() -> any TextEngine {
        switch EngineSelection.decide(for: .text) {
        case .local:
            return LocalTextEngine()
        case .remote(let config, let template) where template.chatGPTPlan:
            // Kein Verbrauch in `ProviderUsageStore`: Abgerechnet wird über das
            // Abo, eine Dollar-Zahl in der Kostenanzeige wäre erfunden.
            return ChatGPTPlanTextEngine(
                model: config.model,
                endpoint: config.responsesURL ?? URL(string: ChatGPTPlan.resource + "/responses")!,
                token: { erneuern in
                    try await ChatGPTAuth.shared.accessToken(forceRefresh: erneuern)
                },
                onPlanLimit: {
                    Task { @MainActor in ChatGPTPlanStatus.shared.limitReached() }
                })
        case .remote(let config, let template):
            let anbieter = template.name
            let modell = config.model
            return RemoteTextEngine(config: config,
                                    key: ProviderKeychain.read(for: template.id),
                                    needsKey: template.needsKey,
                                    providerName: template.name,
                                    onUsage: { usage in
                Task { @MainActor in
                    ProviderUsageStore.shared.record(tokens: usage, provider: anbieter,
                                                     model: modell)
                }
            })
        }
    }

    @Sendable static func speech() -> any SpeechEngine {
        switch EngineSelection.decide(for: .audio) {
        case .local:
            return localSpeech(allowDownload: true)
        case .remote(let config, let template):
            let anbieter = template.name
            let modell = config.model
            return RemoteSpeechEngine(config: config,
                                      key: ProviderKeychain.read(for: template.id),
                                      needsKey: template.needsKey,
                                      providerName: template.name,
                                      onSeconds: { sekunden in
                Task { @MainActor in
                    ProviderUsageStore.shared.record(seconds: sekunden, provider: anbieter,
                                                     model: modell)
                }
            })
        }
    }

    /// Ersatz-Erkenner, wenn die Erkennung beim Anbieter scheitert: ein lokales
    /// Modell, das **nur aus dem Cache** lädt — nie ein Download mitten im
    /// Diktat. Wird lokal gearbeitet, gibt es nichts zum Ausweichen.
    @Sendable static func speechFallback() -> (any SpeechEngine)? {
        guard case .remote = EngineSelection.decide(for: .audio) else { return nil }
        // Auf Intel gibt es kein lokales Modell, auf das man ausweichen könnte.
        guard Hardware.lokaleModelle else { return nil }
        return localSpeech(allowDownload: false)
    }

    /// Der lokale Erkenner für das gewählte Modell: WhisperKit oder
    /// Transcribe 2. Die Art steht am Katalogeintrag (`ModelCatalog.Kind`).
    private static func localSpeech(allowDownload: Bool) -> any SpeechEngine {
        let id = UserDefaults.standard.string(forKey: "asrModel") ?? ModelCatalog.defaultASR
        if ModelCatalog.asrKind(id) == .cohere, let cohere = CohereModel(rawValue: id) {
            return CohereSpeechEngine(model: cohere, allowDownload: allowDownload)
        }
        return LocalSpeechEngine(allowDownload: allowDownload)
    }
}

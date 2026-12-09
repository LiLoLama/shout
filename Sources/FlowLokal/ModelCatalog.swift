import Foundation

/// Hardware-Infos für die Modell-Empfehlung.
enum Hardware {
    static var physicalMemoryGB: Int {
        Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded())
    }

    /// Laufen die lokalen Modelle (WhisperKit, MLX) auf diesem Rechner?
    ///
    /// Auf Intel-Macs nicht. MLX braucht die GPU von Apple Silicon, und WhisperKit
    /// (bis mindestens 1.1.1) legt seine Float16-Puffer zwar mit 2 Byte je Wert an,
    /// beschreibt sie auf Intel aber mit `Float` (4 Byte) — `Float16` gibt es dort
    /// in Swift nicht. Das schreibt über das Pufferende hinaus und beendet die App
    /// beim ersten Erkennen (am 12.10.2026 unter Rosetta nachgestellt). Auf Intel
    /// geht deshalb beides nur über einen Anbieter.
    static var lokaleModelle: Bool {
        #if arch(x86_64)
        return false
        #else
        return true
        #endif
    }

    /// Kerne — wie in der Windows-App neben dem Arbeitsspeicher gezeigt.
    static var coreCount: Int { ProcessInfo.processInfo.processorCount }

    static var chip: String {
        #if os(iOS)
        // iOS kennt kein machdep.cpu.brand_string → Geräte-Identifier (z. B. "iPhone17,1").
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        let identifier = mirror.children.compactMap { element -> String? in
            guard let value = element.value as? Int8, value != 0 else { return nil }
            return String(UnicodeScalar(UInt8(value)))
        }.joined()
        return identifier.isEmpty ? "iPhone" : identifier
        #else
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        guard size > 0 else { return "Apple Silicon" }
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0)
        let name = String(cString: buffer)
        return name.isEmpty ? "Apple Silicon" : name
        #endif
    }
}

/// Auswählbare lokale Modelle für Transkription und Formatierung.
/// Die Kataloge sind plattformspezifisch: iPhones haben 4–8 GB RAM und harte
/// Jetsam-Limits — dort gelten kleinere Modelle und konservativere Empfehlungen.
enum ModelCatalog {
    /// Welche Engine ein Erkennungsmodell ausführt. Steht am Katalogeintrag,
    /// damit `EngineFactory` nicht am Muster der ID raten muss.
    enum Kind: Hashable {
        /// WhisperKit (`LocalSpeechEngine`).
        case whisper
        /// Cohere Transcribe 2 über FluidAudio (`CohereSpeechEngine`).
        case cohere
    }

    struct Option: Identifiable, Hashable {
        let id: String       // Modell-Identifier (WhisperKit- bzw. MLX-ID)
        let name: String
        let note: String
        let minRAMGB: Int
        var kind: Kind = .whisper
    }

    /// Engine für eine Erkennungs-ID. Unbekannte IDs (Altlasten in den
    /// Einstellungen) bleiben bei WhisperKit — so wie bisher.
    static func asrKind(_ id: String) -> Kind {
        asr.first { $0.id == id }?.kind ?? .whisper
    }

    #if os(iOS)

    // Am iPhone zählt das Zusammenspiel aus Tempo und Genauigkeit. Nach dem
    // Aufwärmen (siehe Transcriber/Formatter.warmUp) laufen auch die größeren
    // Modelle flott — daher gestaffelte Empfehlung nach RAM. Die schnellen
    // bleiben für ältere/kleinere Geräte oder maximales Tempo wählbar.
    static let defaultASR = "small"
    static let defaultFormatting = "mlx-community/Llama-3.2-1B-Instruct-4bit"

    static let asr: [Option] = [
        .init(id: "base", name: "Whisper Base", note: "~150 MB · am schnellsten, einfache Sätze", minRAMGB: 3),
        .init(id: "small", name: "Whisper Small", note: "~500 MB · schnell & solide", minRAMGB: 4),
        .init(id: "large-v3-v20240930_626MB", name: "Whisper Turbo (kompakt)", note: "~600 MB · sehr genau, etwas langsamer", minRAMGB: 6),
        .init(id: "large-v3-v20240930_turbo", name: "Whisper Turbo", note: "~1,5 GB · maximale Genauigkeit", minRAMGB: 8),
        // Nur Nano: Das volle Transcribe 2 braucht im Betrieb ~4 GB und läge
        // auf jedem iPhone über der Jetsam-Grenze.
        .init(id: CohereModel.nano.rawValue, name: "Transcribe 2 Nano",
              note: "~0,5 GB · schnell, erfindet in Stille nichts", minRAMGB: 6, kind: .cohere),
    ]

    static let formatting: [Option] = [
        .init(id: "mlx-community/Llama-3.2-1B-Instruct-4bit", name: "Llama 3.2 · 1B", note: "~0,7 GB · am schnellsten", minRAMGB: 4),
        .init(id: "mlx-community/Qwen2.5-1.5B-Instruct-4bit", name: "Qwen 2.5 · 1.5B", note: "~1 GB · besser im Deutschen", minRAMGB: 6),
        .init(id: "mlx-community/gemma-4-e2b-it-4bit", name: "Gemma 4 · E2B", note: "~2 GB · beste Qualität, etwas langsamer", minRAMGB: 8),
    ]

    static func recommendedASR(ramGB: Int) -> Option {
        if ramGB >= 8 { return asr[2] }   // 626MB-Turbo: genau & warm flott (z. B. 15 Pro+)
        if ramGB >= 6 { return asr[1] }   // Small
        return asr[0]                      // Base
    }
    static func recommendedFormatting(ramGB: Int) -> Option {
        if ramGB >= 8 { return formatting[1] }   // Qwen 1.5B
        if ramGB >= 6 { return formatting[0] }   // Llama 1B
        return formatting[0]
    }

    #else

    static let defaultASR = "large-v3-v20240930_turbo"
    static let defaultFormatting = "mlx-community/gemma-4-e4b-it-4bit"

    static let asr: [Option] = [
        .init(id: "large-v3-v20240930_626MB", name: "Whisper Turbo (kompakt)", note: "~600 MB · schnell", minRAMGB: 8),
        .init(id: "large-v3-v20240930_turbo", name: "Whisper Turbo", note: "~1,5 GB · schnell & sehr genau", minRAMGB: 16),
        .init(id: "large-v3", name: "Whisper Large v3", note: "~3 GB · maximale Genauigkeit, langsamer", minRAMGB: 16),
        .init(id: CohereModel.nano.rawValue, name: "Transcribe 2 Nano",
              note: "~0,5 GB · sehr schnell, erfindet in Stille nichts", minRAMGB: 8, kind: .cohere),
        .init(id: CohereModel.full.rawValue, name: "Transcribe 2",
              note: "~4 GB · genaueste Erkennung, auch bei Fachwörtern", minRAMGB: 16, kind: .cohere),
    ]

    static let formatting: [Option] = [
        .init(id: "mlx-community/gemma-4-e2b-it-4bit", name: "Gemma 4 · E2B", note: "~2 GB · sehr schnell", minRAMGB: 8),
        .init(id: "mlx-community/gemma-4-e4b-it-4bit", name: "Gemma 4 · E4B", note: "~5 GB · guter Standard", minRAMGB: 16),
        .init(id: "mlx-community/gemma-2-9b-it-4bit", name: "Gemma 2 · 9B", note: "~5,5 GB · mehr Qualität", minRAMGB: 24),
        .init(id: "mlx-community/gemma-4-12B-it-4bit", name: "Gemma 4 · 12B", note: "~8 GB · sehr gute Aufbereitung", minRAMGB: 32),
        .init(id: "mlx-community/gemma-4-31b-it-4bit", name: "Gemma 4 · 31B", note: "~18 GB · High-End, beste Qualität", minRAMGB: 48),
    ]

    static func recommendedASR(ramGB: Int) -> Option { ramGB >= 16 ? asr[1] : asr[0] }
    static func recommendedFormatting(ramGB: Int) -> Option {
        if ramGB >= 48 { return formatting[4] }   // 31B High-End
        if ramGB >= 32 { return formatting[3] }   // 12B
        if ramGB >= 24 { return formatting[2] }   // 9B
        if ramGB >= 16 { return formatting[1] }   // E4B
        return formatting[0]                       // E2B
    }

    #endif

    static func asrName(_ id: String) -> String { asr.first { $0.id == id }?.name ?? id }
    static func formattingName(_ id: String) -> String { formatting.first { $0.id == id }?.name ?? id }
}

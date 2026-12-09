import Foundation

/// Attrappen-Textmodell für die Router-Tests.
///
/// Damit wird erstmals prüfbar, was bisher nur im Betrieb auffiel: greift der
/// Kürzungs-Schutz, kommt bei einem Fehler wirklich der Rohtext, wird ein kurzes
/// Diktat überhaupt erst ans Modell geschickt. Vor der Engine-Extraktion war
/// `Formatter` dafür nicht erreichbar — die Klasse hing an MLX und lag deshalb
/// nicht im Testziel.
actor StubTextEngine: TextEngine {

    /// Was die Attrappe auf `respond` antwortet. `nil` heißt: den Aufruf werfen.
    private var answers: [String?]
    /// Immer diese Antwort, wenn `answers` leer ist.
    private let fallback: String?
    /// Künstliche Verzögerung je Aufruf — für die Zeitgrenzen-Tests.
    private let delay: Duration?
    /// Welcher Fehler geworfen wird. Ohne das wäre nicht unterscheidbar, ob ein
    /// Fehlschlag einen zweiten Versuch verdient (Zeitüberschreitung) oder nicht
    /// (abgelehnter Schlüssel).
    private var fehler: RemoteProviderError?

    private(set) var isReady: Bool
    private(set) var isLoading = false
    let displayName: String
    let chunkTargetLength: Int
    let chunkMinLength: Int
    let callTimeout: TimeInterval?

    /// Jede an `respond` übergebene Nutzer-Eingabe, in Aufrufreihenfolge.
    private(set) var recordedPrompts: [String] = []
    /// Jede an `respond` übergebene System-Anweisung, in Aufrufreihenfolge.
    private(set) var recordedSystems: [String] = []
    private(set) var prepareCount = 0
    private(set) var warmUpCount = 0
    private(set) var unloadCount = 0
    /// Erst `prepare` macht die Attrappe bereit (wie das echte Modell).
    private let readyAfterPrepare: Bool
    /// Künstliche Dauer von `prepare` — für Tests mit langsamem Laden.
    private let prepareDelay: Duration?

    init(answers: [String?] = [],
         fallback: String? = nil,
         isReady: Bool = true,
         displayName: String = "Attrappe",
         chunkTargetLength: Int = 1500,
         chunkMinLength: Int = 1000,
         callTimeout: TimeInterval? = nil,
         readyAfterPrepare: Bool = false,
         delay: Duration? = nil,
         prepareDelay: Duration? = nil) {
        self.prepareDelay = prepareDelay
        self.readyAfterPrepare = readyAfterPrepare
        self.answers = answers
        self.fallback = fallback
        self.isReady = readyAfterPrepare ? false : isReady
        self.displayName = displayName
        self.chunkTargetLength = chunkTargetLength
        self.chunkMinLength = chunkMinLength
        self.callTimeout = callTimeout
        self.delay = delay
    }

    func prepare(reset: Bool, onProgress: (@Sendable (Double) -> Void)?) async {
        prepareCount += 1
        if let prepareDelay { try? await Task.sleep(for: prepareDelay) }
        if readyAfterPrepare { isReady = true }
        onProgress?(1)
    }

    func unload() async {
        unloadCount += 1
        isReady = false
    }

    func warmUp() async { warmUpCount += 1 }

    func respond(system: String, user: String, temperature: Float) async throws -> String {
        recordedSystems.append(system)
        recordedPrompts.append(user)
        if let delay { try await Task.sleep(for: delay) }
        let answer = answers.isEmpty ? fallback : answers.removeFirst()
        guard let answer else { throw fehler ?? StubError.gewollt }
        return answer
    }

    /// Legt fest, welcher Fehler bei einem Fehlschlag geworfen wird.
    func setzeFehler(_ neu: RemoteProviderError?) {
        fehler = neu
    }

    enum StubError: Error { case gewollt }
}

import SwiftUI
import AVFoundation
import UIKit

extension Notification.Name {
    /// Vom App Intent (Action Button / Kurzbefehl) gefeuert: Aufnahme starten.
    static let shoutStartDictation = Notification.Name("shout.startDictation")
}

/// Zustandsmaschine der iOS-App: Aufnahme → WhisperKit → Sprachbefehle →
/// optionales lokales LLM → Korrekturen → Ergebnis in die Zwischenablage.
/// Mobile Besonderheit: Kein Einfügen in fremde Apps (iOS erlaubt das nicht) —
/// das Ergebnis wird automatisch kopiert und in der App angezeigt/geteilt.
@MainActor
final class MobileEngine: ObservableObject {

    enum State: Equatable {
        case loadingModel
        case idle
        case recording
        case working
        case failed(String)
    }

    @Published private(set) var state: State = .loadingModel
    @Published private(set) var level: Float = 0
    @Published private(set) var lastResult: String?
    @Published var asrProgress: Double?
    @Published var formatProgress: Double?
    @Published private(set) var asrLoadingID: String?     // gerade ladendes ASR-Modell
    @Published private(set) var formatLoadingID: String?  // gerade ladendes LLM
    @Published private(set) var transcriberReady = false
    /// Ist das Modell zur Textaufbereitung geladen? Ohne das gibt es kein
    /// Protokoll — der Schalter auf der Dateien-Seite bleibt dann ausgegraut.
    @Published private(set) var formatterReady = false
    /// Die zuletzt gesprochenen Wörter während der Aufnahme (Live-Text).
    @Published private(set) var liveWords: [LiveWord] = []
    @Published var modelNote: String?
    @Published private(set) var failureNeedsSettings = false

    /// Wurde diese Aufnahme von der shout-Tastatur (via shout://dictate) angestoßen?
    /// Dann zeigt der Home-Screen den Hinweis, zurück in die App zu wischen und
    /// „Einfügen" zu tippen.
    @Published var cameFromKeyboard = false
    /// URL-Aufruf kam, bevor die Modelle bereit waren → Aufnahme nachholen.
    private var pendingAutoStart = false

    var activeASR: String { UserDefaults.standard.string(forKey: "asrModel") ?? ModelCatalog.defaultASR }
    var activeFormat: String { UserDefaults.standard.string(forKey: "formatModel") ?? ModelCatalog.defaultFormatting }

    let dictionary = PersonalDictionary()
    let history = DictationHistory()
    let stats = StatsStore()

    private let recorder = AudioRecorder()
    private let transcriber = Transcriber(makeEngine: EngineFactory.speech,
                                              makeFallback: EngineFactory.speechFallback)
    private let formatter = Formatter(makeEngine: EngineFactory.text)

    /// Warteschlange der Datei-Transkriptionen. Teilt sich Modelle und Wörterbuch
    /// mit dem Diktat; serialisiert wird über den Transcriber-actor.
    lazy var fileQueue = FileTranscriptionQueue(
        transcriber: transcriber, formatter: formatter, dictionary: dictionary)

    /// Mitschnitt eines Meetings. Gehört der Engine und nicht der View, damit eine
    /// laufende Aufnahme das Schließen des Fensters übersteht.
    let meetingRecorder = MeetingRecorder()
    private let sounds = SoundCues()
    private let liveCaption = LiveCaption()

    /// Live-Text wie am Mac: Stil „Live-Text“ (Schlüssel `pill.style`) und nur
    /// mit Transcribe 2 Nano auf dem Gerät — alle anderen Erkenner sind dafür zu
    /// langsam oder kosten je Durchgang eine Anfrage.
    private var liveTextWanted: Bool {
        (UserDefaults.standard.string(forKey: "pill.style") ?? "live") == "live"
            && EngineSelection.decide(for: .audio) == .local
            && UserDefaults.standard.string(forKey: "asrModel") == CohereModel.nano.rawValue
    }

    private func stopLiveText() {
        liveCaption.stop()
        liveWords = []
    }

    // iOS-Default: Formatierung AUS — spart den zweiten Modell-Download und
    // Speicher; wer sie will, schaltet sie in den Einstellungen ein.
    var formattingEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "formattingEnabled") as? Bool ?? false }
        set {
            UserDefaults.standard.set(newValue, forKey: "formattingEnabled")
            // Wie am Mac: Mit eingeschalteter Aufbereitung bleibt das Modell
            // geladen. Sonst entlädt der Formatter es nach 10 Minuten Leerlauf,
            // und `format()` gäbe danach still den Rohtext zurück — es lädt
            // (anders als Protokoll und Umformen) nicht selbst nach.
            Task { await formatter.setKeepLoaded(newValue) }
            if newValue { loadFormatterIfNeeded() }
        }
    }

    init() {
        // Erststart: die für DIESES Gerät empfohlenen Modelle als Auswahl setzen
        // (statt des kleinsten Fallbacks) — geladen wird die Empfehlung.
        let d = UserDefaults.standard
        if d.string(forKey: "asrModel") == nil {
            d.set(ModelCatalog.recommendedASR(ramGB: Hardware.physicalMemoryGB).id, forKey: "asrModel")
        }
        if d.string(forKey: "formatModel") == nil {
            d.set(ModelCatalog.recommendedFormatting(ramGB: Hardware.physicalMemoryGB).id, forKey: "formatModel")
        }
        // Erststart: auch diktiert wird in der Systemsprache (wie Mac und Windows).
        if d.string(forKey: "transcriptionLanguage") == nil {
            let system = Locale.preferredLanguages.first ?? Locale.current.identifier
            d.set(system.hasPrefix("de") ? "de" : "en", forKey: "transcriptionLanguage")
        }

        recorder.onLevel = { [weak self] level in
            Task { @MainActor in
                guard let self else { return }
                self.level = self.level * 0.5 + level * 0.5
            }
        }
        recorder.onSilence = { [weak self] in
            guard let self, self.state == .recording else { return }
            self.stopAndProcess()
        }
        NotificationCenter.default.addObserver(forName: .shoutStartDictation, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.requestDictation() }
        }
        loadModels()
    }

    // MARK: - Modelle

    func loadModels() {
        state = .loadingModel
        asrProgress = 0
        asrLoadingID = activeASR
        Task {
            do {
                try await transcriber.load { [weak self] frac in
                    Task { @MainActor in self?.asrProgress = frac }
                }
                await transcriber.warmUp()   // erstes Diktat schon schnell
                transcriberReady = true
                state = .idle
                if pendingAutoStart { pendingAutoStart = false; startRecording() }
            } catch {
                NSLog("shout: Modell-Ladefehler: \(error)")
                state = .failed(Loc.t("Sprachmodell konnte nicht geladen werden. Internet prüfen und erneut versuchen."))
                if cameFromKeyboard { AppGroup.setPhase(.failed) }
            }
            asrProgress = nil
            asrLoadingID = nil
            if formattingEnabled { loadFormatterIfNeeded() }
        }
    }

    private func loadFormatterIfNeeded() {
        Task {
            await formatter.setKeepLoaded(formattingEnabled)
            formatProgress = 0
            formatLoadingID = activeFormat
            await formatter.load { [weak self] frac in
                Task { @MainActor in self?.formatProgress = frac }
            }
            await formatter.warmUp()
            formatProgress = nil
            formatLoadingID = nil
            formatterReady = await formatter.isReady
        }
    }

    /// Modellwechsel (aus den Einstellungen) — nur im Ruhezustand.
    func switchASRModel(to id: String) async {
        guard state == .idle || isFailed else {
            modelNote = Loc.t("Modellwechsel ist nur möglich, wenn gerade nicht aufgenommen wird.")
            return
        }
        modelNote = nil
        let previous = UserDefaults.standard.string(forKey: "asrModel") ?? ModelCatalog.defaultASR
        UserDefaults.standard.set(id, forKey: "asrModel")
        state = .loadingModel
        asrProgress = 0
        asrLoadingID = id
        do {
            try await transcriber.reload { [weak self] frac in
                Task { @MainActor in self?.asrProgress = frac }
            }
            await transcriber.warmUp()
            state = .idle
        } catch {
            UserDefaults.standard.set(previous, forKey: "asrModel")
            try? await transcriber.reload()
            state = .idle
            modelNote = Loc.t("Modell konnte nicht geladen werden (offline?). Vorheriges bleibt aktiv.")
        }
        asrProgress = nil
        asrLoadingID = nil
    }

    func switchFormatModel(to id: String) async {
        guard state == .idle || isFailed else {
            modelNote = Loc.t("Modellwechsel ist nur möglich, wenn gerade nicht aufgenommen wird.")
            return
        }
        modelNote = nil
        UserDefaults.standard.set(id, forKey: "formatModel")
        formatProgress = 0
        formatLoadingID = id
        await formatter.reload { [weak self] frac in
            Task { @MainActor in self?.formatProgress = frac }
        }
        await formatter.warmUp()
        formatProgress = nil
        formatLoadingID = nil
    }

    /// Lädt die Engine eines Schrittes neu, nachdem sich die Anbieter-Einstellung
    /// geändert hat. Wie am Mac: kein Zurückrollen bei Fehlschlag — die
    /// Einstellung ist die Absicht des Nutzers, und ob sie trägt, sagt der
    /// Verbindungstest im Anbieter-Block.
    func reloadEngine(for purpose: EnginePurpose) async {
        guard state == .idle || isFailed else {
            modelNote = Loc.t("Modellwechsel ist nur möglich, wenn gerade nicht aufgenommen wird.")
            return
        }
        modelNote = nil
        switch purpose {
        case .text:
            formatProgress = 0
            await formatter.reload { [weak self] frac in
                Task { @MainActor in self?.formatProgress = frac }
            }
            formatterReady = await formatter.isReady
            formatProgress = nil
        case .audio:
            state = .loadingModel
            asrProgress = 0
            try? await transcriber.reload { [weak self] frac in
                Task { @MainActor in self?.asrProgress = frac }
            }
            asrProgress = nil
            state = .idle
        }
    }

    private var isFailed: Bool { if case .failed = state { return true }; return false }

    // MARK: - Aufnahme

    func toggleRecording() {
        cameFromKeyboard = false   // manueller Start → kein Tastatur-Rückkehr-Hinweis
        switch state {
        case .idle:
            AppGroup.reset()
            startRecording()
        case .recording: stopAndProcess()
        default: break
        }
    }

    /// Von der Tastatur (shout://dictate) oder vom App Intent angestoßen.
    /// Startet sofort, wenn bereit — sonst nach dem Modell-Laden.
    func requestDictation(fromKeyboard: Bool = false) {
        cameFromKeyboard = fromKeyboard
        if fromKeyboard {
            AppGroup.clearPending()
            AppGroup.setPhase(.openingApp)
        }
        switch state {
        case .idle: startRecording()
        case .loadingModel: pendingAutoStart = true
        default:
            if fromKeyboard { AppGroup.setPhase(.failed) }
        }
    }

    func startRecording() {
        guard state == .idle else { return }
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                guard granted else {
                    self.failureNeedsSettings = true
                    self.state = .failed(Loc.t("Kein Mikrofon-Zugriff. Öffne die Einstellungen und erlaube das Mikrofon für shout."))
                    if self.cameFromKeyboard { AppGroup.setPhase(.failed) }
                    return
                }
                self.beginRecording()
            }
        }
    }

    private func beginRecording() {
        failureNeedsSettings = false
        // Ein neuer Versuch darf niemals ein Ergebnis aus einer früheren Sitzung
        // als vermeintlich frisches Keyboard-Diktat stehen lassen.
        AppGroup.clearPending()
        recorder.autoStopEnabled = UserDefaults.standard.bool(forKey: "autoStopEnabled")
        recorder.silenceSeconds = UserDefaults.standard.object(forKey: "silenceSeconds") as? Double ?? 1.5
        do {
            try recorder.start()
            state = .recording
            if liveTextWanted {
                liveCaption.start(recorder: recorder, transcriber: transcriber) { [weak self] words in
                    self?.liveWords = words
                }
            }
            if cameFromKeyboard { AppGroup.setPhase(.recording) }
            sounds.play(.start)
        } catch {
            sounds.play(.error)
            state = .failed(Loc.f("Aufnahme konnte nicht gestartet werden: %@", error.localizedDescription))
            if cameFromKeyboard { AppGroup.setPhase(.failed) }
        }
    }

    func cancelRecording() {
        guard state == .recording else { return }
        stopLiveText()
        _ = recorder.stop()
        state = .idle
        level = 0
        if cameFromKeyboard { AppGroup.setPhase(.cancelled) }
        sounds.play(.error)
    }

    func stopAndProcess() {
        guard state == .recording else { return }
        stopLiveText()
        let samples = recorder.stop()
        level = 0
        sounds.play(.stop)
        state = .working
        if cameFromKeyboard { AppGroup.setPhase(.processing) }
        let useFormatting = formattingEnabled
        let useCommands = UserDefaults.standard.bool(forKey: "speechCommandsEnabled")

        Task {
            defer { if state == .working { state = .idle } }
            guard !samples.isEmpty else {
                failDictation(Loc.t("Keine Aufnahme erkannt. Versuch es erneut."))
                return
            }
            do {
                let raw = try await transcriber.transcribe(samples)
                var output = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !output.isEmpty else {
                    failDictation(Loc.t("Kein gesprochener Inhalt erkannt. Versuch es erneut."))
                    return
                }

                if useCommands { output = SpeechCommands.apply(to: output) }
                if useFormatting {
                    output = await formatter.format(output, bundleID: nil, termHint: dictionary.termHint)
                }
                output = dictionary.applyCorrections(to: output)

                let final = output.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !final.isEmpty else {
                    failDictation(Loc.t("Kein gesprochener Inhalt erkannt. Versuch es erneut."))
                    return
                }

                // iOS-Weg: automatisch in die Zwischenablage (systemweites Einfügen
                // in fremde Apps gibt es auf iOS nicht) UND in die App Group, damit
                // die shout-Tastatur den Text nach dem Zurückwischen einfügen kann.
                UIPasteboard.general.string = final
                AppGroup.setPendingDictation(final)
                lastResult = final
                sounds.play(.done)
                history.add(final, raw: raw)
                let words = final.split(whereSeparator: { $0.isWhitespace }).count
                stats.record(words: words, seconds: Double(samples.count) / 16_000.0)
            } catch {
                NSLog("shout: Verarbeitung fehlgeschlagen: \(error)")
                sounds.play(.error)
                failDictation(Loc.t("Die Verarbeitung ist fehlgeschlagen. Versuch es erneut."))
            }
        }
    }

    private func failDictation(_ message: String) {
        state = .failed(message)
        if cameFromKeyboard { AppGroup.setPhase(.failed) }
    }

    /// Aus dem Fehlerzustand zurück (nach Berechtigungs-/Netzproblem).
    func recover() {
        failureNeedsSettings = false
        if transcriberReady { state = .idle } else { loadModels() }
    }

    // MARK: - Daten-Übertragung (Mac ↔ iPhone)

    /// Schreibt ein Backup (Wörterbuch, Verlauf, Statistiken, Einstellungen) in
    /// eine temporäre Datei und gibt deren URL zum Teilen zurück.
    func exportBundleURL() -> URL? {
        let snapshot = SettingsSnapshot(
            autoStop: UserDefaults.standard.bool(forKey: "autoStopEnabled"),
            silenceSeconds: UserDefaults.standard.object(forKey: "silenceSeconds") as? Double,
            formattingEnabled: UserDefaults.standard.object(forKey: "formattingEnabled") as? Bool,
            voiceProfile: UserDefaults.standard.string(forKey: "voiceProfile")
        )
        let bundle = BackupBundle(dictionary: dictionary.contents, history: history.entries,
                                  stats: stats.data, settings: snapshot)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(bundle) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("shout-backup.json")
        do { try data.write(to: url, options: .atomic); return url } catch { return nil }
    }

    /// Übernimmt ein am Mac (oder iPhone) exportiertes Backup. Ersetzt Wörterbuch,
    /// Verlauf und Statistiken; überträgt die geteilten Einstellungen.
    @discardableResult
    func importBundle(from url: URL) -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return Loc.t("Datei nicht lesbar.") }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let bundle = try? decoder.decode(BackupBundle.self, from: data) else {
            return Loc.t("Ungültige Backup-Datei.")
        }
        let safetyBackupCreated = createSafetyBackup()
        dictionary.replaceContents(bundle.dictionary)
        history.replaceEntries(bundle.history)
        stats.replaceData(bundle.stats)
        if let f = bundle.settings.formattingEnabled { UserDefaults.standard.set(f, forKey: "formattingEnabled") }
        if let vp = bundle.settings.voiceProfile { UserDefaults.standard.set(vp, forKey: "voiceProfile") }
        let result = Loc.f("Importiert: %d Begriffe, %d Diktate.",
                           bundle.dictionary.terms.count, bundle.history.count)
        return safetyBackupCreated
            ? result + " " + Loc.t("Eine Sicherheitskopie der vorherigen Daten wurde lokal gespeichert.")
            : result
    }

    private func createSafetyBackup() -> Bool {
        guard let temporaryURL = exportBundleURL(),
              let data = try? Data(contentsOf: temporaryURL) else { return false }
        let name = "backup-before-import-\(Int(Date().timeIntervalSince1970)).json"
        let destination = StoreIO.directory().appendingPathComponent(name)
        do {
            try data.write(to: destination, options: .atomic)
            return true
        } catch {
            NSLog("shout: Sicherheitskopie vor Import fehlgeschlagen: \(error)")
            return false
        }
    }

    func latestSafetyBackupURL() -> URL? {
        let directory = StoreIO.directory()
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }
        return files
            .filter { $0.lastPathComponent.hasPrefix("backup-before-import-") && $0.pathExtension == "json" }
            .max { lhs, rhs in
                let left = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let right = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return left < right
            }
    }
}

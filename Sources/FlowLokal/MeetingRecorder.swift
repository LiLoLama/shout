import AVFoundation
import Foundation

/// Woher der Ton kommt. Am iPhone gibt es nur das Mikrofon — iOS lässt Apps nicht
/// an den Ton anderer Apps.
enum MeetingSource: String, CaseIterable, Sendable {
    case microphone
    case systemAudio
    case both
}

/// Nimmt ein Meeting auf und schreibt es **direkt in eine Datei**.
///
/// Bewusst getrennt vom `AudioRecorder`: Der ist fürs Diktat gebaut — er sammelt
/// die Samples im Arbeitsspeicher und stoppt bei einer Sprechpause von selbst.
/// Beides ist hier falsch. Eine Stunde Meeting wären als Array rund 230 MB, und
/// eine Denkpause im Gespräch darf die Aufnahme nicht beenden.
///
/// Geschrieben wird AAC in 16 kHz Mono: rund 8 MB pro Stunde und genau das Format,
/// das die Transkription ohnehin braucht. Sobald die Datei liegt, geht sie als ganz
/// normaler Auftrag in die `FileTranscriptionQueue` — es gibt keinen zweiten
/// Verarbeitungsweg.
///
/// Geschrieben wird über den `MeetingFileWriter` in Fragmenten: Stürzt die App
/// ab oder wird sie hart beendet, bleibt die Datei bis auf die letzten Sekunden
/// lesbar und taucht beim nächsten Start wieder in der Liste auf.
@MainActor
final class MeetingRecorder: ObservableObject {

    @Published private(set) var isRecording = false
    /// Läuft der Mitschnitt, ohne dass je ein Ton ankam? Bei Systemton heißt das
    /// fast immer: Die Erlaubnis zur Tonaufnahme fehlt. macOS meldet das nicht —
    /// der Tap liefert einfach Nullen, und ohne diesen Hinweis stünde man nach
    /// einer Stunde vor einer stummen Datei.
    @Published private(set) var noSignal = false
    /// Bei „Beides": Vom Mikrofon kommt nur digitale Stille, obwohl der Ton der
    /// anderen ankommt. Dann steckt das falsche Gerät drin — meist ein virtuelles
    /// wie Loopback —, und die eigene Stimme fehlt im Mitschnitt.
    @Published private(set) var noMicrophone = false
    @Published private(set) var isPaused = false
    /// Aufgenommene Zeit in Sekunden, aus den geschriebenen Frames gerechnet und
    /// nicht aus der Uhr — so zählt eine Pause exakt nicht mit.
    @Published private(set) var duration: TimeInterval = 0
    /// Pegel 0…1 für die Anzeige.
    @Published private(set) var level: Float = 0

    /// Je Aufnahme frisch, damit ein Gerätewechsel sauber greift (wie beim Diktat).
    private var engine = AVAudioEngine()
    private var file: MeetingFileWriter?
    private var url: URL?
    /// Eigene Warteschlange fürs Schreiben: Die Datei-Ausgabe gehört nicht auf den
    /// Audio-Thread, sonst gibt es bei langsamem Speicher Aussetzer in der Aufnahme.
    private let writeQueue = DispatchQueue(label: "shout.meeting.write", qos: .utility)
    private var framesWritten: AVAudioFramePosition = 0
    private var paused = false
    /// Wurde seit dem Start überhaupt ein Ausschlag gemessen?
    private var sawSignal = false
    /// Läuft bei „Beides" ein Mikrofon mit, und kam von ihm schon etwas?
    private var listensToMicrophone = false
    private var sawMicrophoneSignal = false
    /// Name des Mikrofons im Mitschnitt, für den Hinweis.
    private var microphoneName: String?

    #if os(macOS)
    private var tap: Any?
    /// Wandelt die Mono-Samples des Taps ins Dateiformat.
    private var tapConverter: AVAudioConverter?
    private var tapFormat: AVAudioFormat?
    #endif

    private static let sampleRate = 16_000.0

    /// Ordner für Mitschnitte. Sie bleiben liegen, auch nach der Verarbeitung:
    /// Eine Stunde Meeting kann man nicht noch einmal aufnehmen, wenn beim
    /// Transkribieren etwas schiefgeht.
    static func recordingsDirectory() -> URL {
        let dir = recordingsPath
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Nur der Pfad, ohne ihn anzulegen — fürs Nachschauen und Vergleichen. Sonst
    /// entstünde der Ordner auch am Mac, wo es gar keine Mitschnitte gibt.
    private static var recordingsPath: URL {
        StoreIO.directory().appendingPathComponent("Recordings", isDirectory: true)
    }

    /// Alle liegengebliebenen Mitschnitte, neueste zuerst. Grundlage dafür, dass ein
    /// Meeting nach dem Neustart der App noch da ist.
    static func existingRecordings() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: recordingsPath,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles])) ?? []
        return files
            .filter { $0.pathExtension.lowercased() == "m4a" }
            .sorted { modified($0) > modified($1) }
    }

    private static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            ?? .distantPast
    }

    /// Stammt die Datei aus unserem Mitschnitt-Ordner? Nur solche darf die App von
    /// sich aus löschen.
    static func isOwnRecording(_ url: URL) -> Bool {
        url.deletingLastPathComponent().standardizedFileURL
            == recordingsDirectory().standardizedFileURL
    }

    /// „Meeting 2026-08-11 17-42.m4a" — lesbar und ohne Zeichen, die Dateisysteme
    /// oder Freigabe-Dialoge stören (kein Doppelpunkt, kein Schrägstrich).
    static func fileName(for date: Date = Date()) -> String {
        "Meeting \(timestamp(for: date)).m4a"
    }

    /// „2026-08-11 17-42" — auch einzeln gebraucht: Ein automatisch gestarteter
    /// Mitschnitt heißt nach dem Programm, aus dem er kommt („Zoom 2026-08-11 17-42").
    static func timestamp(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH-mm"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }

    // MARK: - Umbenennen

    /// Benennt einen Mitschnitt um und nimmt das gesicherte Transkript mit.
    /// Gibt die neue Adresse zurück — oder die alte, wenn nichts zu tun war oder
    /// das Umbenennen scheiterte. Der Aufrufer arbeitet also immer mit einer
    /// gültigen Datei weiter.
    @discardableResult
    static func rename(_ url: URL, to raw: String) -> URL {
        guard isOwnRecording(url), let name = safeName(raw) else { return url }
        let directory = url.deletingLastPathComponent()
        let ext = url.pathExtension
        // Unveränderter Name ZUERST, vor der Suche nach einem freien Platz: Sonst
        // schöbe die Suche an der Datei selbst vorbei und machte aus „Kickoff"
        // beim zweiten Bestätigen „Kickoff 2".
        guard directory.appendingPathComponent(name).appendingPathExtension(ext) != url else {
            return url
        }
        let target = freeTarget(in: directory, name: name, extension: ext)

        do {
            try FileManager.default.moveItem(at: url, to: target)
        } catch {
            NSLog("shout: Mitschnitt konnte nicht umbenannt werden: \(error)")
            return url
        }
        // Erst nach der Audiodatei: Bleibt die Ablage liegen, wäre das Transkript
        // verwaist — andersherum stünde es neben einer Datei, die es nicht gibt.
        try? FileManager.default.moveItem(at: TranscriptStore.sidecar(for: url),
                                          to: TranscriptStore.sidecar(for: target))
        return target
    }

    /// Freier Platz für den Namen: „Kickoff", sonst „Kickoff 2", „Kickoff 3" …
    /// Zwei Meetings am selben Tag dürfen sich nicht gegenseitig überschreiben.
    static func freeTarget(in directory: URL, name: String, extension ext: String) -> URL {
        let candidate = { (base: String) in
            directory.appendingPathComponent(base).appendingPathExtension(ext)
        }
        var target = candidate(name)
        var suffix = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = candidate("\(name) \(suffix)")
            suffix += 1
        }
        return target
    }

    /// Macht aus einer Eingabe einen brauchbaren Dateinamen: keine Schrägstriche
    /// und Doppelpunkte (die zerlegen Pfade), kein führender Punkt (das wäre eine
    /// versteckte Datei) und nicht endlos lang.
    static func safeName(_ raw: String) -> String? {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for zeichen in ["/", ":", "\\"] {
            name = name.replacingOccurrences(of: zeichen, with: "-")
        }
        while name.hasPrefix(".") { name.removeFirst() }
        name = String(name.prefix(80)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    // MARK: - Steuerung

    /// - Parameter limitedTo: Prozessobjekt (Core Audio), dessen Ton allein
    ///   abgegriffen werden soll. Kommt von der Meeting-Erkennung; ohne Angabe
    ///   wird wie bisher der gesamte Systemton genommen. `UInt32` statt
    ///   `AudioObjectID`, weil diese Datei auch am iPhone übersetzt wird.
    @discardableResult
    func start(source: MeetingSource = .microphone, limitedTo processObject: UInt32? = nil) throws -> URL {
        guard !isRecording else { throw MeetingRecorderError.alreadyRunning }

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        // Bewusst ohne .duckOthers: Bei einem Mitschnitt soll nichts anderes leiser
        // werden. .playAndRecord statt .record, damit die Klang-Signale hörbar bleiben.
        try session.setCategory(.playAndRecord, mode: .default,
                                options: [.defaultToSpeaker, .allowBluetooth])
        try session.setActive(true)
        #endif

        let target = Self.recordingsDirectory().appendingPathComponent(Self.fileName())
        let audioFile = try MeetingFileWriter(url: target, sampleRate: Self.sampleRate, bitRate: 32_000)
        // Das Zielformat kommt vom Schreiber selbst — so passt die Umrechnung
        // garantiert zu dem, was append erwartet.
        let writeFormat = audioFile.format

        file = audioFile
        url = target
        framesWritten = 0
        paused = false
        duration = 0
        level = 0
        sawSignal = false
        noSignal = false
        listensToMicrophone = false
        sawMicrophoneSignal = false
        noMicrophone = false
        microphoneName = nil

        #if os(macOS)
        let microphone = Self.microphoneUID(
            preferred: UserDefaults.standard.string(forKey: "preferredMicUID"),
            available: AudioDevices.inputDevices().map(\.uid))
        #else
        let microphone: String? = nil
        #endif

        do {
            switch source {
            case .microphone:
                try startMicrophone(writeFormat: writeFormat, microphoneUID: microphone)
            case .systemAudio, .both:
                try startSystemAudio(includeMicrophone: source == .both, microphoneUID: microphone,
                                     writeFormat: writeFormat, limitedTo: processObject)
            }
        } catch {
            // Angefangene Datei nicht liegen lassen, sonst taucht ein leerer
            // Mitschnitt in der Liste auf.
            audioFile.cancel()
            file = nil
            url = nil
            try? FileManager.default.removeItem(at: target)
            throw error
        }

        isRecording = true
        isPaused = false
        observeInterruptions()
        watchForSilence()
        return target
    }

    /// Das Mikrofon aus den Einstellungen — dasselbe, das das Diktat nimmt. Nicht
    /// einfach der Standard-Eingang von macOS: Steht dort ein virtuelles Gerät
    /// (Loopback, Teams Audio), fehlt sonst die eigene Stimme im Mitschnitt, und
    /// niemand merkt es, weil der Ton der anderen ja ankommt.
    /// `nil` heißt Standard-Eingang: nichts gewählt, oder das Gerät ist gerade
    /// nicht angeschlossen.
    nonisolated static func microphoneUID(preferred: String?, available: [String]) -> String? {
        guard let preferred, !preferred.isEmpty, available.contains(preferred) else { return nil }
        return preferred
    }

    private func startMicrophone(writeFormat: AVAudioFormat, microphoneUID: String?) throws {
        engine = AVAudioEngine()
        let input = engine.inputNode
        #if os(macOS)
        // Gerät setzen, BEVOR das Format gelesen wird.
        if let microphoneUID,
           let deviceID = AudioDevices.deviceID(forUID: microphoneUID),
           let audioUnit = input.audioUnit {
            var device = deviceID
            AudioUnitSetProperty(audioUnit, kAudioOutputUnitProperty_CurrentDevice,
                                 kAudioUnitScope_Global, 0, &device,
                                 UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        #endif
        let inputFormat = input.inputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: inputFormat, to: writeFormat) else {
            throw MeetingRecorderError.converterFailed
        }
        input.installTap(onBus: 0, bufferSize: 4_096, format: inputFormat) { [weak self] buffer, _ in
            self?.handle(buffer, converter: converter, format: writeFormat)
        }
        engine.prepare()
        try engine.start()
    }

    #if os(macOS)
    private func startSystemAudio(includeMicrophone: Bool, microphoneUID: String?,
                                  writeFormat: AVAudioFormat,
                                  limitedTo processObject: UInt32?) throws {
        guard #available(macOS 14.2, *) else { throw MeetingRecorderError.systemAudioUnsupported }
        let capture = SystemAudioTap()
        try capture.start(includeMicrophone: includeMicrophone,
                          microphoneUID: microphoneUID,
                          onlyProcesses: processObject.map { [$0] } ?? []) { [weak self] samples, microphonePeak in
            self?.handleTap(samples, microphonePeak: microphonePeak)
        }
        listensToMicrophone = includeMicrophone
        microphoneName = capture.microphoneUID.flatMap { uid in
            AudioDevices.inputDevices().first { $0.uid == uid }?.name
        }
        // Format erst NACH dem Start: Die Rate richtet sich nach dem Ausgabegerät.
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                         sampleRate: capture.sampleRate,
                                         channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: format, to: writeFormat) else {
            capture.stop()
            throw MeetingRecorderError.converterFailed
        }
        tapFormat = format
        tapConverter = converter
        tap = capture
    }
    #else
    private func startSystemAudio(includeMicrophone: Bool, microphoneUID: String?,
                                  writeFormat: AVAudioFormat,
                                  limitedTo processObject: UInt32?) throws {
        // iOS lässt Apps nicht an den Ton anderer Apps — es gibt keine API dafür.
        throw MeetingRecorderError.systemAudioUnsupported
    }
    #endif

    /// Meldet nach ein paar Sekunden, wenn nie ein Ausschlag kam. Bei Systemton
    /// fehlt dann fast immer die Erlaubnis zur Tonaufnahme — macOS sagt das nicht,
    /// der Tap liefert einfach Nullen.
    private func watchForSilence() {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard let self, self.isRecording else { return }
            if !self.sawSignal { self.noSignal = true }
            if self.listensToMicrophone, !self.sawMicrophoneSignal { self.noMicrophone = true }
        }
    }

    /// Kam vom Mikrofon etwas? Ein echtes Mikrofon rauscht immer ein wenig (ein
    /// eingebautes im ruhigen Raum um −66 dBFS) — wer nur zuhört, löst also keinen
    /// Hinweis aus. Exakte Nullen liefert nur ein falsches oder virtuelles Gerät.
    nonisolated static func isMicrophoneSignal(_ peak: Float) -> Bool {
        peak > 0.0001
    }

    /// Hinweis unter der Pegelanzeige, wenn etwas nicht ankommt — oder `nil`.
    /// Gar kein Ton geht vor: Dann ist das Mikrofon nicht die Ursache.
    var signalNote: String? {
        if noSignal {
            return Loc.t("Es kommt kein Ton an. Beim Systemton fehlt dann meist die Erlaubnis: Systemeinstellungen → Datenschutz & Sicherheit → Tonaufnahme.")
        }
        if noMicrophone {
            return Loc.f("Vom Mikrofon „%@“ kommt kein Ton — deine Stimme fehlt im Mitschnitt. Wähle unter Aufnahme & Text → Mikrofon ein anderes Gerät.",
                         microphoneName ?? Loc.t("Systemstandard"))
        }
        return nil
    }

    func pause() {
        guard isRecording, !isPaused else { return }
        paused = true
        isPaused = true
    }

    func resume() {
        guard isRecording, isPaused else { return }
        // Nach einer Unterbrechung kann die Session inaktiv sein.
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        if !engine.isRunning { try? engine.start() }
        paused = false
        isPaused = false
    }

    /// Beendet die Aufnahme und gibt die fertige Datei zurück.
    @discardableResult
    func stop() -> URL? {
        guard isRecording else { return nil }
        teardown()
        let finished = url
        // Abschließen erst hinter allem, was schon in der Warteschlange steht:
        // append läuft asynchron. Ab hier kommt nichts mehr dazu, weil write()
        // ohne `file` nichts mehr einreiht.
        let writer = file
        file = nil
        writeQueue.sync { writer?.finish() }
        url = nil
        return finished
    }

    /// Bricht ab und löscht die angefangene Datei.
    func cancel() {
        guard isRecording else { return }
        teardown()
        let started = url
        let writer = file
        file = nil
        writeQueue.sync { writer?.cancel() }
        url = nil
        if let started { try? FileManager.default.removeItem(at: started) }
    }

    private func teardown() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        #if os(macOS)
        if #available(macOS 14.2, *) { (tap as? SystemAudioTap)?.stop() }
        tap = nil
        tapConverter = nil
        tapFormat = nil
        #endif
        noSignal = false
        noMicrophone = false
        isRecording = false
        isPaused = false
        paused = false
        level = 0
        NotificationCenter.default.removeObserver(self)
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    // MARK: - Aufnahme

    /// Läuft auf dem Audio-Thread. Umgerechnet wird hier (der Puffer des Taps gilt
    /// nur für die Dauer des Aufrufs), geschrieben wird auf der eigenen Warteschlange.
    private nonisolated func handle(_ buffer: AVAudioPCMBuffer,
                                    converter: AVAudioConverter,
                                    format: AVAudioFormat) {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1_024
        guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }

        var delivered = false
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            if delivered {
                status.pointee = .noDataNow
                return nil
            }
            delivered = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, converted.frameLength > 0 else { return }

        let peak = Self.peak(of: converted)

        Task { @MainActor [weak self] in
            guard let self, self.isRecording else { return }
            self.level = self.isPaused ? 0 : peak
            if peak > 0.0001 { self.sawSignal = true; self.noSignal = false }
            guard !self.paused else { return }
            self.write(converted)
        }
    }

    #if os(macOS)
    /// Mono-Samples aus dem Systemton-Tap: in einen Puffer packen, umrechnen,
    /// schreiben. Läuft auf dem Audio-Thread des Aggregats.
    private nonisolated func handleTap(_ samples: [Float], microphonePeak: Float?) {
        Task { @MainActor [weak self] in
            guard let self, self.isRecording else { return }
            if let microphonePeak, Self.isMicrophoneSignal(microphonePeak) {
                self.sawMicrophoneSignal = true
                self.noMicrophone = false
            }
            guard let format = self.tapFormat, let converter = self.tapConverter,
                  let source = AVAudioPCMBuffer(pcmFormat: format,
                                                frameCapacity: AVAudioFrameCount(samples.count)),
                  let channel = source.floatChannelData?[0] else { return }
            samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
            source.frameLength = AVAudioFrameCount(samples.count)

            let peak = Self.peak(of: source)
            self.level = self.isPaused ? 0 : peak
            if peak > 0.0001 { self.sawSignal = true; self.noSignal = false }
            guard !self.paused else { return }

            let ratio = converter.outputFormat.sampleRate / format.sampleRate
            let capacity = AVAudioFrameCount(Double(samples.count) * ratio) + 1_024
            guard let converted = AVAudioPCMBuffer(pcmFormat: converter.outputFormat,
                                                   frameCapacity: capacity) else { return }
            var delivered = false
            var error: NSError?
            converter.convert(to: converted, error: &error) { _, status in
                if delivered { status.pointee = .noDataNow; return nil }
                delivered = true
                status.pointee = .haveData
                return source
            }
            guard error == nil, converted.frameLength > 0 else { return }
            self.write(converted)
        }
    }
    #endif

    private func write(_ buffer: AVAudioPCMBuffer) {
        // Die Datei-Referenz HIER greifen, solange wir auf dem Main-Actor sind, und
        // in die Warteschlange mitgeben. Sie von dort aus zu lesen wäre ein Zugriff
        // über Actor-Grenzen hinweg.
        guard let audioFile = file else { return }
        let frames = buffer.frameLength
        writeQueue.async {
            do {
                try audioFile.append(buffer)
            } catch {
                NSLog("shout: Mitschnitt konnte nicht geschrieben werden: \(error)")
            }
        }
        framesWritten += AVAudioFramePosition(frames)
        duration = Double(framesWritten) / Self.sampleRate
    }

    /// `nonisolated`, weil der Aufruf vom Audio-Thread kommt — die Klasse selbst ist
    /// an den Main-Actor gebunden, diese reine Rechnung braucht ihn aber nicht.
    private nonisolated static func peak(of buffer: AVAudioPCMBuffer) -> Float {
        guard let channel = buffer.floatChannelData?[0] else { return 0 }
        var maximum: Float = 0
        for i in 0..<Int(buffer.frameLength) { maximum = max(maximum, abs(channel[i])) }
        // Leicht angehoben, damit normale Sprache die Anzeige gut ausfüllt.
        return min(1, maximum * 2.2)
    }

    // MARK: - Unterbrechungen

    /// Ein eingehender Anruf beendet die Aufnahme sonst still. Stattdessen pausieren
    /// und danach weitermachen — eine Stunde Meeting wegen eines Anrufs zu verlieren
    /// wäre das schlechteste denkbare Verhalten.
    private func observeInterruptions() {
        #if os(iOS)
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(), queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            Task { @MainActor in
                guard let self, self.isRecording else { return }
                switch type {
                case .began:
                    self.pause()
                case .ended:
                    let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                        .map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
                    if options.contains(.shouldResume) { self.resume() }
                @unknown default:
                    break
                }
            }
        }
        #endif
    }
}

enum MeetingRecorderError: LocalizedError {
    case alreadyRunning
    case converterFailed
    case systemAudioUnsupported
    case systemAudioFailed(String)

    var errorDescription: String? {
        switch self {
        case .alreadyRunning: return "Es läuft bereits eine Aufnahme."
        case .converterFailed: return "Die Audio-Umrechnung konnte nicht aufgesetzt werden."
        case .systemAudioUnsupported:
            return "Den Systemton mitzuschneiden braucht macOS 14.2 oder neuer."
        case .systemAudioFailed(let detail):
            return "Der Systemton konnte nicht abgegriffen werden: \(detail)"
        }
    }
}

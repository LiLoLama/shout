import AppKit

/// Steuert „Umformen in jeder App“: öffnet die Leiste unter der Pille (Taste A,
/// Knopf B), wendet Vorlagen und gesprochene Anweisungen an (auch C, das Diktat
/// über einer Markierung) und schreibt das Ergebnis in die App davor zurück.
///
/// Es gibt genau eine Instanz für die ganze Laufzeit; sie besitzt die eine Leiste.
@MainActor
final class RewriteController {

    /// Das zuletzt eingefügte Diktat oder Umform-Ergebnis — für B und für A
    /// ohne Markierung. Gilt nur, solange seit dem Einfügen nichts passiert ist.
    var recent: RecentDictation?

    /// Läuft gerade ein Umformen? Dann startet weder ein zweites noch eine Aufnahme.
    private(set) var isApplying = false
    var isBarOpen: Bool { bar.isOpen }
    /// Gehören 1–9, Leertaste, Esc und ↩ gerade der Leiste? Auch noch einen
    /// Augenblick nach dem Schließen: Sieht ein Tastatur-Monitor die Taste, die
    /// sie geschlossen hat, erst danach, zählt sie sonst als Tippen.
    var barKeysActive: Bool { bar.isOpen || Self.now() - barClosedAt < Self.keyGrace }
    /// Gehört diese Taste gerade der Leiste? Die leere Leiste meldet nur Esc
    /// an — Ziffern, die dann in der App davor landen, sind echtes Tippen.
    func isBarKey(_ keyCode: UInt16) -> Bool {
        barKeysActive && bar.keyCodes.contains(keyCode)
    }
    /// So lange gilt eine eben verbrauchte eigene Taste noch als eigene.
    static let keyGrace: TimeInterval = 0.5

    /// So lange steht „Umformen“ nach einem Diktat an der Pille.
    static let offerSeconds: TimeInterval = 4

    // MARK: - Vom AppDelegate gesetzt

    /// „Sprechen“ in der Leiste: Aufnahme mit dem Ziel `.rewrite` starten.
    var onSpeak: (RewriteSource, String?) -> Void = { _, _ in }
    /// Keine Aufnahme und keine Verarbeitung — die Leiste darf aufgehen, und
    /// die Pille gehört nach dem Umformen wieder dem Ruhezustand.
    var appIsIdle: () -> Bool = { true }
    /// Kurz vor dem Zurückschreiben: Der Korrektur-Beobachter darf das Ergebnis
    /// nicht als Korrektur des Diktats lernen.
    var willWriteBack: () -> Void = {}
    var keepInClipboard: () -> Bool = { false }

    // MARK: - Teile

    private let bar = RewriteBar()
    private let injector: TextInjector
    private let formatter: Formatter
    private let indicator: RecordingIndicator
    private let sounds: SoundCues
    private let toast: LearnedToast
    private let history: DictationHistory
    private let transforms: TransformStore
    private let runner: NoteTransformRunner
    private let settings: RewriteSettings

    /// Worauf die offene Leiste wirkt. `onClose` kommt vor `onPick`/`onSpeak`
    /// und räumt deshalb hier nicht auf; die nächste Leiste überschreibt es.
    private var pending: (source: RewriteSource, bundleID: String?)?
    /// Die Umformen-Taste wartet noch auf ⌘C.
    private var opening = false
    /// Zählt Tippen und Klicken. Eine Markierung gilt beim Zurückschreiben nur,
    /// wenn seit ihrem Lesen nichts davon passiert ist — sonst steht der Cursor
    /// woanders, und das Einfügen ersetzte nicht sie.
    private var activity = 0
    private var activityAtSource = 0
    private var barClosedAt: TimeInterval = -.infinity

    init(injector: TextInjector, formatter: Formatter, indicator: RecordingIndicator, sounds: SoundCues,
         toast: LearnedToast, history: DictationHistory, transforms: TransformStore,
         runner: NoteTransformRunner, settings: RewriteSettings) {
        self.injector = injector
        self.formatter = formatter
        self.indicator = indicator
        self.sounds = sounds
        self.toast = toast
        self.history = history
        self.transforms = transforms
        self.runner = runner
        self.settings = settings

        bar.onPick = { [weak self] item in
            guard let self, let ziel = self.pending else { return }
            self.pending = nil
            Task { await self.apply(instruction: item.instruction, source: ziel.source, bundleID: ziel.bundleID) }
        }
        bar.onClose = { [weak self] in self?.barClosedAt = Self.now() }
        bar.onSpeak = { [weak self] in
            guard let self, let ziel = self.pending else { return }
            self.pending = nil
            self.onSpeak(ziel.source, ziel.bundleID)
        }
    }

    // MARK: - Öffnen

    /// A: Umformen-Taste. Ein zweiter Druck bei offener Leiste schließt sie.
    func openFromKey() {
        if bar.isOpen { bar.close(); return }
        guard !opening, !isApplying, appIsIdle() else { NSSound.beep(); return }
        guard runner.isAvailable else {
            sounds.play(.error)
            toast.showInfo(NoteTransformRunner.message(for: TransformError.noModel))
            return
        }
        let vorne = Self.frontBundleID()
        let markierung = FocusedText.read()
        opening = true
        Task { [weak self] in
            guard let self else { return }
            let quelle = await RewriteFlow.source(
                axSelection: markierung,
                copy: { [injector] in await injector.copySelection() },
                recent: self.recent, now: Self.now(), frontBundleID: vorne)
            self.opening = false
            // Während des Wartens auf ⌘C kann eine Aufnahme begonnen haben.
            guard self.appIsIdle(), !self.isApplying else { return }
            self.show(quelle, bundleID: vorne)
        }
    }

    /// B: Klick auf „Umformen“ an der Pille. Lässt sich das Diktat nicht mehr
    /// sicher wiederfinden (getippt, geklickt, App gewechselt, zu alt), zeigt
    /// die Leiste nur „Nichts zum Umformen markiert“.
    func openForRecent() {
        guard !opening, !isApplying, appIsIdle() else { NSSound.beep(); return }
        let vorne = Self.frontBundleID()
        if let recent, recent.isValid(now: Self.now(), frontBundleID: vorne) {
            show(.recentDictation(text: recent.text), bundleID: vorne)
        } else {
            show(nil, bundleID: vorne)
        }
    }

    func closeBar() { bar.close() }

    private func show(_ quelle: RewriteSource?, bundleID: String?) {
        let pille = indicator.frameOnScreen
        guard let quelle else {
            pending = nil
            bar.show(items: [], header: RewriteBar.Header.nothing, below: pille)
            return
        }
        pending = (quelle, bundleID)
        sourceCaptured()
        let kopf: String
        switch quelle {
        case .selection(let text, _): kopf = RewriteBar.Header.selection(characters: text.count)
        case .recentDictation: kopf = RewriteBar.Header.recentDictation
        }
        bar.show(items: RewriteMenu.items(custom: transforms.custom, lastInstruction: runner.lastInstruction),
                 header: kopf, below: pille)
    }

    // MARK: - Ereignisse von außen

    /// Nach dem Einfügen eines Diktats in eine fremde App: merken und, wenn
    /// eingeschaltet, ein paar Sekunden „Umformen“ an der Pille anbieten.
    func dictationInserted(_ text: String, bundleID: String?) {
        recent = RecentDictation(text: text, bundleID: bundleID, insertedAt: Self.now())
        if settings.pillButtonActive, runner.isAvailable {
            indicator.showOffer(seconds: Self.offerSeconds)
        }
    }

    /// Tippen oder Klicken (nicht die eigenen Tasten von shout.): Der Cursor
    /// kann woanders stehen.
    func userActivity() {
        recent?.invalidate()
        activity &+= 1
    }

    /// Die Markierung für ein Umformen ist eben gelesen (Leiste oder C).
    func sourceCaptured() {
        activityAtSource = activity
    }

    // MARK: - Umformen

    /// Gemeinsamer Kern für Vorlagen, gesprochene Anweisungen und C. Scheitert
    /// das Modell, bleibt der Text, wie er war. Liegt ein Ergebnis vor, geht es
    /// nie verloren: Lässt es sich nicht zurückschreiben, kommt es in die
    /// Zwischenablage, und in den Verlauf kommt es immer.
    func apply(instruction: String, source: RewriteSource, bundleID: String?) async {
        let anweisung = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !anweisung.isEmpty else { return }
        guard !isApplying else { sounds.play(.error); return }
        isApplying = true
        defer {
            isApplying = false
            // Kam der Auftrag aus einer Aufnahme, beendet deren Verarbeitung die Pille.
            if appIsIdle() { indicator.finish() }
        }
        bar.close()
        indicator.showProcessing()

        // Leerraum am Rand (Dreifachklick nimmt den Zeilenumbruch mit) bekommt
        // das Modell nicht; er kommt unverändert um das Ergebnis herum.
        let (vorne, kern, hinten) = NoteTransformRunner.splitWhitespace(source.text)
        guard !kern.isEmpty else { sounds.play(.error); return }
        let ergebnis: String
        do {
            ergebnis = vorne + (try await formatter.transform(kern, instruction: anweisung)) + hinten
        } catch {
            sounds.play(.error)
            toast.showInfo(NoteTransformRunner.message(for: error))
            return
        }
        writeBack(ergebnis, source: source, bundleID: bundleID)
    }

    private func writeBack(_ ergebnis: String, source: RewriteSource, bundleID: String?) {
        // Wie ein Diktat mit dem Original als Rohtext, aber ohne Statistik.
        history.add(ergebnis, raw: source.text)
        willWriteBack()

        // Inzwischen eine andere App vorne: dort nicht hineinschreiben.
        guard Self.frontBundleID() == bundleID, AXIsProcessTrusted() else {
            return toClipboard(ergebnis, failed: true)
        }
        switch source {
        case .selection(_, let editable):
            guard editable else { return toClipboard(ergebnis, failed: false) }
            guard activity == activityAtSource else { return toClipboard(ergebnis, failed: true) }
        case .recentDictation(let text):
            switch RewriteFlow.reselect(text, recent: recent, now: Self.now(), frontBundleID: bundleID,
                                        accessibility: { FocusedText.reselectBeforeCursor(text) }) {
            case .accessibility: break
            case .shiftLeft(let schritte): injector.selectLeft(schritte)
            case .impossible: return toClipboard(ergebnis, failed: true)
            }
        }
        injector.paste(ergebnis, keepInClipboard: keepInClipboard())
        // Das Ergebnis steht jetzt vor dem Cursor: gleich weiter umformbar.
        recent = RecentDictation(text: ergebnis, bundleID: bundleID, insertedAt: Self.now())
        sounds.play(.done)
    }

    /// `failed`: Eigentlich hätte es eingefügt werden sollen.
    private func toClipboard(_ ergebnis: String, failed: Bool) {
        injector.copyPersistent(ergebnis)
        sounds.play(failed ? .error : .done)
        toast.showInfo(Loc.t("Umgeformt – liegt in der Zwischenablage"))
    }

    // MARK: - Hilfen

    /// Dieselbe Uhr wie `NSEvent.timestamp`: monoton, Sprünge der Systemzeit egal.
    private static func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    private static func frontBundleID() -> String? {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }
}

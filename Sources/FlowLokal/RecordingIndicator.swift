import AppKit
import SwiftUI

extension Notification.Name {
    /// Die Pille wurde gezogen — die Einstellungen zeigen die Position an und
    /// müssen davon erfahren.
    static let shoutPillMoved = Notification.Name("shout.pillMoved")
}

/// Schwebende Pille unten am Bildschirm. Fünf Modi:
///  - `.idle`      — nur sichtbar, wenn „Pille immer anzeigen" aktiv ist; klickbar zum Starten.
///  - `.armed`     — nur im Doppeltipp-Modus: der erste Tipp ist da, ein pulsierender
///                   Punkt wartet auf den zweiten. Nimmt keine Klicks an.
///  - `.recording` — pegel-reaktive Wellenform, flankiert von X (abbrechen) und ✓ (absenden).
///  - `.processing`— animierte Welle, bis der fertige Text eingefügt ist.
///  - `.offer`     — nach einem Diktat ein paar Sekunden lang der Knopf „Umformen“.
///
/// Das Panel ist `nonactivating` + akzeptiert den ersten Mausklick, damit Klicks
/// den Tastaturfokus NICHT vom Zielfenster wegnehmen (sonst würde der Text falsch
/// eingefügt).
@MainActor
final class RecordingIndicator {
    enum Mode: Equatable { case idle, armed, recording, processing, offer }

    final class PillModel: ObservableObject {
        @Published var level: Float = 0
        @Published var mode: Mode = .idle
        /// Senkrecht statt waagerecht — hängt davon ab, wo die Pille steht.
        @Published var vertical = false
        /// Wo die Kapsel im Panel klebt. Zählt nur, während das Panel für eine
        /// Bewegung größer ist als die Kapsel: an einer Ecke muss sie an der Ecke
        /// bleiben und in den freien Raum wachsen, statt in die Mitte zu springen.
        @Published var align: Alignment = .center
        /// Fährt die Kapsel zusammen, während das Panel ausblendet.
        @Published var collapsed = false
        /// Kurzer Anlauf: der Körper staucht, bevor er sich dehnt.
        @Published var squash = false
        /// „Bewegung reduzieren" in den Systemeinstellungen — dann ohne Federn,
        /// ohne Puls, nur mit klaren kurzen Übergängen.
        @Published var motionReduced = false
        /// Zeigt die Aufnahme die zuletzt gesprochenen Wörter? Dann ist die
        /// Kapsel breiter und trägt rechts neben den Balken den Live-Text.
        @Published var liveCaption = false
        @Published var words: [LiveWord] = []
        /// Luft rings um die Kapsel im Panel (für den Schein). Wird zusammen mit
        /// der Panel-Position gesetzt, damit die Kapsel dabei nicht springt.
        @Published var outset: CGFloat = 0

        /// Läuft gerade etwas von sich aus? Nur dann braucht die Pille einen
        /// Taktgeber; im Ruhezustand und bei Aufnahme genügen die Datenänderungen.
        var beating: Bool { (mode == .armed || mode == .processing) && !motionReduced }
        var onStart: () -> Void = {}
        var onCancel: () -> Void = {}
        var onSubmit: () -> Void = {}
        var onOffer: () -> Void = {}
    }

    private let model = PillModel()
    private var panel: NSPanel?
    /// Das noch ausblendende Panel. Es hängt am selben Modell wie eine neue
    /// Pille — tauchte in diesen 0,2 s eine auf, spielte es deren
    /// Zustandswechsel sichtbar mit, während es verschwand.
    private var fadingPanel: NSPanel?
    private var persistent = false
    /// Läuft ab, solange „Umformen“ angeboten wird; jeder andere Zustand
    /// bricht ihn ab.
    private var offerTimeout: Task<Void, Never>?

    /// Klick auf „Umformen“ (vom Steuerteil gesetzt).
    var onOffer: () -> Void = {}

    /// Rahmen der Pille auf dem Bildschirm, solange sie zu sehen ist — die
    /// Umformen-Leiste richtet sich danach.
    var frameOnScreen: NSRect? { panel?.frame }

    /// Steht gerade „Umformen“ an der Pille? Dann darf das Ende der Verarbeitung
    /// sie nicht gleich wieder ausblenden.
    var isOffering: Bool { panel != nil && model.mode == .offer }

    init() {
        model.onOffer = { [weak self] in self?.offerTapped() }
        // Bildschirm abgesteckt oder Auflösung geändert: neu setzen. Ohne das
        // bliebe die Pille an einer Stelle, die es nicht mehr gibt.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reposition() }
        }
        // Nach dem Ziehen kann sich die Ausrichtung ändern (Seitenkante ↔ oben/unten).
        NotificationCenter.default.addObserver(
            forName: .shoutPillMoved, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reposition() }
        }
    }

    /// Aktionen der klickbaren Elemente (vom AppDelegate gesetzt).
    func setActions(start: @escaping () -> Void, cancel: @escaping () -> Void, submit: @escaping () -> Void) {
        model.onStart = start
        model.onCancel = cancel
        model.onSubmit = submit
    }

    // MARK: - Modus-Steuerung

    /// Aufnahme läuft: Wellenform + X/✓.
    func show() { model.level = 0; present(.recording) }

    /// Verarbeiten: animierte Welle, bis eingefügt.
    func showProcessing() { present(.processing) }

    /// Ruhezustand: nur bei „immer anzeigen" sichtbar (klickbarer Mic-Button).
    func showIdle() { present(.idle) }

    /// Erster Tipp im Doppeltipp-Modus: wartender Punkt.
    func showArmed() { present(.armed) }

    /// Nach dem Einfügen: „Umformen“ als klickbarer Knopf, nach `seconds`
    /// zurück in den Ruhezustand (bzw. ausgeblendet). Ein neues Diktat oder
    /// jeder andere Zustand beendet das Angebot sofort.
    func showOffer(seconds: TimeInterval) {
        present(.offer)
        offerTimeout = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
            guard !Task.isCancelled, let self, self.model.mode == .offer, self.panel != nil else { return }
            self.finish()
        }
    }

    /// Erst melden, solange die Pille noch als Knopf dasteht — die Leiste
    /// liest gleich `frameOnScreen` —, dann das Angebot beenden, falls der
    /// Steuerteil nicht schon einen anderen Zustand gesetzt hat.
    private func offerTapped() {
        guard model.mode == .offer else { return }
        cancelOffer()
        onOffer()
        if model.mode == .offer, panel != nil { finish() }
    }

    private func cancelOffer() {
        offerTimeout?.cancel()
        offerTimeout = nil
    }

    /// Zeigt einen Zustand — immer in Bewegung. Entsteht die Pille gerade erst,
    /// startet sie klein und poppt auf; stand sie schon da, formt sie sich um.
    private func present(_ mode: Mode) {
        cancelOffer()
        model.motionReduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard panel == nil else { setMode(mode); return }

        // Eine neue Pille muss im Zielzustand entstehen. Vorher stand im Modell
        // noch der letzte Zustand — beim ersten Mal die Mikrofon-Pille, nach
        // einem Diktat die Verarbeiten-Welle — und weil das Panel schon vor dem
        // Umschalten vorne stand, war genau der für einen Moment zu sehen und
        // verwandelte sich dann erst in den wartenden Punkt. Ob man es sah, hing
        // daran, ob dazwischen ein Bild gezeichnet wurde: mal ja, mal nein.
        var instantly = Transaction()
        instantly.disablesAnimations = true
        withTransaction(instantly) {
            model.mode = mode
            model.collapsed = true          // klein — poppt gleich auf
        }
        ensurePanel()

        // Das Aufpoppen erst im nächsten Durchlauf anstoßen. Im selben Aufruf
        // fielen „klein" und „groß" zu einem Wert zusammen und die Bewegung
        // fiele je nach Zeichentakt ganz aus.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel != nil else { return }
            self.model.collapsed = false
        }
    }

    /// Nach Abschluss/Abbruch: idle-Pille zeigen (wenn dauerhaft) oder ausblenden.
    func finish() { persistent ? showIdle() : hide() }

    /// Schaltet den Dauer-Modus um.
    func setPersistent(_ on: Bool) {
        persistent = on
        if on {
            if panel == nil { showIdle() }          // aus dem Nichts einblenden
        } else if model.mode == .idle {
            hide()                                    // nur die reine Idle-Pille ausblenden
        }
    }

    /// Live-Text für die nächste Aufnahme ein- oder ausschalten. Vor `show()`
    /// aufrufen, damit die Kapsel gleich in der richtigen Breite entsteht.
    func setLiveCaption(_ on: Bool) {
        model.liveCaption = on
        model.words = []
    }

    /// Die zuletzt gesprochenen Wörter.
    func updateWords(_ words: [LiveWord]) {
        guard model.liveCaption else { return }
        model.words = words
    }

    /// Neuen Pegel (0…1) einspeisen — geglättet.
    func updateLevel(_ level: Float) {
        // Die Animation hängt am Wert, nicht an der View: So gleitet der Rand
        // mit dem Pegel, ohne der Kapsel ihre Bewegung vorzuschreiben.
        withAnimation(.easeOut(duration: 0.12)) {
            model.level = model.level * 0.5 + level * 0.5
        }
    }

    func hide() {
        cancelOffer()
        guard let panel else { return }
        self.panel = nil
        fadingPanel = panel
        model.collapsed = true            // die Kapsel fährt zusammen (Sache der View)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            panel.animator().alphaValue = 0
        }, completionHandler: { panel.orderOut(nil) })
    }

    // MARK: - Panel

    /// Setzt den Zustand. Wie sich der Körper dabei bewegt, entscheidet die View
    /// anhand der Werte im Modell — hier wird nur die Abfolge getaktet.
    private func setMode(_ mode: Mode) {
        // Reihenfolge ist wichtig: erst das Panel auf die Größe bringen, in der
        // die Bewegung stattfindet, dann den Zustand umschalten. Andernfalls
        // beschneidet das noch kleine Fenster die wachsende Kapsel — genau das
        // ließ sie „fertig erscheinen" statt sich aufzubauen.
        applyLayout(for: mode, from: model.mode)
        let generation = layoutGeneration
        model.collapsed = false

        // Der Start der Aufnahme ist der Moment, der Betonung verdient: kurzer
        // Anlauf, dann dehnt sich der Körper. Alle anderen Wechsel gehen direkt.
        let anticipate = (mode == .recording && model.mode != .recording
                          && panel != nil && !model.motionReduced)
        guard anticipate else { model.mode = mode; return }

        model.squash = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in
            guard let self, self.layoutGeneration == generation else { return }
            self.model.squash = false
            self.model.mode = mode
        }
    }

    private func size(for mode: Mode) -> NSSize {
        let base = baseSize(for: mode)
        // Senkrecht ist dieselbe Pille, nur gekippt. Der Knopf „Umformen“
        // trägt Text und bleibt deshalb immer waagerecht.
        return model.vertical && mode != .offer ? NSSize(width: base.height, height: base.width) : base
    }

    private func baseSize(for mode: Mode) -> NSSize {
        switch mode {
        case .idle:       return NSSize(width: 46, height: 30)
        case .armed:      return NSSize(width: 34, height: 30)
        case .recording:
            // Mehr Platz als die Kapsel braucht: Der Schein am Rand soll
            // nicht an der Fensterkante abgeschnitten werden.
            return model.liveCaption && !model.vertical
                ? NSSize(width: RecordingPill.liveShell.width + 2 * RecordingPill.glowMargin,
                         height: RecordingPill.liveShell.height + 2 * RecordingPill.glowMargin)
                                                        // Pegel-Stil: so schmal wie bisher, nur mit Luft für den Schein.
                : NSSize(width: 111 + 2 * RecordingPill.glowMargin,
                         height: 34 + 2 * RecordingPill.glowMargin)
        case .processing: return NSSize(width: 84, height: 28)
        case .offer:      return NSSize(width: 110, height: 30)
        }
    }

    /// Zählt Moduswechsel, damit das verspätete Nachziehen der Panel-Größe nicht
    /// in einen neueren Wechsel hineinredet.
    private var layoutGeneration = 0

    private func applyLayout(for mode: Mode, from previous: Mode? = nil) {
        guard let panel else { return }
        model.vertical = Self.wantsVertical()
        model.align = Self.alignment()
        let target = size(for: mode)
        layoutGeneration += 1
        let generation = layoutGeneration

        if let previous {
            // Während der Bewegung ist das Panel so groß wie der größere der zwei
            // Zustände — die Bühne für beide. Das Panel ist durchsichtig, das sieht
            // niemand; sichtbar ist nur die Kapsel, die SwiftUI umformt.
            let old = size(for: previous)
            setPanelFrame(NSSize(width: max(old.width, target.width),
                                 height: max(old.height, target.height)), for: mode)
            // Danach auf die Zielgröße nachziehen: ein zu großes Panel bliebe als
            // unsichtbarer Klickfänger neben der Pille liegen.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                guard let self, self.panel != nil, self.layoutGeneration == generation else { return }
                self.setPanelFrame(self.size(for: self.model.mode), for: self.model.mode)
            }
        } else {
            setPanelFrame(target, for: mode)
        }
        // Ohne Buttons (Verarbeiten, Warten auf den zweiten Tipp) → Klicks durchreichen.
        panel.ignoresMouseEvents = (mode == .processing || mode == .armed)
    }

    /// Bringt das Panel auf Größe und Position für `mode`. Bei Aufnahme hat das
    /// Panel rings Luft für den Schein; es rückt um genau diese Luft nach außen,
    /// damit die Kapsel selbst an derselben Stelle bleibt wie in Ruhe.
    private func setPanelFrame(_ s: NSSize, for mode: Mode) {
        guard let panel else { return }
        let outset = mode == .recording ? RecordingPill.glowMargin : 0
        var instantly = Transaction()
        instantly.disablesAnimations = true
        withTransaction(instantly) { model.outset = outset }
        panel.setContentSize(s)
        panel.contentView?.frame = NSRect(origin: .zero, size: s)
        panel.setFrameOrigin(targetOrigin(size: s, outset: outset))
    }

    /// Wohin die Kapsel im Panel gehört — abgeleitet aus der eingestellten Ecke.
    private static func alignment() -> Alignment {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "pillCustom") else { return .center }
        switch d.string(forKey: "pillAnchor") ?? "bottomCenter" {
        case "bottomLeft":  return .bottomLeading
        case "bottomRight": return .bottomTrailing
        case "topLeft":     return .topLeading
        case "topRight":    return .topTrailing
        case "topCenter":   return .top
        default:            return .bottom
        }
    }

    /// Reagiert auf eine geänderte Positions-Voreinstellung (aus den Einstellungen).
    func reposition() {
        guard panel != nil else { return }
        applyLayout(for: model.mode)
    }

    // MARK: - Position (Voreinstellung oder frei gezogen)

    private static let margin: CGFloat = 14

    /// Ziel-Ursprung für die aktuelle Größe: frei gezogener Punkt oder Anker.
    ///
    /// Die freie Position steht **relativ zum Bildschirm** (Anteil 0…1 seiner
    /// sichtbaren Fläche) und nicht als absoluter Punkt. Absolut gespeichert
    /// wanderte die Pille beim Abstecken eines breiten Monitors an den rechten
    /// Rand: „Mitte" eines 3440 Punkt breiten Schirms liegt bei x ≈ 1720, und
    /// diesen Punkt gibt es auf dem eingebauten Display nicht mehr — der Code fand
    /// keinen passenden Bildschirm und klemmte auf den Rand.
    private func targetOrigin(size s: NSSize, outset o: CGFloat) -> NSPoint {
        let d = UserDefaults.standard
        if d.bool(forKey: "pillCustom") {
            let spot = Self.customSpot()
            let vf = spot.screen.visibleFrame
            let center = PillPlacement.center(for: spot.fraction, in: vf)
            // Die Luft für den Schein darf über den Rand ragen, die Kapsel nicht.
            let x = min(max(center.x - s.width / 2, vf.minX - o), vf.maxX - s.width + o)
            let y = min(max(center.y - s.height / 2, vf.minY - o), vf.maxY - s.height + o)
            return NSPoint(x: x, y: y)
        }
        let vf = NSScreen.main?.visibleFrame ?? .zero
        let m = Self.margin - o
        let anchor = d.string(forKey: "pillAnchor") ?? "bottomCenter"
        let x: CGFloat
        switch anchor {
        case "bottomLeft", "topLeft":   x = vf.minX + m
        case "bottomRight", "topRight": x = vf.maxX - s.width - m
        default:                         x = vf.midX - s.width / 2
        }
        let y = anchor.hasPrefix("top") ? (vf.maxY - s.height - m) : (vf.minY + m)
        return NSPoint(x: x, y: y)
    }

    /// Gemerkte freie Position: Bildschirm und Anteil darin.
    static func customSpot() -> (screen: NSScreen, fraction: CGPoint) {
        let d = UserDefaults.standard
        let screen = screen(withID: d.string(forKey: "pillScreen")) ?? NSScreen.main ?? NSScreen.screens[0]
        var fraction = CGPoint(x: d.double(forKey: "pillFracX"), y: d.double(forKey: "pillFracY"))

        // Übergang von den alten, absolut gespeicherten Werten: einmalig umrechnen.
        if d.object(forKey: "pillFracX") == nil, d.object(forKey: "pillCustomX") != nil {
            let old = NSPoint(x: d.double(forKey: "pillCustomX"), y: d.double(forKey: "pillCustomY"))
            let host = NSScreen.screens.first { $0.frame.contains(old) } ?? screen
            fraction = PillPlacement.fraction(of: old, in: host.visibleFrame)
            d.set(Double(fraction.x), forKey: "pillFracX")
            d.set(Double(fraction.y), forKey: "pillFracY")
            d.set(id(of: host), forKey: "pillScreen")
        }
        return (screen, PillPlacement.clamped(fraction))
    }

    /// Merkt sich die Position eines Fensters relativ zu seinem Bildschirm.
    static func rememberSpot(of frame: NSRect) {
        let center = NSPoint(x: frame.midX, y: frame.midY)
        let host = NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main
        guard let host else { return }
        let fraction = PillPlacement.fraction(of: center, in: host.visibleFrame)
        let d = UserDefaults.standard
        d.set(true, forKey: "pillCustom")
        d.set(Double(fraction.x), forKey: "pillFracX")
        d.set(Double(fraction.y), forKey: "pillFracY")
        d.set(id(of: host), forKey: "pillScreen")
    }

    /// Soll die Pille senkrecht stehen? An einer Seitenkante ja, oben oder unten
    /// nein — dort, wo sie am wenigsten Platz wegnimmt.
    static func wantsVertical() -> Bool {
        switch UserDefaults.standard.string(forKey: "pillOrientation") ?? "auto" {
        case "vertical": return true
        case "horizontal": return false
        default: break
        }
        // Feste Anker sitzen alle oben oder unten.
        guard UserDefaults.standard.bool(forKey: "pillCustom") else { return false }
        return PillPlacement.prefersVertical(at: customSpot().fraction)
    }

    private static func id(of screen: NSScreen) -> String {
        String(describing: screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] ?? "")
    }

    private static func screen(withID stored: String?) -> NSScreen? {
        guard let stored, !stored.isEmpty else { return nil }
        return NSScreen.screens.first { id(of: $0) == stored }
    }

    /// Klemmt einen Fenster-Frame auf den sichtbaren Bereich seines Bildschirms.
    static func clampToScreen(_ frame: NSRect) -> NSRect {
        let center = NSPoint(x: frame.midX, y: frame.midY)
        let vf = (NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main)?.visibleFrame ?? frame
        var f = frame
        f.origin.x = min(max(f.origin.x, vf.minX), vf.maxX - f.width)
        f.origin.y = min(max(f.origin.y, vf.minY), vf.maxY - f.height)
        return f
    }

    private func ensurePanel() {
        guard panel == nil else { return }
        // Eine noch ausblendende Pille sofort schließen, statt sie neben der
        // neuen weiterzeichnen zu lassen.
        fadingPanel?.orderOut(nil)
        fadingPanel = nil
        let s = size(for: model.mode)

        let hosting = FirstMouseHostingView(rootView: RecordingPill(model: model))
        hosting.frame = NSRect(origin: .zero, size: s)
        hosting.autoresizingMask = [.width, .height]

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: s),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.contentView = hosting

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            panel.animator().alphaValue = 0.95
        }
        self.panel = panel
        applyLayout(for: model.mode)
    }
}

/// NSHostingView, das (a) den ersten Mausklick akzeptiert (Buttons reagieren im
/// nicht-aktivierenden Panel sofort) und (b) beim Ziehen das Fenster NATIV
/// verschiebt (`performDrag`) — flüssiges Echtzeit-Tracking ohne key/aktives
/// Fenster. Ein reiner Klick (ohne Ziehen) löst `mouseDragged` nicht aus und
/// bleibt damit den SwiftUI-Buttons (Start/✕/✓) vorbehalten.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDragged(with event: NSEvent) {
        // Fixiert: Das Fenster bleibt liegen. Sonst verschiebt ein Klick daneben
        // die Pille ungewollt — wer sie einmal platziert hat, will das nicht.
        guard !UserDefaults.standard.bool(forKey: "pillLocked"), let window else {
            super.mouseDragged(with: event)
            return
        }
        window.performDrag(with: event)   // OS-nativer Drag-Loop bis zum Loslassen
        // Danach: auf den sichtbaren Bereich klemmen und die Position sichern.
        let clamped = RecordingIndicator.clampToScreen(window.frame)
        if clamped != window.frame { window.setFrame(clamped, display: true) }
        RecordingIndicator.rememberSpot(of: clamped)
        NotificationCenter.default.post(name: .shoutPillMoved, object: nil)
    }
}

/// HStack oder VStack, je nach Ausrichtung. Ohne das stünde jedes Layout zweimal
/// im Code, einmal je Richtung.
private struct Stack<Content: View>: View {
    let vertical: Bool
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        if vertical { VStack(spacing: spacing) { content() } }
        else { HStack(spacing: spacing) { content() } }
    }
}

/// Die schwebende Pille: **ein** Körper, textlos. Kein Zustand ersetzt einen
/// anderen — die Kapsel ändert Breite, Höhe und Inhalt, und der Punkt des
/// Wartezustands ist derselbe Balken, der später in der Mitte der Wellenform
/// steht. Deshalb muss beim Start nichts entstehen und nichts vergehen.
private struct RecordingPill: View {
    @ObservedObject var model: RecordingIndicator.PillModel

    private let weights: [CGFloat] = [0.55, 0.78, 0.93, 1.0, 0.93, 0.78, 0.55]
    private var mid: Int { weights.count / 2 }

    private let barW: CGFloat = 2.8       // Dicke eines Balkens
    private let dotW: CGFloat = 8         // Der wartende Punkt ist ein dicker, kurzer Balken
    private let minH: CGFloat = 2
    private let maxH: CGFloat = 20

    /// Kapsel mit Live-Text: so schmal wie möglich, breit genug für drei Wörter.
    static let liveShell = CGSize(width: 232, height: 36)
    /// Luft rings um die Kapsel, damit der Schein weich ausläuft, statt an der
    /// Fensterkante als Rechteck abzubrechen. Gut das Dreifache seines Radius.
    static let glowMargin: CGFloat = 14

    /// Live-Text gibt es nur waagerecht: senkrecht passt kein Wort hinein.
    private var liveLayout: Bool {
        model.liveCaption && model.mode == .recording && !model.vertical
    }

    var body: some View {
        ZStack {
            // Mit Live-Text trägt der Rand den Pegel, die Balken treten ab.
            Stack(vertical: model.vertical, spacing: 2.5) {
                ForEach(weights.indices, id: \.self) { i in bar(i) }
            }
            .opacity(liveLayout ? 0 : 1)
            if liveLayout {
                LiveWordsView(words: model.words, reduced: model.motionReduced)
                    .frame(width: shell.width - 76, height: 22)
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.14).delay(liveTextDelay)),
                        // Beim Ende sofort weg: die Kapsel schrumpft schon.
                        removal: .opacity.animation(.easeOut(duration: 0.06))))
            }
        }
        .frame(width: shell.width, height: shell.height)
        .background { PillShell(shoulder: 6) }
        .overlay { rim }
        .overlay(alignment: model.vertical ? .top : .leading) { cancelButton }
        .overlay(alignment: model.vertical ? .bottom : .trailing) { submitButton }
        .overlay { micButton }
        .overlay { offerButton }
        .environment(\.colorScheme, .dark)
        .scaleEffect(bodyScale)
        // Auch in einer Ecke bleibt Abstand zur Fensterkante — sonst schnitte
        // sie dort den Schein ab.
        .padding(model.outset)
        // Der Körper folgt dem Zustand: Anlauf (Stauchen), dann Dehnen mit
        // leichtem Überschwingen. Reduzierte Bewegung bekommt dieselbe Abfolge
        // ohne Federn — die Zustände bleiben unterscheidbar, es wippt nur nichts.
        .animation(model.motionReduced ? .easeOut(duration: 0.18)
                                       : .spring(response: 0.36, dampingFraction: 0.62),
                   value: model.mode)
        .animation(.easeIn(duration: 0.09), value: model.squash)
        .animation(.easeOut(duration: 0.17), value: model.collapsed)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.align)
    }

    // MARK: - Größe des Körpers

    /// Sichtbare Größe der Kapsel je Zustand, waagerecht gedacht und bei
    /// senkrechter Pille gekippt.
    private var shell: CGSize {
        let base: CGSize
        switch model.mode {
        case .idle:       base = CGSize(width: 40, height: 26)
        case .armed:      base = CGSize(width: 26, height: 26)
        case .recording:  base = liveLayout ? Self.liveShell
                                            : CGSize(width: 111, height: 34)
        case .processing: base = CGSize(width: 84, height: 28)
        case .offer:      base = CGSize(width: 104, height: 28)
        }
        return model.vertical && model.mode != .offer ? CGSize(width: base.height, height: base.width) : base
    }

    /// Der Text kommt erst, wenn die Kapsel sich gedehnt hat.
    private var liveTextDelay: Double { model.motionReduced ? 0 : 0.16 }

    /// Pegel 0…1, etwas angehoben: Sprechen soll den Rand deutlich zum
    /// Leuchten bringen, nicht erst Schreien.
    private var glowLevel: Double { Double(min(1, model.level * 1.6)) }

    /// Der Rand der Kapsel. Mit Live-Text leuchtet er orange und atmet mit der
    /// Lautstärke: in Stille ein ruhiger, schwacher Ring, beim Sprechen ein
    /// heller Saum mit weichem Schein nach außen.
    /// Bei jeder Aufnahme trägt der Rand den Pegel — in beiden Stilen gleich.
    private var rimGlows: Bool { model.mode == .recording }

    ///
    /// Beide Ränder stehen immer da und blenden nur über. Ein Rand, der erst beim
    /// Wechsel eingesetzt wird, wächst nicht mit: SwiftUI zeichnet ihn sofort in
    /// der Endgröße und blendet ihn nur ein, während sich die Kapsel darunter
    /// noch mit der Feder dehnt. Aus demselben Grund trägt der Rand keine eigene
    /// Animation für den Pegel — die überstimmte sonst die Feder des Körpers,
    /// wenn Pegel und Zustand im selben Durchlauf wechseln. Den Pegel animiert
    /// `updateLevel`.
    private var rim: some View {
        let l = glowLevel
        return ZStack {
            Capsule().strokeBorder(Mono.topLight, lineWidth: 0.8)
                .opacity(rimGlows ? 0 : 1)
            LightPipe(shape: Capsule(), line: 1.2 + 0.5 * l, spread: 3 + 3 * l, intensity: 0.45 + 0.55 * l)
                .opacity(rimGlows ? 0.55 + 0.45 * l : 0)
        }
    }

    /// Anlauf und Abgang. Beide bleiben unter 1, damit die Kapsel nie über den
    /// Rand des Panels hinauswächst — das Überschwingen steckt in der Breite.
    private var bodyScale: CGSize {
        if model.collapsed { return CGSize(width: 0.72, height: 0.72) }
        guard model.squash else { return CGSize(width: 1, height: 1) }
        return model.vertical ? CGSize(width: 0.86, height: 0.94)
                              : CGSize(width: 0.94, height: 0.86)
    }

    // MARK: - Die Balken (Punkt, Wellenform, Verarbeiten in einem)

    private func bar(_ i: Int) -> some View {
        // Ein Taktgeber für alles, was von sich aus läuft. Angehalten, sobald
        // nichts pulsiert oder wandert — sonst zeichnete die Dauer-Pille im
        // Ruhezustand für nichts 60 Bilder je Sekunde.
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !model.beating)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let length = self.length(i, at: t)
            let thick = (i == mid && model.mode == .armed) ? dotW : barW
            Capsule().fill(Color.shoutLive)
                .frame(width: model.vertical ? length : thick,
                       height: model.vertical ? thick : length)
                .scaleEffect(pulse(i, at: t))
                .opacity(opacity(i, at: t))
        }
        // Aus der Mitte heraus: der Mittelbalken zuerst, die äußeren folgen.
        .animation(model.motionReduced
                    ? .easeOut(duration: 0.18)
                    : .spring(response: 0.34, dampingFraction: 0.7)
                        .delay(Double(abs(i - mid)) * 0.035),
                   value: model.mode)
        .animation(.easeOut(duration: 0.16), value: model.level)
    }

    /// Länge eines Balkens im aktuellen Zustand.
    private func length(_ i: Int, at t: TimeInterval) -> CGFloat {
        switch model.mode {
        case .idle, .offer:
            return 0
        case .armed:
            return i == mid ? dotW : 0          // nur der Punkt steht
        case .recording:
            let l = CGFloat(model.level)
            // Ruhiger als früher: Die Lautstärke zeigt vor allem der Rand,
            // die Balken schwingen nur noch mit.
            return minH + (maxH * 0.75 - minH) * min(1, l * weights[i])
        case .processing:
            return minH + (maxH * 0.72 - minH) * wave(i, at: t)
        }
    }

    /// Der Puls des Wartezustands — nur der Punkt schlägt, ~1,4-mal je Sekunde
    /// und damit genau einmal im Zeitfenster für den zweiten Tipp.
    private func pulse(_ i: Int, at t: TimeInterval) -> CGFloat {
        guard model.mode == .armed, i == mid, !model.motionReduced else { return 1 }
        return 1.0 + 0.45 * CGFloat((sin(t * 9.0) + 1) / 2)
    }

    private func opacity(_ i: Int, at t: TimeInterval) -> Double {
        switch model.mode {
        case .armed:
            guard i == mid, !model.motionReduced else { return 1 }
            return 0.55 + 0.45 * (1 - Double((sin(t * 9.0) + 1) / 2))
        case .processing:
            return 0.35 + 0.65 * Double(wave(i, at: t))
        default:
            return 1
        }
    }

    /// Durchlaufende Welle des Verarbeiten-Zustands, 0…1.
    private func wave(_ i: Int, at t: TimeInterval) -> CGFloat {
        CGFloat((sin(t * 5.5 - Double(i) * 0.7) + 1) / 2)
    }

    // MARK: - Knöpfe, die an den Rändern der Kapsel mitreiten

    private var cancelButton: some View {
        circleButton(system: "xmark", tint: Color(white: 0.75), action: model.onCancel)
            .help(Loc.t("Abbrechen"))
            .padding(model.vertical ? .top : .leading, 8)
            .modifier(OnlyWhileRecording(mode: model.mode))
    }

    private var submitButton: some View {
        circleButton(system: "checkmark", tint: Color.shoutLive, filled: true, action: model.onSubmit)
            .help(Loc.t("Einfügen"))
            .padding(model.vertical ? .bottom : .trailing, 8)
            .modifier(OnlyWhileRecording(mode: model.mode))
    }

    /// Ruhezustand: derselbe Körper, nur mit Mikrofon — und klickbar wie bisher.
    private var micButton: some View {
        Button(action: model.onStart) {
            Image(systemName: "mic.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.shoutLive)
                .frame(width: 40, height: 26)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(Loc.t("Aufnahme starten"))
        .opacity(model.mode == .idle ? 1 : 0)
        .allowsHitTesting(model.mode == .idle)
        .animation(.easeOut(duration: 0.14), value: model.mode)
    }

    /// Nach dem Diktat: derselbe Körper, gedehnt zum Knopf „Umformen“. Der
    /// Text kommt erst, wenn die Kapsel breit genug ist, und geht als Erstes.
    private var offerButton: some View {
        let on = (model.mode == .offer)
        return Button(action: model.onOffer) {
            HStack(spacing: 5) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.shoutLive)
                Text(Loc.t("Umformen"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(width: 104, height: 28)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(on ? 1 : 0)
        .allowsHitTesting(on)
        .animation(on && !model.motionReduced ? .easeOut(duration: 0.16).delay(0.12)
                                              : .easeOut(duration: 0.11), value: model.mode)
    }

    private func circleButton(system: String, tint: Color, filled: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(filled ? Color.white : tint)
                .frame(width: 22, height: 22)
                .background { PillButtonFace(filled: filled, inset: 1.5) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

/// Zeigt einen Knopf nur während der Aufnahme: er kommt zuletzt, nachdem sich
/// die Kapsel gedehnt hat, und geht als Erstes wieder — hinaus schneller als
/// herein.
private struct OnlyWhileRecording: ViewModifier {
    let mode: RecordingIndicator.Mode

    func body(content: Content) -> some View {
        let on = (mode == .recording)
        return content
            .opacity(on ? 1 : 0)
            .scaleEffect(on ? 1 : 0.5)
            .allowsHitTesting(on)
            .animation(on ? .easeOut(duration: 0.16).delay(0.18)
                          : .easeOut(duration: 0.11), value: mode)
    }
}

/// Die zuletzt gesprochenen Wörter, mittig. Das neueste steht voll da, die
/// älteren treten zurück; zu lange Reihen laufen an den Seiten weich aus.
private struct LiveWordsView: View {
    let words: [LiveWord]
    let reduced: Bool

    var body: some View {
        ZStack {
            if words.isEmpty {
                Text(Loc.t("Ich höre zu …"))
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .transition(.opacity)
            } else {
                ViewThatFits(in: .horizontal) {
                    // Passt die Reihe, steht sie mittig.
                    wordRow.fixedSize()
                    // Zu lang: rechtsbündig, damit das neueste Wort ganz zu
                    // sehen bleibt; links läuft die Reihe weich aus.
                    Color.clear.overlay(alignment: .trailing) { wordRow }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                     .init(color: .black, location: 0.14),
                                     .init(color: .black, location: 1)],
                             startPoint: .leading, endPoint: .trailing))
        .clipped()
        .animation(reduced ? .easeOut(duration: 0.15)
                           : .spring(response: 0.32, dampingFraction: 0.84), value: words)
    }

    private var wordRow: some View {
        HStack(spacing: 4.5) {
            ForEach(Array(words.enumerated()), id: \.element.id) { index, word in
                Text(word.text)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .opacity(index == words.count - 1 ? 1 : 0.5)
                    .lineLimit(1)
                    .fixedSize()
                    .transition(reduced ? .opacity
                                : .asymmetric(insertion: .move(edge: .trailing)
                                                        .combined(with: .opacity),
                                              removal: .opacity))
            }
        }
        .fixedSize()
    }
}

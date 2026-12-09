import AppKit
import SwiftUI

/// Die Umformen-Leiste direkt an der Pille: Vorlagen mit Zahlentasten, die
/// letzte gesprochene Anweisung, „Sprechen“ und Schließen.
///
/// Ein nicht aktivierendes Panel, das nie Schlüsselfenster wird — der Fokus
/// bleibt in der fremden App, deren Text umgeformt wird. Die Tasten kommen
/// über `RewriteBarKeys`, die nur angemeldet sind, solange die Leiste offen
/// ist. Jeder Weg zu (Esc, Klick daneben, App-Wechsel, Auswahl, Sprechen,
/// `close()` von außen) läuft durch `close()` und meldet sie wieder ab; eine
/// liegen gebliebene Anmeldung würde die Ziffern im ganzen System schlucken.
@MainActor
final class RewriteBar {

    /// Ein Eintrag wurde gewählt (Klick, Zahl oder ↩). Die Leiste ist dann
    /// schon zu: `onClose` kam unmittelbar vorher.
    var onPick: (RewriteMenuItem) -> Void = { _ in }
    /// Leertaste (oder Klick auf die Zeile): eigene Anweisung sprechen. Nur
    /// mit etwas zum Umformen. Die Leiste ist schon zu und die
    /// Leertaste wieder frei, `onClose` kam unmittelbar vorher.
    var onSpeak: () -> Void = {}
    /// Genau einmal je `show()`, egal auf welchem Weg die Leiste zugeht —
    /// auch vor `onPick` und `onSpeak`.
    var onClose: () -> Void = {}

    private(set) var isOpen = false
    /// Die Tasten, die die Leiste zuletzt angemeldet hat (siehe `RewriteBarKeys.keyCodes`).
    var keyCodes: Set<UInt16> { keys.keyCodes }

    private let keys: RewriteBarKeys
    private let model = RewriteBarModel()
    /// Das Panel der offenen Leiste. Jede Runde bekommt ein frisches: ein
    /// Panel, dessen `ignoresMouseEvents` einmal gesetzt war, finge auch in
    /// seinem durchsichtigen Rand (Platz für den Schatten) Klicks ab.
    private var panel: NSPanel?
    /// Das noch ausblendende Panel der letzten Runde.
    private var fadingPanel: NSPanel?
    private var mouseMonitor: Any?
    private var appObserver: NSObjectProtocol?
    private var autoClose: Task<Void, Never>?
    /// Zählt Öffnen und Schließen, damit Verspätetes (Ausblenden, Beobachter)
    /// nicht in eine neuere Runde hineinredet.
    private var generation = 0

    /// Ohne Einträge („Nichts zum Umformen markiert“) ist die Leiste nur ein
    /// Hinweis und geht nach dieser Zeit von selbst wieder zu — auch Esc soll
    /// nicht länger als nötig bei shout. hängen.
    static let hintDuration: TimeInterval = 3

    init(keys: RewriteBarKeys? = nil) {
        self.keys = keys ?? .live()
        self.keys.onKey = { [weak self] in self?.handle($0) }
        model.onPick = { [weak self] in self?.pick($0) }
        model.onSpeak = { [weak self] in self?.speak() }
        model.onClose = { [weak self] in self?.close() }
    }

    // MARK: - Öffnen und Schließen

    /// header: „Markierung · 214 Zeichen“ oder „Letztes Diktat“ bzw. „Nichts
    /// zum Umformen markiert“ (dann ohne Einträge). Ist die Leiste schon offen,
    /// wechseln nur Inhalt und Lage — kein zweites `onClose`.
    func show(items: [RewriteMenuItem], header: String, below pillFrame: NSRect?) {
        model.header = header
        model.entries = items.filter { $0.kind != .lastInstruction }
        model.last = items.first { $0.kind == .lastInstruction }
        model.pressedID = nil
        model.motionReduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        let wasOpen = isOpen
        if !wasOpen {
            // Klein und durchsichtig anfangen, aufgeklappt wird gleich danach.
            var instantly = Transaction()
            instantly.disablesAnimations = true
            withTransaction(instantly) { model.shown = false }
        }

        // Eine frische Hosting-View misst den neuen Inhalt sofort richtig;
        // eine vorhandene zöge die Änderung des Modells erst im nächsten
        // Durchlauf nach.
        let hosting = BarHostingView(rootView: RewriteBarView(model: model))
        let size = hosting.fittingSize
        let screen = Self.screen(for: pillFrame)
        let placement = Self.place(size: size, pill: pillFrame, visible: screen.visibleFrame,
                                   inset: RewriteBarView.inset)
        model.opensDownward = placement.downward

        if !wasOpen {
            fadingPanel?.orderOut(nil)
            fadingPanel = nil
        }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        hosting.frame = NSRect(origin: .zero, size: placement.frame.size)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        panel.setFrame(placement.frame, display: true)

        scheduleAutoClose()
        // Ohne Ziel nur Esc: Ein versehentlicher Druck der Umformen-Taste soll
        // nicht drei Sekunden lang das Tippen in der App davor verschlucken.
        // Wechselt eine offene Leiste den Inhalt, wechselt auch der Satz.
        guard !wasOpen else {
            keys.activate(escapeOnly: !model.hasTarget)
            return
        }

        isOpen = true
        generation += 1
        let round = generation
        panel.orderFrontRegardless()
        keys.activate(escapeOnly: !model.hasTarget)
        installWatchers(round: round)

        // Das Aufklappen erst im nächsten Durchlauf anstoßen, sonst fallen
        // „zu“ und „auf“ zu einem Wert zusammen und die Bewegung fiele aus.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isOpen, self.generation == round else { return }
            self.model.shown = true
        }
    }

    /// Meldet die Tasten ab, blendet aus und ruft `onClose` genau einmal.
    func close() {
        guard isOpen else { return }
        isOpen = false
        generation += 1

        keys.deactivate()
        removeWatchers()
        autoClose?.cancel()
        autoClose = nil

        model.shown = false
        if let panel {
            // Während des Ausblendens keine Klicks mehr fangen.
            panel.ignoresMouseEvents = true
            fadingPanel = panel
            self.panel = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self, weak panel] in
                panel?.orderOut(nil)
                if let self, self.fadingPanel === panel { self.fadingPanel = nil }
            }
        }
        onClose()
    }

    // MARK: - Bedienung

    private func handle(_ key: RewriteBarKeys.Key) {
        guard isOpen else { return }
        switch key {
        case .digit(let n):
            if let item = RewriteMenu.item(forDigit: n, in: model.entries) { pick(item) }
        case .enter:
            if let last = model.last { pick(last) }
        case .space:
            speak()
        case .escape:
            close()
        }
    }

    private func pick(_ item: RewriteMenuItem) {
        guard isOpen else { return }
        // Der gewählte Eintrag leuchtet kurz auf, während die Leiste zugeht.
        model.pressedID = item.id
        close()
        onPick(item)
    }

    private func speak() {
        guard isOpen, model.hasTarget else { return }
        close()
        onSpeak()
    }

    private func scheduleAutoClose() {
        autoClose?.cancel()
        autoClose = nil
        guard !model.hasTarget else { return }
        autoClose = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.hintDuration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }

    // MARK: - Klick daneben, App-Wechsel

    private func installWatchers(round: Int) {
        removeWatchers()
        // Ein globaler Monitor sieht nur Klicks, die an andere Apps gehen —
        // Klicks auf die Leiste selbst oder auf die Pille schließen nichts.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == round else { return }
                self.close()
            }
        }
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == round else { return }
                self.close()
            }
        }
    }

    private func removeWatchers() {
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        if let appObserver { NSWorkspace.shared.notificationCenter.removeObserver(appObserver) }
        appObserver = nil
    }

    // MARK: - Panel

    private func makePanel() -> NSPanel {
        let panel = NonKeyPanel(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .statusBar          // wie die Pille
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false           // der Schatten kommt aus SwiftUI
        panel.hidesOnDeactivate = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        return panel
    }

    private static func screen(for pill: NSRect?) -> NSScreen {
        if let pill {
            let center = NSPoint(x: pill.midX, y: pill.midY)
            if let host = NSScreen.screens.first(where: { $0.frame.contains(center) }) { return host }
        }
        return NSScreen.main ?? NSScreen.screens[0]
    }

    // MARK: - Lage (reine Geometrie, testbar)

    struct Placement: Equatable {
        /// Rahmen des Panels, samt Rand für den Schatten.
        let frame: CGRect
        /// Unter der Pille (klappt nach unten auf) oder darüber.
        let downward: Bool
    }

    /// Abstand zwischen Pille und sichtbarer Leiste.
    nonisolated static let gap: CGFloat = 6
    /// Ohne Pille: so weit unter der Oberkante des Bildschirms.
    nonisolated static let topMargin: CGFloat = 40

    /// Wohin die Leiste kommt. `size` ist die Größe des Panels samt `inset`
    /// (Rand für den Schatten); ausgerichtet und geklemmt wird die sichtbare
    /// Fläche darin.
    ///
    /// Steht die Pille in der oberen Hälfte des Bildschirms, hängt die Leiste
    /// darunter, sonst steht sie darüber — die Pille sitzt meist unten, und
    /// dort wäre unter ihr kein Platz. Das gilt für die festen Anker wie für
    /// eine frei gezogene Pille.
    nonisolated static func place(size: CGSize, pill: CGRect?, visible: CGRect, inset: CGFloat) -> Placement {
        let w = max(size.width - 2 * inset, 0)
        let h = max(size.height - 2 * inset, 0)
        var box: CGRect
        let downward: Bool
        if let pill {
            downward = pill.midY >= visible.midY
            box = CGRect(x: pill.midX - w / 2,
                         y: downward ? pill.minY - gap - h : pill.maxY + gap,
                         width: w, height: h)
        } else {
            downward = true
            box = CGRect(x: visible.midX - w / 2, y: visible.maxY - topMargin - h, width: w, height: h)
        }
        box.origin.x = min(max(box.minX, visible.minX), visible.maxX - w)
        box.origin.y = min(max(box.minY, visible.minY), visible.maxY - h)
        return Placement(frame: box.insetBy(dx: -inset, dy: -inset), downward: downward)
    }
}

extension RewriteBar {
    /// Die Kopfzeilen der Leiste.
    @MainActor enum Header {
        static func selection(characters: Int) -> String { Loc.f("Markierung · %d Zeichen", characters) }
        static var recentDictation: String { Loc.t("Letztes Diktat") }
        static var nothing: String { Loc.t("Nichts zum Umformen markiert") }
    }
}

/// Wird nie Schlüssel- oder Hauptfenster: Ein Klick auf einen Eintrag darf der
/// fremden App den Fokus nicht nehmen, sonst landet der umgeformte Text nicht
/// in ihr.
private final class NonKeyPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Nimmt den ersten Klick an — die Einträge reagieren sofort, obwohl shout.
/// nicht vorne ist.
private final class BarHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Ansicht

/// Zustand der Leiste für die Ansicht. Getrennt vom Panel, damit sich die
/// Ansicht auch ohne Fenster zeichnen lässt.
final class RewriteBarModel: ObservableObject {
    @Published var header = ""
    /// Die Vorlagen, ohne die letzte Anweisung.
    @Published var entries: [RewriteMenuItem] = []
    @Published var last: RewriteMenuItem?
    /// Aufgeklappt. Auf- und Zuklappen ist Sache der Ansicht.
    @Published var shown = false
    /// Unter der Pille: wächst von oben. Darüber: von unten.
    @Published var opensDownward = true
    @Published var motionReduced = false
    /// Der eben gewählte Eintrag — leuchtet beim Zuklappen kurz auf.
    @Published var pressedID: String?

    var onPick: (RewriteMenuItem) -> Void = { _ in }
    var onSpeak: () -> Void = {}
    var onClose: () -> Void = {}

    /// Gibt es überhaupt etwas umzuformen? Sonst nur die Kopfzeile.
    var hasTarget: Bool { !entries.isEmpty || last != nil }
}

/// Die Leiste selbst: Graphit wie die Fenster der App, rote Signalfarbe wie
/// die Balken der Pille, Tastenkappen für das, was ohne Maus geht.
private struct RewriteBarView: View {
    @ObservedObject var model: RewriteBarModel

    static let width: CGFloat = 452
    /// Durchsichtiger Rand um die Leiste, damit der Schatten Platz hat.
    static let inset: CGFloat = 16
    private static let columns = 3
    private let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if model.hasTarget {
                Rectangle()
                    .fill(Color.white.opacity(0.07))
                    .frame(height: 1)
                    .padding(.horizontal, 12)
                VStack(alignment: .leading, spacing: 1) {
                    grid
                    if let last = model.last { lastRow(last) }
                    speakRow
                }
                .padding(6)
            }
        }
        .frame(width: Self.width, alignment: .leading)
        .background {
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(Color.shoutPanel.opacity(0.86))
            }
        }
        .overlay(shape.strokeBorder(Color.white.opacity(0.09)))
        .compositingGroup()
        .shadow(color: .black.opacity(0.32), radius: 12, y: 5)
        .environment(\.colorScheme, .dark)
        // Klappt aus der Pille heraus: leicht gestaucht und zur Pille hin
        // versetzt, dann mit einer ruhigen Feder an seinen Platz. Reduzierte
        // Bewegung blendet nur.
        .scaleEffect(scale, anchor: model.opensDownward ? .top : .bottom)
        .offset(y: offset)
        .opacity(model.shown ? 1 : 0)
        .animation(animation, value: model.shown)
        .padding(Self.inset)
    }

    private var scale: CGFloat {
        model.shown || model.motionReduced ? 1 : 0.96
    }

    private var offset: CGFloat {
        guard !model.shown, !model.motionReduced else { return 0 }
        return model.opensDownward ? -6 : 6
    }

    private var animation: Animation {
        if model.motionReduced { return .easeOut(duration: 0.15) }
        return model.shown ? .spring(response: 0.32, dampingFraction: 0.8)
                           : .easeIn(duration: 0.13)
    }

    // MARK: Kopfzeile

    private var header: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.hasTarget ? Color.shoutLive : Color.white.opacity(0.3))
                .frame(width: 6, height: 6)
            Text(model.header)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(model.hasTarget ? 0.9 : 0.72))
                .lineLimit(1)
            Spacer(minLength: 8)
            Button(action: model.onClose) {
                HStack(spacing: 5) {
                    BarKeycap(text: "esc")
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Loc.t("Schließen"))
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 9)
    }

    // MARK: Vorlagen

    private var rows: [[RewriteMenuItem]] {
        stride(from: 0, to: model.entries.count, by: Self.columns).map {
            Array(model.entries[$0 ..< min($0 + Self.columns, model.entries.count)])
        }
    }

    private var grid: some View {
        VStack(spacing: 1) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 2) {
                    ForEach(row) { item in chip(item) }
                    // Kurze letzte Zeile: Platzhalter, damit die Spalten stehen bleiben.
                    ForEach(0 ..< (Self.columns - row.count), id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    }
                }
            }
        }
    }

    private func chip(_ item: RewriteMenuItem) -> some View {
        BarRow(highlighted: model.pressedID == item.id, action: { model.onPick(item) }) {
            HStack(spacing: 6) {
                // Ab dem zehnten Eintrag gibt es keine Zahl mehr — die Kappe
                // bleibt als Lücke, damit die Titel in einer Flucht stehen.
                BarKeycap(text: item.digit.map(String.init) ?? "0")
                    .opacity(item.digit == nil ? 0 : 1)
                Text(item.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    // MARK: Letzte Anweisung, Sprechen

    private func lastRow(_ item: RewriteMenuItem) -> some View {
        // Mehrzeilige Anweisungen in eine Zeile legen; den Rest kürzt die Zeile.
        let flat = item.instruction
            .components(separatedBy: .newlines)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return BarRow(highlighted: model.pressedID == item.id, action: { model.onPick(item) }) {
            HStack(spacing: 6) {
                BarKeycap(text: "↩")
                Text(Loc.f("Letzte Anweisung: „%@“", flat))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private var speakRow: some View {
        BarRow(highlighted: false, action: model.onSpeak) {
            HStack(spacing: 6) {
                BarKeycap(text: "␣")
                Text(Loc.t("Sprechen: eigene Anweisung"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "mic.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.shoutLive.opacity(0.85))
                    .padding(.trailing, 2)
            }
        }
    }
}

/// Eine Zeile oder Zelle der Leiste: klickbar, mit sanfter Fläche beim
/// Überfahren, beim Drücken und für den eben gewählten Eintrag.
private struct BarRow<Label: View>: View {
    let highlighted: Bool
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            label()
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(BarRowStyle(highlighted: highlighted, hovered: hovered))
        .onHover { hovered = $0 }
    }
}

private struct BarRowStyle: ButtonStyle {
    let highlighted: Bool
    let hovered: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(fill(pressed: configuration.isPressed))
            )
            .animation(.easeOut(duration: 0.1), value: hovered)
    }

    private func fill(pressed: Bool) -> Color {
        if highlighted { return Color.shoutLive.opacity(0.28) }
        if pressed { return Color.white.opacity(0.13) }
        return hovered ? Color.white.opacity(0.07) : .clear
    }
}

/// Kleine Tastenkappe: Ziffer, ↩, ␣ oder „esc“.
private struct BarKeycap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Color.white.opacity(0.72))
            .padding(.horizontal, 4)
            .frame(minWidth: 18, minHeight: 18)
            .background(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color.white.opacity(0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08))
            )
    }
}

import SwiftUI

/// „Pille“: oben die echte Pille in Aufnahme, so wie sie mit den gewählten
/// Einstellungen aussieht; darunter Stil, Position und Verhalten.
struct PillSettingsView: View {
    @ObservedObject var history: DictationHistory
    let openHistory: () -> Void
    var onPersistentPillChanged: (Bool) -> Void = { _ in }
    var onPillPositionChanged: () -> Void = {}

    @AppStorage("persistentPill") private var persistentPill = false
    @AppStorage("pillAnchor") private var pillAnchor = "bottomCenter"
    @AppStorage("pillCustom") private var pillCustom = false
    /// Fixiert: Die Pille lässt sich nicht mehr aus Versehen verschieben.
    @AppStorage("pillLocked") private var pillLocked = false
    @AppStorage("pill.style") private var pillStyle = "live"
    @AppStorage("pillOrientation") private var pillOrientation = "auto"

    var body: some View {
        MonolithPage {
            PillPreviewStage(live: pillStyle == "live", vertical: pillOrientation == "vertical")

            HStack(alignment: .top, spacing: 14) { cards }
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 10) {
                EngravedLabel(text: Loc.t("Verlauf"))
                if let latest = history.entries.first {
                    Button(action: openHistory) {
                        HStack(spacing: 12) {
                            Text(latest.text).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Mono.inkMuted)
                        }
                        .padding(14).sculptedWell(radius: 11)
                    }
                    .buttonStyle(.plain)
                } else {
                    EmptyWell(text: Loc.t("Noch keine Diktate"))
                }
            }
            .padding(16).background { TrayWell(radius: 20) }
        }
        .onChange(of: persistentPill) { _, newValue in onPersistentPillChanged(newValue) }
    }

    @ViewBuilder private var cards: some View {
        styleCard
        positionCard
        behaviourCard
    }

    // MARK: - Stil

    private var styleCard: some View {
        MonolithCard {
            VStack(alignment: .leading, spacing: 14) {
                EngravedLabel(text: Loc.t("Stil"))
                VStack(alignment: .leading, spacing: 8) {
                    styleKey("live", Loc.t("Live-Text"))
                    styleKey("level", Loc.t("Pegel"))
                }
                Text(pillStyle == "live" ? Loc.t("Zeigt die letzten Wörter. Nur mit Transcribe 2 Nano.")
                                         : Loc.t("Nur die Lautstärke, ohne Text."))
                    .font(.system(size: 11.5)).foregroundStyle(Mono.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func styleKey(_ tag: String, _ title: String) -> some View {
        Button { pillStyle = tag } label: {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(TactileKeycapButtonStyle(active: pillStyle == tag))
    }

    // MARK: - Position

    private static let anchors: [(String, Alignment)] = [
        ("topLeft", .topLeading), ("topCenter", .top), ("topRight", .topTrailing),
        ("bottomLeft", .bottomLeading), ("bottomCenter", .bottom), ("bottomRight", .bottomTrailing),
    ]

    private var positionCard: some View {
        MonolithCard {
            VStack(alignment: .leading, spacing: 14) {
                EngravedLabel(text: Loc.t("Position"))
                // Der Bildschirm im Kleinen: sechs Plätze für die Pille.
                ZStack {
                    ForEach(Self.anchors, id: \.0) { tag, alignment in
                        anchorPad(tag)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
                    }
                }
                .padding(9)
                .frame(height: 104)
                .frame(maxWidth: .infinity)
                .sculptedWell(radius: 10)
                .help(Loc.t("Wähle eine Ecke — oder zieh die Pille einfach mit der Maus an eine beliebige Stelle."))
                Text(pillCustom ? Loc.t("Frei verschoben") : Loc.t("Oder die Pille mit der Maus ziehen."))
                    .font(.system(size: 11.5)).foregroundStyle(pillCustom ? Mono.ink : Mono.inkMuted)
                Spacer(minLength: 0)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func anchorPad(_ tag: String) -> some View {
        let active = !pillCustom && pillAnchor == tag
        return Button {
            pillAnchor = tag
            pillCustom = false
            onPillPositionChanged()
        } label: {
            Capsule()
                .fill(active ? Mono.accent : Color(white: 0.30))
                .frame(width: 26, height: 9)
                .padding(6)
                .background { if active { KeycapSurface(radius: 7) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(Self.anchorName(tag)))
    }

    private static func anchorName(_ tag: String) -> String {
        switch tag {
        case "bottomLeft": return Loc.t("Unten links")
        case "bottomRight": return Loc.t("Unten rechts")
        case "topCenter": return Loc.t("Oben Mitte")
        case "topLeft": return Loc.t("Oben links")
        case "topRight": return Loc.t("Oben rechts")
        default: return Loc.t("Unten Mitte")
        }
    }

    // MARK: - Verhalten

    private var behaviourCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            EngravedLabel(text: Loc.t("Verhalten"))
                .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 4)
            compactRow(Loc.t("Immer zeigen"),
                       tip: Loc.t("Zeigt die Aufnahme-Pille dauerhaft am Bildschirmrand — per Klick starten, mit ✕/✓ abbrechen oder einfügen.")) {
                MonoSwitch(isOn: $persistentPill)
            }
            ConsoleDivider()
            compactRow(Loc.t("Fixieren"),
                       tip: Loc.t("Verhindert das Verschieben mit der Maus. Praktisch, wenn sie einmal richtig sitzt — ein Klick daneben rückt sie dann nicht mehr weg.")) {
                MonoSwitch(isOn: $pillLocked)
            }
            ConsoleDivider()
            VStack(alignment: .leading, spacing: 8) {
                Text(Loc.t("Ausrichtung")).font(.system(size: 13, weight: .medium)).foregroundStyle(Mono.ink)
                MonolithPicker(selection: Binding(get: { pillOrientation },
                                                  set: { pillOrientation = $0; onPillPositionChanged() }),
                               options: [("auto", Loc.t("Automatisch")),
                                         ("horizontal", Loc.t("Waagerecht")),
                                         ("vertical", Loc.t("Senkrecht"))],
                               minWidth: 130)
            }
            .help(Loc.t("„Automatisch“ stellt sie an einer Seitenkante senkrecht und oben oder unten waagerecht — dort, wo sie am wenigsten Platz wegnimmt."))
            .padding(.horizontal, 18).padding(.vertical, 12)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { MonolithSurface(radius: 16) }
    }

    private func compactRow<T: View>(_ title: String, tip: String, @ViewBuilder trailing: () -> T) -> some View {
        HStack {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Mono.ink)
            Spacer(minLength: 8)
            trailing()
        }
        .help(tip)
        .padding(.horizontal, 18).padding(.vertical, 10)
    }
}

/// Die Pille in Aufnahme, groß in einer kapselförmigen Mulde mit Fassung.
/// Eigens gezeichnet (nicht die vergrößerte Pille), damit Schrift und Schein
/// scharf bleiben; Aufbau wie die echte: ✕ links, Wörter oder Pegel, ✓ rechts.
/// Der Pegel ist erfunden (sprechähnlich) und steht bei reduzierter Bewegung still.
private struct PillPreviewStage: View {
    let live: Bool
    let vertical: Bool

    @State private var level: Double = 0.3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 15) {
            EngravedLabel(text: Loc.t("Live-Vorschau während der Aufnahme"))
            HeroPill(level: level, live: live && !vertical, vertical: vertical)
                // Die Röhre strahlt in ihrer eigenen Form auf den Beckenboden:
                // dicht an der Pille am hellsten, nach kurzem Weg verlaufen.
                .background {
                    Capsule()
                        .stroke(Mono.accent.opacity(0.20 + 0.20 * level), lineWidth: 16)
                        .blur(radius: 16)
                        .padding(-4)
                        .allowsHitTesting(false)
                }
        }
            .multilineTextAlignment(.center)
            .padding(.horizontal, vertical ? 20 : 54)
            .padding(.top, vertical ? 46 : 26)
            .padding(.bottom, vertical ? 46 : 48)
            .frame(maxWidth: vertical ? 250 : 602)
            .background {
                ZStack {
                    MoldedBasin()
                    // Die Innenwand des Beckens fängt dort Licht, wo sie der Pille
                    // gegenübersteht — entlang ihrer Länge, zu den Enden hin weniger.
                    Capsule().inset(by: 9)
                        .strokeBorder(Mono.accent.opacity(0.10 + 0.10 * level), lineWidth: 20)
                        .blur(radius: 9)
                        .clipShape(Capsule().inset(by: 9))
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                                     .init(color: .white, location: 0.3),
                                                     .init(color: .white, location: 0.7),
                                                     .init(color: .clear, location: 1)],
                                             startPoint: vertical ? .top : .leading,
                                             endPoint: vertical ? .bottom : .trailing))
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(Loc.t("Live-Vorschau während der Aufnahme")))
            .task(id: reduceMotion) { await speak() }
    }

    /// Ein Pegel, der wie Sprechen aussieht: Silben als schnelle Wellen, Sätze
    /// als langsame, dazwischen kurze Pausen.
    private func speak() async {
        guard !reduceMotion else { level = 0.35; return }
        var t = 0.0
        while !Task.isCancelled {
            t += 0.07
            let syllable = 0.5 + 0.5 * sin(t * 9.0) * sin(t * 3.1 + 1)
            let phrase = max(0, sin(t * 0.9))
            let jitter = Double.random(in: 0...0.12)
            withAnimation(.easeOut(duration: 0.12)) {
                level = min(1, 0.12 + 0.55 * syllable * phrase + jitter * phrase)
            }
            try? await Task.sleep(for: .milliseconds(70))
        }
    }
}

private struct HeroPill: View {
    let level: Double
    let live: Bool
    let vertical: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let weights: [CGFloat] = [0.55, 0.78, 0.93, 1.0, 0.93, 0.78, 0.55]

    var body: some View {
        ZStack {
            PillShell(shoulder: 22)
            LightPipe(shape: Capsule(), line: 3.4 + level, spread: 19, intensity: 0.85 + level * 0.3)

            content
            Stack(vertical: vertical) {
                roundButton(icon: "xmark", filled: false)
                Spacer()
                roundButton(icon: "checkmark", filled: true)
            }
            .padding(vertical ? 12 : 22)
        }
        .frame(maxWidth: vertical ? 76 : (live ? .infinity : 270))
        .frame(height: vertical ? 250 : 118)
        .shadow(color: .black.opacity(0.5), radius: 10, y: 6)
        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.8), value: live)
        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.8), value: vertical)
    }

    @ViewBuilder private var content: some View {
        if live {
            HStack(spacing: 6) {
                Text("das").foregroundStyle(Color(white: 0.48))
                Text("klappt").foregroundStyle(Color(white: 0.62))
                Text("heute").foregroundStyle(Mono.ink).fontWeight(.semibold)
            }
            .font(.system(size: 32, weight: .medium))
            .lineLimit(1).minimumScaleFactor(0.70)
            .padding(.horizontal, 82)
            .transition(.opacity)
        } else {
            Stack(vertical: vertical, spacing: 5) {
                ForEach(weights.indices, id: \.self) { i in
                    Capsule()
                        .fill(Mono.ink.opacity(0.92))
                        .frame(width: vertical ? 4 + 34 * weights[i] * max(0.12, level) : 5,
                               height: vertical ? 5 : 4 + 34 * weights[i] * max(0.12, level))
                }
            }
            .transition(.opacity)
        }
    }

    private func roundButton(icon: String, filled: Bool) -> some View {
        ZStack {
            PillButtonFace(filled: filled, inset: 4)
            Image(systemName: icon).font(.system(size: 19, weight: .semibold))
                .foregroundStyle(filled ? .white : Mono.ink.opacity(0.9))
        }
        .frame(width: 48, height: 48)
    }
}

/// Waagerecht oder senkrecht, je nach Ausrichtung.
private struct Stack<Content: View>: View {
    var vertical: Bool
    var spacing: CGFloat = 0
    @ViewBuilder var content: Content
    var body: some View {
        if vertical { VStack(spacing: spacing) { content } } else { HStack(spacing: spacing) { content } }
    }
}

import AppKit
import SwiftUI

// „Sculpted Monolith“: mattes, schweres Gehäuse wie bei hochwertiger
// Audio-Hardware. Drei Höhen: kaum erhabene Karten, tief gefräste Mulden und
// physische Tasten. Vermillion markiert nur, was an ist (LED, Schalter); echten
// Schein gibt es allein bei den Bühnen (Pille, Aufnahmeknopf).

enum Mono {
    static let window = Color(red: 0.194, green: 0.205, blue: 0.218)
    static let windowLow = Color(red: 0.125, green: 0.131, blue: 0.141)
    static let sidebar = Color(red: 0.133, green: 0.140, blue: 0.147)
    static let raisedTop = Color(red: 0.205, green: 0.216, blue: 0.231)
    static let raisedBottom = Color(red: 0.145, green: 0.152, blue: 0.164)
    static let well = Color(red: 0.125, green: 0.132, blue: 0.143)
    static let keyTop = Color(red: 0.253, green: 0.263, blue: 0.278)
    static let keyBottom = Color(red: 0.169, green: 0.177, blue: 0.190)
    static let ink = Color(white: 0.94)
    static let inkMuted = Color(red: 0.67, green: 0.68, blue: 0.70)
    static let inkFaint = Color(red: 0.60, green: 0.61, blue: 0.63)
    static let accent = Color.shoutLive
    static let accentHot = Color(red: 1, green: 0.48, blue: 0.21)
    static let warn = Color(red: 0.95, green: 0.70, blue: 0.20)

    static let raised = LinearGradient(colors: [raisedTop, raisedBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let key = LinearGradient(colors: [keyTop, keyBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let page = LinearGradient(colors: [window, windowLow], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let topLight = LinearGradient(colors: [.white.opacity(0.20), .white.opacity(0.065), .black.opacity(0.34)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)
    static let lowerLip = LinearGradient(colors: [.black.opacity(0.45), .clear, .white.opacity(0.16)],
                                         startPoint: .top, endPoint: .bottom)
}

/// Einmal erzeugte, feine Körnung. Die Kachel bleibt beim Skalieren und Animieren ortsfest.
private enum GraphiteGrain {
    static let paint: ImagePaint = {
        let side = 96
        var state: UInt32 = 31337
        let pixels = (0..<(side * side)).map { _ -> UInt8 in
            state = state &* 1664525 &+ 1013904223
            return UInt8(state >> 24)
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let tile = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8,
                           bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        return ImagePaint(image: Image(decorative: tile, scale: 2), scale: 1)
    }()
}

extension View {
    func graphiteGrain<S: Shape>(in shape: S) -> some View {
        overlay { shape.fill(GraphiteGrain.paint).blendMode(.softLight).opacity(0.027).allowsHitTesting(false) }
    }
}

/// Mehrlagiger Schein — nur für die Bühnen (Pille, Aufnahmeknopf).
struct Bloom: ViewModifier {
    var strength: Double = 1
    var radius: CGFloat = 10
    func body(content: Content) -> some View {
        content
            .shadow(color: Mono.accent.opacity(0.85 * strength), radius: radius * 0.25)
            .shadow(color: Mono.accent.opacity(0.55 * strength), radius: radius * 0.7)
            .shadow(color: Mono.accent.opacity(0.30 * strength), radius: radius * 1.6)
    }
}

extension View {
    func bloom(_ strength: Double = 1, radius: CGFloat = 10) -> some View {
        modifier(Bloom(strength: strength, radius: radius))
    }
}

// MARK: - Flächen

/// Erhabene Karte: matter Verlauf, feine Lichtkante oben, weicher Schatten.
struct MonolithCard<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { MonolithSurface(radius: 16) }
    }
}

/// Die Fläche der Karte allein — für Bausteine, die ihren Inhalt selbst anordnen.
struct MonolithSurface: View {
    var radius: CGFloat = 16
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        shape.fill(Mono.raised)
            .graphiteGrain(in: shape)
            .overlay(shape.strokeBorder(Mono.topLight, lineWidth: 1.25))
            .compositingGroup()
            .shadow(color: .black.opacity(0.33), radius: 2, y: 2)
            .shadow(color: .black.opacity(0.32), radius: 7, x: 2, y: 6)
    }
}

/// In das Gehäuse gefräste Mulde: dunkler, mit Innenschatten oben und einer
/// Lichtkante an der unteren Lippe.
struct SculptedWell<S: InsettableShape>: View {
    let shape: S
    var radius: CGFloat? = nil
    var depth: Double = 1

    var body: some View {
        shape.fill(Mono.well)
            .graphiteGrain(in: shape)
            .overlay(MoldedBevel(radius: radius, width: 8, light: 0.032 * depth, dark: 0.52 * depth, inverted: true))
            .overlay(shape.strokeBorder(Mono.lowerLip, lineWidth: 1.1))
            .allowsHitTesting(false)
    }
}

extension SculptedWell where S == RoundedRectangle {
    init(radius: CGFloat, depth: Double = 1) {
        self.init(shape: RoundedRectangle(cornerRadius: radius, style: .circular), radius: radius, depth: depth)
    }
}

/// Profil einer gerundeten Kante bei Streiflicht von links oben. Die vier
/// Eckstücke behalten ihre Größe; nur die geraden Strecken werden gedehnt.
private struct BevelProfile {
    let radius: Int
    let width: Int
    let light: Double
    let dark: Double
    let recessed: Bool

    var cap: Int { max(radius, width) }

    func image() -> CGImage {
        // Zwei Pixel pro Punkt; genau ein Punkt in der Mitte ist dehnbar.
        let side = cap * 4 + 2
        let half = Double(side) / 4
        let corner = Double(radius)
        var rgba = [UInt8](repeating: 0, count: side * side * 4)
        for y in 0..<side {
            for x in 0..<side {
                let px = (Double(x) + 0.5) / 2 - half
                let py = (Double(y) + 0.5) / 2 - half
                let qx = abs(px) - (half - corner)
                let qy = abs(py) - (half - corner)
                let arc = hypot(max(0, qx), max(0, qy))
                let inside = corner - arc - min(0, max(qx, qy))
                guard inside >= -0.25, inside < Double(width) else { continue }
                // Normale auf dem Kreisbogen bzw. der nächsten geraden Seite.
                let nx = arc > 0 ? max(0, qx) / arc : (qx > qy ? 1.0 : 0.0)
                let ny = arc > 0 ? max(0, qy) / arc : (qx > qy ? 0.0 : 1.0)
                let incidence = nx * (px < 0 ? 0.46 : -0.46) + ny * (py < 0 ? 0.89 : -0.89)
                let facing = recessed ? -incidence : incidence
                let falloff = pow(1 - max(0, inside) / Double(width), 2)
                let coverage = min(1, max(0, (inside + 0.25) * 2))
                let alpha = UInt8(min(255, 255 * abs(facing) * (facing > 0 ? light : dark) * falloff * coverage))
                let index = 4 * (y * side + x)
                if facing > 0 { rgba[index] = alpha; rgba[index + 1] = alpha; rgba[index + 2] = alpha }
                rgba[index + 3] = alpha
            }
        }
        let data = CGDataProvider(data: Data(rgba) as CFData)!
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}

struct MoldedBevel: View {
    /// Ohne Vorgabe schließt die Rundung als Halbkreis (Pille oder Knopf).
    var radius: CGFloat? = nil
    var width: CGFloat
    var light: Double
    var dark: Double
    var inverted = false

    private static let tiles: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 12 * 1024 * 1024
        return cache
    }()

    var body: some View {
        GeometryReader { geo in
            let limit = max(1, Int((min(geo.size.width, geo.size.height) - 1) / 2))
            let profile = BevelProfile(radius: min(limit, Int(radius ?? CGFloat(limit))),
                                       width: min(limit, max(1, Int(width))), light: light, dark: dark, recessed: inverted)
            let cap = CGFloat(profile.cap)
            Image(decorative: Self.tile(profile), scale: 2)
                .resizable(capInsets: EdgeInsets(top: cap, leading: cap, bottom: cap, trailing: cap))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func tile(_ profile: BevelProfile) -> CGImage {
        let key = "\(profile.radius)/\(profile.width)/\(profile.light)/\(profile.dark)/\(profile.recessed)" as NSString
        if let image = tiles.object(forKey: key) { return image }
        let image = profile.image()
        tiles.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}

/// Diffusor mit nach außen abfallendem Lichtsaum und schmalem, hellem Kern.
struct LightPipe<S: InsettableShape>: View {
    let shape: S
    var line: CGFloat
    var spread: CGFloat
    var intensity: Double = 1

    private static var bands: [Int] { Array((1...18).reversed()) }

    /// Aus Formen statt aus einem Canvas: Eine Form baut ihren Pfad in jedem Bild
    /// einer Animation für die gerade gültige Größe neu und hält so exakt mit dem
    /// Körper Schritt, der sich dehnt. Ein Canvas wird nicht Bild für Bild neu
    /// gezeichnet, sein Rand liefe der Kapsel hinterher oder voraus. Striche
    /// werden nicht beschnitten — der Schein reicht auch so über die Form hinaus.
    var body: some View {
        let ring = shape.inset(by: line / 2)
        return ZStack {
            ForEach(Self.bands, id: \.self) { band in
                let distance = CGFloat(band) / 18
                ring.stroke(Mono.accent.opacity(0.068 * intensity * (1 - 0.88 * distance)),
                            lineWidth: line + 2 * spread * distance)
            }
            ring.stroke(Mono.accent, lineWidth: line)
            ring.stroke(LinearGradient(colors: [Mono.accentHot, Mono.accent],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: line * 0.48)
        }
        // Eine Ebene wie früher der Canvas: Eine Deckkraft von außen dämpft den
        // ganzen Rand, nicht jeden der übereinanderliegenden Striche einzeln.
        .compositingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Gemeinsamer Körper für die schwebende Pille und ihre vergrößerte Vorschau.
struct PillShell: View {
    let shoulder: CGFloat

    var body: some View {
        Capsule()
            .fill(LinearGradient(stops: [
                .init(color: Mono.keyTop, location: 0),
                .init(color: Mono.raisedTop, location: 0.27),
                .init(color: Mono.well, location: 0.70),
                .init(color: Color(red: 0.12, green: 0.095, blue: 0.09), location: 1)
            ], startPoint: .top, endPoint: .bottom))
            .overlay {
                Capsule().fill(EllipticalGradient(colors: [.white.opacity(0.18), .white.opacity(0.03), .clear],
                                                  center: UnitPoint(x: 0.26, y: 0.14), endRadiusFraction: 0.50))
            }
            .graphiteGrain(in: Capsule())
            .overlay(MoldedBevel(width: shoulder, light: 0.24, dark: 0.62))
    }
}

struct PillButtonFace: View {
    let filled: Bool
    let inset: CGFloat

    var body: some View {
        ZStack {
            SculptedWell(shape: Circle())
            Circle()
                .fill(filled ? AnyShapeStyle(LinearGradient(colors: [Mono.accentHot, Mono.accent],
                                                            startPoint: .topLeading, endPoint: .bottomTrailing))
                             : AnyShapeStyle(Mono.key))
                .overlay(Circle().strokeBorder(Mono.topLight, lineWidth: 1))
                .shadow(color: filled ? Mono.accent.opacity(0.66) : .black.opacity(0.60),
                        radius: filled ? inset : 1.5, y: 1)
                .padding(inset)
        }
        .allowsHitTesting(false)
    }
}

/// Die schmale Fassung der Pille hat zwei Wände: außen eine abgerundete
/// Schulter, innen eine breite, unten vom Streiflicht aufgehellte Mulde.
struct MoldedBasin: View {
    var body: some View {
        let rim = Capsule()
        ZStack {
            rim.fill(Color(white: 0.083))
            rim.fill(LinearGradient(colors: [Color(white: 0.30), Mono.raisedBottom, Color(white: 0.105)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing))
                .padding(1.5)
            rim.fill(LinearGradient(colors: [Mono.keyTop, Mono.windowLow, Mono.well],
                                    startPoint: .topLeading, endPoint: .bottomTrailing))
                .padding(2.5)
            rim.fill(LinearGradient(stops: [
                .init(color: Color(white: 0.105), location: 0),
                .init(color: Mono.well, location: 0.48),
                .init(color: Color(red: 0.245, green: 0.245, blue: 0.25), location: 1)
            ], startPoint: .topLeading, endPoint: .bottomTrailing))
                .graphiteGrain(in: rim)
                .overlay(MoldedBevel(width: 25, light: 0.085, dark: 0.42, inverted: true))
                .padding(9)
        }
        .clipShape(rim)
        .compositingGroup()
        .shadow(color: .white.opacity(0.13), radius: 11, x: -5, y: -7)
        .shadow(color: .black.opacity(0.48), radius: 11, x: 4, y: 9)
        .allowsHitTesting(false)
    }
}

/// Weit auslaufende Wände für die großen Bedienmulden.
struct TrayWell: View {
    var radius: CGFloat = 26
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        shape.fill(Mono.raised)
            .graphiteGrain(in: shape)
            .overlay(MoldedBevel(radius: radius, width: 34, light: 0.155, dark: 0.54, inverted: true))
            .overlay(shape.strokeBorder(Mono.lowerLip, lineWidth: 1))
            .allowsHitTesting(false)
    }
}

extension View {
    /// Legt den Inhalt in eine weite Bühnen-Mulde.
    func trayWell(radius: CGFloat = 26) -> some View {
        padding(12).background { TrayWell(radius: radius) }
    }

    /// Legt den Inhalt in eine gefräste Mulde.
    func sculptedWell(radius: CGFloat = 14, depth: Double = 1) -> some View {
        background { SculptedWell(radius: radius, depth: depth) }
    }
}

/// Graviertes Etikett über einer Gruppe.
struct EngravedLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11.5, weight: .semibold)).tracking(0.8)
            .foregroundStyle(Mono.inkFaint)
    }
}

/// Seitenkopf für Seiten ohne eigene Bühne.
struct PageTitle: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.system(size: 26, weight: .bold)).tracking(-0.5)
            .foregroundStyle(Mono.ink)
    }
}

extension View {
    /// Ohne den Scroll-Kanten-Effekt von macOS 26: Er legte unter der
    /// Titelleiste eine helle Unschärfe über den Inhalt und unterbrach dort die
    /// Trennlinie zur Seitenleiste.
    @ViewBuilder func noScrollEdgeEffect() -> some View {
        if #available(macOS 26.0, *) {
            self.scrollEdgeEffectHidden(true, for: .all)
        } else {
            self
        }
    }
}

/// Nur für Kontrollbilder: ImageRenderer zeichnet keine Scroll-Inhalte.
enum MonolithRender {
    nonisolated(unsafe) static var withoutScrolling = false
}

/// Einheitlicher Seitenrahmen: Scrollfläche, Breite, Ränder.
struct MonolithPage<Content: View>: View {
    var maxWidth: CGFloat = 760
    var spacing: CGFloat = 20
    @ViewBuilder var content: Content

    var body: some View {
        let stack = VStack(alignment: .leading, spacing: spacing) { content }
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 26).padding(.top, 24).padding(.bottom, 36)
        if MonolithRender.withoutScrolling {
            stack.fixedSize(horizontal: false, vertical: true)
                .frame(maxHeight: .infinity, alignment: .top).clipped().background(Mono.page)
        } else {
            ScrollView { stack }
                .background(Mono.page)
                .scrollContentBackground(.hidden)
                .noScrollEdgeEffect()
        }
    }
}

/// Zwei Spalten, solange Platz ist, sonst untereinander.
struct AdaptiveColumns<Content: View>: View {
    var spacing: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: spacing) { content }
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 620)
            VStack(alignment: .leading, spacing: spacing) { content }
        }
    }
}

// MARK: - Karten mit Zeilen

/// Karte, die zusammengehörige Einstellungen bündelt — Etikett innen oben.
struct ConsolePanel<Content: View>: View {
    var title: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                EngravedLabel(text: title)
                    .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 4)
            }
            VStack(spacing: 0) { content }
        }
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { MonolithSurface(radius: 16) }
    }
}

/// Eine Zeile: Titel und höchstens ein kurzer Satz links, Bedienelement rechts.
/// Längere Erklärungen gehören in `tip` — sie erscheinen als Tooltip.
struct FieldRow<Trailing: View>: View {
    let title: String
    var help: String? = nil
    var tip: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14.5, weight: .medium)).foregroundStyle(Mono.ink)
                if let help {
                    Text(help).font(.system(size: 12.5)).foregroundStyle(Mono.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .help(tip ?? "")
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
    }
}

struct ConsoleDivider: View {
    var body: some View {
        // Feine Fräsung: dunkle Linie mit Lichtkante darunter.
        VStack(spacing: 0) {
            Rectangle().fill(Color.black.opacity(0.4)).frame(height: 1)
            Rectangle().fill(Color.white.opacity(0.03)).frame(height: 1)
        }
        .padding(.horizontal, 20)
    }
}

// MARK: - Tasten

/// LED: aus ein dunkler, eingelassener Punkt, an ein leuchtender.
struct LED: View {
    var on: Bool
    var size: CGFloat = 6

    var body: some View {
        Group {
            if on {
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 1, green: 0.78, blue: 0.6), Mono.accentHot, Mono.accent],
                                         center: .init(x: 0.4, y: 0.35), startRadius: 0, endRadius: size * 0.6))
                    .shadow(color: Mono.accent.opacity(0.5), radius: size * 0.35)
            } else {
                Circle()
                    .fill(Mono.well.shadow(.inner(color: .black.opacity(0.9), radius: 1, y: 0.5)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.05), lineWidth: 0.5))
            }
        }
        .frame(width: size, height: size)
    }
}

/// Eingelassene Fassung um eine Taste: ein schmaler, dunkler Spalt, in dem die
/// Taste sitzt — die Taste wirkt ins Gehäuse eingesetzt statt aufgelegt.
struct KeySocket: View {
    var radius: CGFloat = 9
    var gap: CGFloat = 4
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius + gap, style: .continuous)
        shape.fill(Mono.well
                    .shadow(.inner(color: .black.opacity(0.75), radius: 3.5, y: 2))
                    .shadow(.inner(color: .white.opacity(0.05), radius: 1, y: -1)))
            .overlay(MoldedBevel(radius: radius + gap, width: 4, light: 0.07, dark: 0.5, inverted: true))
            .padding(-gap)
    }
}

/// Die Form einer physischen Taste (ohne Verhalten).
struct KeycapSurface: View {
    var radius: CGFloat = 9
    var pressed = false
    /// Nicht gewählte Taste in einer Reihe: etwas dunkler.
    var dim = false
    /// Gewählt: eingedrückt, mit orange leuchtendem Rand, der nach innen weich
    /// ausläuft und die Fassung ringsum leicht anstrahlt.
    var lit = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        let sunk = pressed || lit
        shape.fill(sunk ? AnyShapeStyle(Mono.well) : AnyShapeStyle(Mono.key))
            .overlay(shape.fill(Color.black.opacity(dim && !sunk ? 0.06 : 0)))
            .overlay(MoldedBevel(radius: radius, width: sunk ? 5 : 3,
                                 light: sunk ? 0.045 : 0.10, dark: sunk ? 0.5 : 0.20, inverted: sunk))
            .overlay(shape.strokeBorder(sunk ? Mono.lowerLip : Mono.topLight, lineWidth: 1))
            .overlay { if lit { LitRim(shape: shape) } }
            .shadow(color: .black.opacity(sunk ? 0.12 : 0.6), radius: 1.3, y: sunk ? 0 : 1.6)
    }
}

/// Orange leuchtender Rand: schmale, helle Linie, innen ein weicher Saum,
/// außen ein Hauch Licht, der auf die Umgebung fällt.
struct LitRim<S: InsettableShape>: View {
    let shape: S
    var strength: Double = 1

    var body: some View {
        ZStack {
            shape.strokeBorder(Mono.accent.opacity(0.55 * strength), lineWidth: 7)
                .blur(radius: 5)
                .clipShape(shape)
            shape.strokeBorder(Mono.accent.opacity(0.8 * strength), lineWidth: 1)
                .shadow(color: Mono.accent.opacity(0.45 * strength), radius: 3)
                .shadow(color: Mono.accent.opacity(0.22 * strength), radius: 9)
        }
        .allowsHitTesting(false)
    }
}

/// Physische Taste. `active` drückt sie ein und lässt ihren Rand orange leuchten.
struct TactileKeycapButtonStyle: ButtonStyle {
    var active: Bool? = nil
    var mono = false
    var size: CGFloat = 13.5
    var glow = false
    /// Hauptaktion: Beschriftung in Vermillion (ohne Rahmen, ohne Schein).
    var accent = false

    func makeBody(configuration: Configuration) -> some View {
        TactileKeycapLabel(configuration: configuration, active: active, mono: mono, size: size,
                           glow: glow, accent: accent)
    }
}

private struct TactileKeycapLabel: View {
    let configuration: ButtonStyleConfiguration
    let active: Bool?
    let mono: Bool
    let size: CGFloat
    let glow: Bool
    let accent: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let pressed = configuration.isPressed
        HStack(spacing: 8) {
            configuration.label
        }
        .font(.system(size: size, weight: .medium, design: mono ? .monospaced : .default))
        .foregroundStyle(accent ? Mono.accent : active == false ? Mono.inkMuted : Mono.ink)
        .padding(.horizontal, size * 1.05).padding(.vertical, size * 0.58)
        .background {
            ZStack {
                KeySocket(radius: 9)
                KeycapSurface(pressed: pressed, lit: active == true)
            }
        }
        .padding(4)
        .scaleEffect(pressed ? 0.97 : 1)
        .offset(y: pressed ? 1.5 : 0)
        .opacity(enabled ? 1 : 0.4)
        .animation(.easeOut(duration: 0.08), value: pressed)
        .contentShape(Rectangle())
    }
}

/// Bisheriger Name für den Standardknopf — jetzt eine Taste.
struct ConsoleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TactileKeycapButtonStyle(size: 13).makeBody(configuration: configuration)
    }
}

/// Monospace-Tastenkappe zum Anzeigen einer Taste oder eines Werts.
struct Keycap: View {
    let text: String
    var size: CGFloat = 13.5
    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .medium, design: .monospaced))
            .foregroundStyle(Mono.ink)
            .padding(.horizontal, size * 0.85).padding(.vertical, size * 0.45)
            .background { KeycapSurface(radius: max(6, size * 0.6)) }
    }
}

/// Reihe von Tasten in einer Mulde; die gewählte ist eingedrückt und leuchtet am Rand.
struct ConsoleSegmented<T: Hashable>: View {
    @Binding var selection: T
    let options: [(T, String)]
    var led = true
    var fill = false

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.0) { value, label in
                let active = selection == value
                Button { selection = value } label: {
                    Text(label).lineLimit(1)
                    .font(.system(size: 13.5, weight: active ? .semibold : .medium))
                    .foregroundStyle(active ? Mono.ink : Mono.inkMuted)
                    .minimumScaleFactor(0.85)
                    .padding(.horizontal, fill ? 8 : 14).padding(.vertical, 7.5)
                    .frame(maxWidth: fill ? .infinity : nil)
                    .background {
                        if led || active { KeycapSurface(radius: 8, dim: !active, lit: led && active) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background { SculptedWell(radius: 12, depth: 0.9) }
        .fixedSize(horizontal: !fill, vertical: false)
        .animation(.easeOut(duration: 0.15), value: selection)
    }
}

/// Auswahlmenü als Taste: zeigt den gewählten Wert und öffnet beim Klick ein
/// echtes macOS-Menü direkt unter der Taste, so breit wie sie, mit Haken am
/// gewählten Eintrag.
///
/// Bewusst ohne eingebettete NSView: Das Fenster lässt sich am Hintergrund
/// ziehen, und eine durchsichtige NSView zählte dabei als Ziehfläche — echte
/// Klicks darauf gingen ans Fenster statt an die Taste. (SwiftUIs `Menu`
/// scheiterte hier aus demselben Grund.) Die Lage merkt sich die Taste in
/// SwiftUI-Koordinaten; das Menü geht in der Inhaltsansicht des Fensters auf.
struct MonolithPicker<T: Hashable>: View {
    @Binding var selection: T
    let options: [(T, String)]
    var minWidth: CGFloat = 0
    /// Breiter wird die Taste nie; lange Namen werden gekürzt, statt die Karte
    /// rechts zu sprengen.
    var maxWidth: CGFloat = 210

    @State private var frame: CGRect = .zero

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Text(options.first { $0.0 == selection }?.1 ?? "")
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Mono.inkMuted)
            }
            .font(.system(size: 13.5, weight: .medium))
            .foregroundStyle(Mono.ink)
            .padding(.horizontal, 13).padding(.vertical, 7.5)
            .frame(minWidth: minWidth, maxWidth: maxWidth)
            .background { ZStack { KeySocket(radius: 8); KeycapSurface(radius: 8) } }
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { frame = geo.frame(in: .global) }
                        .onChange(of: geo.frame(in: .global)) { _, neu in frame = neu }
                }
            }
            .padding(4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func open() {
        // Das Fenster des Klicks; ersatzweise das unter der Maus oder das vorderste.
        let mouse = NSEvent.mouseLocation
        guard let window = NSApp.currentEvent?.window ?? NSApp.keyWindow ?? NSApp.mainWindow
                ?? NSApp.orderedWindows.first(where: { $0.isVisible && $0.frame.contains(mouse) })
                ?? NSApp.orderedWindows.first(where: { $0.isVisible }),
              let content = window.contentView else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.appearance = NSAppearance(named: .darkAqua)
        menu.minimumWidth = frame.width
        let target = MenuTarget()
        for (index, option) in options.enumerated() {
            let item = NSMenuItem(title: option.1, action: #selector(MenuTarget.pick(_:)), keyEquivalent: "")
            item.target = target
            item.tag = index
            item.state = option.0 == selection ? .on : .off
            menu.addItem(item)
        }
        target.onPick = { index in
            guard options.indices.contains(index) else { return }
            selection = options[index].0
        }
        // SwiftUI-Koordinaten (.global) laufen von oben links der Inhaltsansicht.
        let below = frame.maxY + 4
        let point = NSPoint(x: frame.minX, y: content.isFlipped ? below : content.bounds.height - below)
        // `popUp` kehrt erst nach der Auswahl zurück, solange lebt `target`.
        menu.popUp(positioning: nil, at: point, in: content)
        withExtendedLifetime(target) {}
    }
}

private final class MenuTarget: NSObject {
    var onPick: (Int) -> Void = { _ in }
    @objc func pick(_ sender: NSMenuItem) { onPick(sender.tag) }
}

// MARK: - Schalter

/// Kippschalter: Mulde mit erhabenem Knopf; an leuchtet die Mulde in Vermillion.
struct MonolithToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        MonolithToggle(configuration: configuration)
    }
}

private struct MonolithToggle: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let on = configuration.isOn
        HStack(spacing: 8) {
            configuration.label
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule()
                    .fill(on ? AnyShapeStyle(Mono.accent.shadow(.inner(color: .black.opacity(0.35), radius: 2.5, y: 1.5)))
                              : AnyShapeStyle(Mono.well.shadow(.inner(color: .black.opacity(0.9), radius: 4, y: 2))
                                                       .shadow(.inner(color: .white.opacity(0.05), radius: 1, y: -1))))
                    // An: ein Hauch Licht fällt auf die Umgebung.
                    .shadow(color: Mono.accent.opacity(on ? 0.28 : 0), radius: 7)
                Circle()
                    .fill(LinearGradient(colors: [Color(white: 0.88), Color(white: 0.76)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 20, height: 20)
                    .shadow(color: .black.opacity(0.45), radius: 0.8, y: 1)
                    .shadow(color: .black.opacity(0.3), radius: 2.5, y: 2)
                    .padding(3)
            }
            .frame(width: 46, height: 26)
            .opacity(enabled ? 1 : 0.4)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.75), value: on)
            .contentShape(Capsule())
            .onTapGesture { if enabled { configuration.isOn.toggle() } }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(on ? Text(Loc.t("An")) : Text(Loc.t("Aus")))
            .accessibilityAction { if enabled { configuration.isOn.toggle() } }
        }
    }
}

extension ToggleStyle where Self == MonolithToggleStyle {
    static var monolith: MonolithToggleStyle { MonolithToggleStyle() }
}

/// Der übliche Schalter ohne Beschriftung.
struct MonoSwitch: View {
    @Binding var isOn: Bool
    var body: some View {
        Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.monolith)
    }
}

// MARK: - Hinweise

/// Ruhiger Hinweis in einer Mulde: Symbol, ein Satz, optional ein Knopf.
struct MonoNotice<Action: View>: View {
    var icon: String = "exclamationmark.triangle.fill"
    var tint: Color = Mono.accent
    let text: String
    @ViewBuilder var action: Action

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
            Text(text).font(.system(size: 12)).foregroundStyle(Mono.ink.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            action
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .sculptedWell(radius: 12)
    }
}

extension MonoNotice where Action == EmptyView {
    init(icon: String = "exclamationmark.triangle.fill", tint: Color = Mono.accent, text: String) {
        self.init(icon: icon, tint: tint, text: text) { EmptyView() }
    }
}

/// Leerer Zustand in einer Mulde.
struct EmptyWell: View {
    let text: String
    var icon: String? = nil
    var body: some View {
        VStack(spacing: 8) {
            if let icon {
                Image(systemName: icon).font(.system(size: 18, weight: .light)).foregroundStyle(Mono.inkFaint)
            }
            Text(text).font(.system(size: 12.5)).foregroundStyle(Mono.inkFaint)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 26)
        .sculptedWell(radius: 12)
    }
}

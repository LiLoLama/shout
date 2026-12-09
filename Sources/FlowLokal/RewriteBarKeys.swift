import AppKit

/// Die Tasten, die die Umformen-Leiste braucht, solange sie offen ist: 1–9
/// (auch auf dem Ziffernblock), Leertaste, Esc und ↩ (auch ⌤ des
/// Ziffernblocks) — ohne Modifier. Sie werden nur für diese Zeit als
/// globale Tasten angemeldet, damit sie nicht in der fremden App darunter
/// landen, und danach wieder freigegeben.
///
/// Das Anmelden ist injiziert: im Betrieb über `live()` (Carbon), in Tests mit
/// Zähl-Closures. Ob Carbon Tasten ohne Modifier wirklich verbraucht, zeigt
/// erst die Prüfung im Release; wenn nicht, wird `live()` auf einen
/// `CGEventTap` umgestellt, die Schnittstelle bleibt.
@MainActor
final class RewriteBarKeys {
    enum Key: Equatable {
        /// 1–9
        case digit(Int)
        case space
        case escape
        case enter
    }

    static let spaceKeyCode: UInt16 = 49
    static let escapeKeyCode: UInt16 = 53
    static let enterKeyCode: UInt16 = 36
    static let keypadEnterKeyCode: UInt16 = 76

    /// Alle Tasten der Leiste mit ihrer Bedeutung, in der Reihenfolge des Anmeldens.
    static let allKeys: [(keyCode: UInt16, key: Key)] = {
        var tasten: [(keyCode: UInt16, key: Key)] = []
        for (index, keyCode) in RewriteMenu.digitKeyCodes.enumerated() { tasten.append((keyCode, .digit(index + 1))) }
        for (index, keyCode) in RewriteMenu.keypadDigitKeyCodes.enumerated() { tasten.append((keyCode, .digit(index + 1))) }
        tasten.append((spaceKeyCode, .space))
        tasten.append((escapeKeyCode, .escape))
        tasten.append((enterKeyCode, .enter))
        tasten.append((keypadEnterKeyCode, .enter))
        return tasten
    }()

    /// Für die leere Leiste („Nichts zum Umformen markiert“): nur Esc. Ein
    /// versehentlicher Druck der Umformen-Taste soll nicht drei Sekunden lang
    /// Ziffern, Leertaste und ↩ der fremden App verschlucken.
    static let escapeOnlyKeys: [(keyCode: UInt16, key: Key)] = [(escapeKeyCode, .escape)]

    private let register: (HotkeyCombo, @escaping () -> Void) -> AnyObject?
    private let unregister: (AnyObject) -> Void
    private var angemeldet: [AnyObject] = []

    var onKey: (Key) -> Void = { _ in }
    private(set) var isActive = false
    /// Nur Esc angemeldet (leere Leiste).
    private(set) var isEscapeOnly = false
    /// Die Tasten der letzten Anmeldung. Bleibt nach dem Abmelden stehen: Ein
    /// Tastatur-Monitor sieht die Taste, die die Leiste geschlossen hat, oft
    /// erst danach.
    private(set) var keyCodes: Set<UInt16> = []

    init(register: @escaping (HotkeyCombo, @escaping () -> Void) -> AnyObject?,
         unregister: @escaping (AnyObject) -> Void) {
        self.register = register
        self.unregister = unregister
    }

    /// Betrieb: jede Taste ist ein eigener `GlobalHotkey`.
    static func live() -> RewriteBarKeys {
        RewriteBarKeys(
            register: { kombi, aktion in
                let taste = GlobalHotkey()
                taste.onPress = aktion
                do { try taste.register(kombi) } catch { return nil }
                return taste
            },
            unregister: { ($0 as? GlobalHotkey)?.unregister() })
    }

    /// `escapeOnly`: nur Esc anmelden. Ist schon der andere Satz angemeldet,
    /// wird erst alles abgemeldet und dann der neue Satz angemeldet — so passt
    /// jedes Abmelden genau zu einem Anmelden.
    func activate(escapeOnly: Bool = false) {
        if isActive {
            guard isEscapeOnly != escapeOnly else { return }
            deactivate()
        }
        isActive = true
        isEscapeOnly = escapeOnly
        let tasten = escapeOnly ? Self.escapeOnlyKeys : Self.allKeys
        keyCodes = Set(tasten.map(\.keyCode))
        for (keyCode, taste) in tasten {
            anmelden(keyCode, taste)
        }
    }

    func deactivate() {
        guard isActive else { return }
        isActive = false
        isEscapeOnly = false
        let alle = angemeldet
        angemeldet = []
        for taste in alle { unregister(taste) }
    }

    private func anmelden(_ keyCode: UInt16, _ taste: Key) {
        // Eine Taste, die eine andere App schon hat, fehlt der Leiste einfach;
        // der Rest funktioniert weiter.
        let kombi = HotkeyCombo(keyCode: keyCode, flags: [])
        if let ref = register(kombi, { [weak self] in self?.onKey(taste) }) {
            angemeldet.append(ref)
        }
    }
}

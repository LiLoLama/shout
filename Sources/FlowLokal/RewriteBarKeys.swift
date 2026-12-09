import AppKit

/// Die Tasten, die die Umformen-Leiste braucht, solange sie offen ist: 1–9,
/// Leertaste, Esc und ↩ — ohne Modifier. Sie werden nur für diese Zeit als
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

    private let register: (HotkeyCombo, @escaping () -> Void) -> AnyObject?
    private let unregister: (AnyObject) -> Void
    private var angemeldet: [AnyObject] = []

    var onKey: (Key) -> Void = { _ in }
    private(set) var isActive = false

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

    func activate() {
        guard !isActive else { return }
        isActive = true
        for (index, keyCode) in RewriteMenu.digitKeyCodes.enumerated() {
            anmelden(keyCode, .digit(index + 1))
        }
        anmelden(Self.spaceKeyCode, .space)
        anmelden(Self.escapeKeyCode, .escape)
        anmelden(Self.enterKeyCode, .enter)
    }

    func deactivate() {
        guard isActive else { return }
        isActive = false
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

import Foundation

/// Ein Eintrag der Umformen-Leiste unter der Pille.
struct RewriteMenuItem: Equatable, Identifiable {
    enum Kind: Equatable { case builtin(BuiltinTransform), custom(UUID), lastInstruction }

    let id: String
    let kind: Kind
    let title: String
    let instruction: String
    /// Die Zahlentaste 1…9, nil ab dem zehnten Eintrag und bei der letzten Anweisung.
    let digit: Int?
}

/// Baut die Liste der Leiste. Rein und ohne UI, damit sie testbar bleibt.
enum RewriteMenu {
    /// Eingebaute zuerst, dann eigene. Die ersten neun bekommen 1–9. Die letzte Anweisung kommt ans Ende und hat keine Zahl.
    @MainActor static func items(custom: [NoteTransform], lastInstruction: String?) -> [RewriteMenuItem] {
        var eintraege: [(id: String, kind: RewriteMenuItem.Kind, title: String, instruction: String)] =
            BuiltinTransform.allCases.map { t in
                (id: "builtin.\(t.rawValue)", kind: .builtin(t), title: t.name, instruction: t.instruction)
            }
        eintraege += custom.map { t in
            (id: "custom.\(t.id.uuidString)", kind: .custom(t.id), title: t.name, instruction: t.prompt)
        }

        var items = eintraege.enumerated().map { index, e in
            RewriteMenuItem(id: e.id, kind: e.kind, title: e.title, instruction: e.instruction,
                            digit: index < 9 ? index + 1 : nil)
        }
        if let letzte = lastInstruction {
            items.append(RewriteMenuItem(id: "last", kind: .lastInstruction, title: Loc.t("Letzte Anweisung"),
                                         instruction: letzte, digit: nil))
        }
        return items
    }

    /// Für die Tasten: Eintrag zur gedrückten Zahl.
    static func item(forDigit digit: Int, in items: [RewriteMenuItem]) -> RewriteMenuItem? {
        items.first { $0.digit == digit }
    }

    /// keyCode der Zifferntasten 1–9 (US-Belegung).
    static let digitKeyCodes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]

    /// keyCode der Ziffern 1–9 auf dem Ziffernblock — dieselben Einträge wie oben.
    static let keypadDigitKeyCodes: [UInt16] = [83, 84, 85, 86, 87, 88, 89, 91, 92]
}

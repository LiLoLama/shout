import Foundation

/// Wohin ein Diktat geht. Festgelegt beim Start der Aufnahme — späteres Klicken
/// ändert es nicht.
enum DictationTarget: Equatable {
    /// Wie bisher: Einfügen in die App, die beim Start vorne war.
    case frontApp(bundleID: String?)
    /// An den Cursor einer Notiz im Panel.
    case scratchpad(noteID: UUID)
    /// Angehängt an die Eingangs-Notiz.
    case inbox
    /// Eine gesprochene Anweisung für den Zauberstab dieser Notiz — kein Diktat.
    case instruction(noteID: UUID)
    /// Eine gesprochene Umformen-Anweisung für Text in einer fremden App.
    case rewrite(source: RewriteSource, bundleID: String?)

    /// Ziel der normalen Diktiertaste: ins Panel, wenn es den Tastatur-Fokus hat
    /// und eine Notiz offen ist; sonst — mit gehaltenem C und echter Markierung —
    /// eine Umformen-Anweisung; sonst in die App davor. Die Markierung ist über die
    /// Bedienungshilfen gelesen und gilt darum als änderbar; ob sie es wirklich ist,
    /// prüft das Zurückschreiben.
    static func forDictationKey(panelIsKey: Bool, activeNote: UUID?, frontBundleID: String?,
                                selection: String? = nil, selectionDictation: Bool = false) -> DictationTarget {
        if panelIsKey, let activeNote { return .scratchpad(noteID: activeNote) }
        if selectionDictation, let selection,
           !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .rewrite(source: .selection(text: selection, editable: true), bundleID: frontBundleID)
        }
        return .frontApp(bundleID: frontBundleID)
    }

    /// Für den Ton der Aufbereitung. Notizen bekommen den neutralen.
    var formatterBundleID: String? {
        if case .frontApp(let id) = self { return id }
        return nil
    }

    var isFrontApp: Bool {
        if case .frontApp = self { return true }
        return false
    }

    var isInstruction: Bool {
        switch self {
        case .instruction, .rewrite: return true
        default: return false
        }
    }
}

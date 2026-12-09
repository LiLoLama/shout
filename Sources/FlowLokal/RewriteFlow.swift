import Foundation

/// Was die Bedienungshilfen über die Markierung der App vorne melden.
enum AXSelectionRead: Equatable {
    /// Es ist Text markiert.
    case selected(text: String, editable: Bool)
    /// Die App meldet ihre Markierung, und es ist nichts (oder nur Leerraum) markiert.
    case noSelection
    /// Die App meldet es nicht: kein fokussiertes Element, Attribut fehlt, Fehler.
    case unsupported
}

/// Die reinen Entscheidungen von „Umformen in jeder App“, ohne AppKit, damit
/// sie testbar bleiben. Was die Bedienungshilfen oder ⌘C liefern, kommt als
/// Closure herein und wird nur gerufen, wenn es wirklich gebraucht wird.
enum RewriteFlow {

    /// Worauf die Umformen-Taste wirkt. `nil` heißt „Nichts zum Umformen markiert“.
    ///
    /// 1. Die Markierung über die Bedienungshilfen.
    /// 2. Das letzte Diktat, solange es gilt. Gilt es, hat seit dem Einfügen
    ///    niemand getippt oder geklickt, also kann nichts markiert worden sein.
    ///    Dann kein ⌘C: Editoren wie VS Code kopieren ohne Markierung die ganze
    ///    Zeile, und das Warten auf die Zwischenablage kostete bis zu 0,3 s.
    /// 3. Sonst ⌘C — aber nur, wenn die App ihre Markierung gar nicht meldet.
    ///    Meldet sie „nichts markiert“, gilt das; ⌘C holte sonst die ganze
    ///    Zeile. Kopiertes lässt sich nicht auf Änderbarkeit prüfen; es gilt
    ///    als änderbar.
    @MainActor
    static func source(axSelection: AXSelectionRead,
                       copy: () async -> String?,
                       recent: RecentDictation?, now: TimeInterval,
                       frontBundleID: String?) async -> RewriteSource? {
        if case .selected(let text, let editable) = axSelection, hasText(text) {
            return .selection(text: text, editable: editable)
        }
        if let recent, recent.isValid(now: now, frontBundleID: frontBundleID), hasText(recent.text) {
            return .recentDictation(text: recent.text)
        }
        guard case .unsupported = axSelection else { return nil }
        if let kopiert = await copy(), hasText(kopiert) {
            return .selection(text: kopiert, editable: true)
        }
        return nil
    }

    /// Wie das letzte Diktat vor dem Zurückschreiben wieder markiert wird.
    enum Reselect: Equatable {
        /// Die Bedienungshilfen haben den Bereich vor dem Cursor markiert.
        case accessibility
        /// So oft ⇧← senden.
        case shiftLeft(Int)
        /// Weder noch: nicht einfügen, das Ergebnis kommt in die Zwischenablage.
        case impossible
    }

    /// Erst über die Bedienungshilfen (prüft selbst, dass genau `text` vor dem
    /// Cursor steht). ⇧← nur, solange seit dem Einfügen nichts passiert ist und
    /// es genau dieses Diktat ist — sonst markierten die Schritte fremden Text.
    @MainActor
    static func reselect(_ text: String, recent: RecentDictation?, now: TimeInterval,
                         frontBundleID: String?, accessibility: () -> Bool) -> Reselect {
        if accessibility() { return .accessibility }
        if let recent, recent.text == text, recent.isValid(now: now, frontBundleID: frontBundleID) {
            return .shiftLeft(recent.leftSteps)
        }
        return .impossible
    }

    /// C: Die Markierung, die ein Diktat zur Umformen-Anweisung macht, oder `nil`
    /// für ein ganz normales Diktat. Die Bedienungshilfen werden nur gefragt,
    /// wenn C überhaupt in Frage kommt: an, kein festes Ziel (Notiz, Eingang,
    /// Anweisung), das Panel nimmt das Diktat nicht, und vorne ist nicht shout.
    /// selbst (dort gibt es den Zauberstab). Nur eine änderbare Markierung zählt —
    /// markierte Terminal-Ausgabe oder Webseiten-Text bleibt ein normales Diktat.
    @MainActor
    static func dictationSelection(active: Bool, explicitTarget: Bool, panelTakesIt: Bool,
                                   frontIsSelf: Bool,
                                   query: () -> (text: String, editable: Bool)?) -> String? {
        guard active, !explicitTarget, !panelTakesIt, !frontIsSelf else { return nil }
        guard let markierung = query(), markierung.editable, hasText(markierung.text) else { return nil }
        return markierung.text
    }

    private static func hasText(_ s: String) -> Bool {
        !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

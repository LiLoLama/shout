import AppKit
import ApplicationServices

/// Liest und setzt Text im fokussierten Element einer fremden App über die
/// Bedienungshilfen. Jeder Zugriff ist abgesichert: Fehlende Attribute,
/// Elemente ohne Text oder unerwartete Typen ergeben `nil` bzw. `false`,
/// nie einen Absturz.
enum FocusedText {
    struct Selection {
        let text: String
        /// Die App erlaubt, den Text zu ersetzen.
        let editable: Bool
    }

    /// Nur über die Bedienungshilfen. `nil`, wenn nichts (oder nur Leerraum)
    /// markiert ist oder die App es nicht meldet.
    @MainActor
    static func selection() -> Selection? {
        guard let element = focusedElement() else { return nil }
        guard let text = string(element, kAXSelectedTextAttribute),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let editable = isSettable(element, kAXValueAttribute)
            || isSettable(element, kAXSelectedTextAttribute)
        return Selection(text: text, editable: editable)
    }

    /// Markiert `text` direkt vor dem Cursor. `false`, wenn das nicht geht
    /// (Element meldet Inhalt oder Cursor nicht, Text steht dort nicht, Bereich
    /// lässt sich nicht setzen).
    @MainActor
    static func reselectBeforeCursor(_ text: String) -> Bool {
        guard let element = focusedElement(),
              let value = string(element, kAXValueAttribute),
              let selected = range(element, kAXSelectedTextRangeAttribute),
              selected.length == 0,
              let target = RecentDictation.rangeBeforeCursor(value: value, cursor: selected.location, text: text)
        else { return false }
        guard isSettable(element, kAXSelectedTextRangeAttribute) else { return false }
        var cfRange = CFRange(location: target.location, length: target.length)
        guard let wert = AXValueCreate(.cfRange, &cfRange) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, wert) == .success
    }

    // MARK: - Zugriffe

    /// Höchstens so lange wartet eine Abfrage auf die fremde App. Ohne Grenze
    /// hielte eine hängende App jede Abfrage rund 6 s auf — und C fragt bei
    /// jedem Druck der Diktiertaste.
    static let messagingTimeout: Float = 0.5

    /// Über die App vorne statt über das systemweite Element: Nur so lässt sich
    /// die Wartezeit begrenzen, ohne sie für alle Abfragen von shout. zu ändern
    /// (am systemweiten Element gälte sie global). shout. selbst wird nie
    /// gefragt — es müsste auf dem Hauptthread antworten, der gerade wartet.
    private static func focusedElement() -> AXUIElement? {
        guard AXIsProcessTrusted(),
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &ref) == .success,
              let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        let element = ref as! AXUIElement
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return element
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &ref) == .success else { return nil }
        return ref as? String
    }

    private static func range(_ element: AXUIElement, _ attribute: String) -> CFRange? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &ref) == .success,
              let ref, CFGetTypeID(ref) == AXValueGetTypeID() else { return nil }
        let wert = ref as! AXValue
        guard AXValueGetType(wert) == .cfRange else { return nil }
        var result = CFRange()
        return AXValueGetValue(wert, .cfRange, &result) ? result : nil
    }

    private static func isSettable(_ element: AXUIElement, _ attribute: String) -> Bool {
        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success else { return false }
        return settable.boolValue
    }
}

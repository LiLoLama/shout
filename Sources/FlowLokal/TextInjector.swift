import AppKit

/// Fügt Text an der aktuellen Cursor-Position ein.
///
/// Ablauf: Text in die Zwischenablage → kurz warten (damit sie sicher bereit
/// ist) → synthetisches ⌘V → danach die vorherige Zwischenablage
/// wiederherstellen, damit shout. sie nicht dauerhaft überschreibt.
/// Braucht die Bedienungshilfen-Freigabe (für ⌘V).
final class TextInjector {

    private let virtualKeyV: CGKeyCode = 0x09  // "v"
    private let virtualKeyC: CGKeyCode = 0x08  // "c"
    private let virtualKeyLeftArrow: CGKeyCode = 123  // ←

    /// Markierung für selbst erzeugte ⌘V-Events, damit die eigenen Hotkey-Monitore
    /// sie ignorieren können ("SHOU").
    static let syntheticEventTag: Int64 = 0x53_48_4F_55

    // Standard-Marker, an denen kooperierende Clipboard-Manager (Maccy, Paste,
    // Alfred …) erkennen, dass sie den Inhalt NICHT in die Historie aufnehmen sollen.
    private let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    /// Gesicherter Original-Inhalt der Zwischenablage (ALLE Typen, nicht nur Text)
    /// und die geplante Wiederherstellung. Nur auf dem Main-Thread benutzt.
    private var savedItems: [NSPasteboardItem]?
    private var restoreWorkItem: DispatchWorkItem?
    private var restorePending = false

    /// Fügt `text` am Cursor ein. Mit `keepInClipboard` bleibt das Diktat danach
    /// in der Zwischenablage (wie die Windows-Option „In der Zwischenablage
    /// behalten"); sonst wird der vorherige Inhalt wiederhergestellt und das
    /// Diktat als vertraulich/transient markiert.
    func paste(_ text: String, keepInClipboard: Bool = false) {
        pasteWriting(keepInClipboard: keepInClipboard) { pasteboard, markiert in
            if markiert {
                pasteboard.declareTypes([.string, self.concealedType, self.transientType], owner: nil)
                pasteboard.setString(text, forType: .string)
                // Diktatinhalt als vertraulich/transient kennzeichnen → kein Leak in Clipboard-Historien.
                pasteboard.setData(Data("1".utf8), forType: self.concealedType)
                pasteboard.setData(Data("1".utf8), forType: self.transientType)
            } else {
                pasteboard.setString(text, forType: .string)
            }
        }
    }

    /// Wie `paste`, aber mit Klartext (das Markdown) und RTF — fürs Ablegen aus
    /// dem Scratchpad. Mail & Co. zeigen dann echte Formatierung.
    func paste(markdown: String, keepInClipboard: Bool = false) {
        pasteWriting(keepInClipboard: keepInClipboard) { pasteboard, markiert in
            MarkdownPasteboard.write(markdown, to: pasteboard,
                                     extraTypes: markiert ? [self.concealedType, self.transientType] : [])
        }
    }

    /// Gemeinsamer Ablauf. `write` bekommt die geleerte Zwischenablage und ob
    /// der Inhalt als vertraulich markiert werden soll (nur ohne `keepInClipboard`).
    private func pasteWriting(keepInClipboard: Bool, write: (NSPasteboard, Bool) -> Void) {
        let pasteboard = NSPasteboard.general

        if keepInClipboard {
            // Eine noch geplante Wiederherstellung würde den gerade gewünschten
            // Inhalt 0,41 s später wieder überschreiben.
            restoreWorkItem?.cancel()
            restoreWorkItem = nil
            savedItems = nil
            restorePending = false

            pasteboard.clearContents()
            write(pasteboard, false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                self?.postCommandV()
            }
            return
        }

        if !restorePending {
            // Erstes Einfügen einer Serie → den ECHTEN Nutzer-Inhalt vollständig sichern
            // (Text, Bild, RTF …). Tiefe Kopie, da Pasteboard-Items flüchtig sind.
            savedItems = Self.snapshot(of: pasteboard)
        } else {
            // Serie läuft (schnell hintereinander diktiert): geplante Wiederherstellung
            // abbrechen und den ursprünglichen Snapshot behalten — sonst würde das
            // zweite Diktat den Text des ersten als „Original" sichern und wiederherstellen.
            restoreWorkItem?.cancel()
            restoreWorkItem = nil
        }
        restorePending = true

        pasteboard.clearContents()
        write(pasteboard, true)

        // Kurze Pause, damit die Zwischenablage sicher übernommen ist, bevor ⌘V kommt
        // (behebt das gelegentliche „Einfügen kommt nicht an").
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
            self?.postCommandV()
        }

        // Restore-WorkItem SOFORT erzeugen und referenzieren (nicht erst im 0,06-s-Block)
        // — sonst kann ein Folge-paste() im Fenster davor es nicht canceln, beide Restores
        // laufen, und der zweite schreibt eine bereits geleerte Zwischenablage zurück.
        let restore = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let pb = NSPasteboard.general
            pb.clearContents()
            if let items = self.savedItems, !items.isEmpty { pb.writeObjects(items) }
            self.savedItems = nil
            self.restorePending = false
            self.restoreWorkItem = nil
        }
        restoreWorkItem = restore
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.41, execute: restore)
    }

    /// Schreibt Text als vertraulich/transient in die Zwischenablage (mit den
    /// Concealed/Transient-Markern), OHNE ⌘V — für den Fall, dass kein Ziel-Fenster
    /// bekannt ist. So landet Diktattext nicht in Clipboard-Historien.
    func copyConcealed(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.declareTypes([.string, concealedType, transientType], owner: nil)
        pb.setString(text, forType: .string)
        pb.setData(Data("1".utf8), forType: concealedType)
        pb.setData(Data("1".utf8), forType: transientType)
    }

    /// Wie `copyConcealed`, aber mit Klartext und RTF (Ablegen aus dem Scratchpad,
    /// wenn nicht eingefügt werden kann). Der Notizinhalt landet nicht in Clipboard-Historien.
    func copyConcealed(markdown: String) {
        MarkdownPasteboard.write(markdown, to: .general, extraTypes: [concealedType, transientType])
    }

    /// Tiefe Kopie aller Items der Zwischenablage (Pasteboard-Items sind flüchtig).
    private static func snapshot(of pasteboard: NSPasteboard) -> [NSPasteboardItem]? {
        pasteboard.pasteboardItems?.map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }

    /// Kopiert die Markierung der vorderen App mit einem synthetischen ⌘C und
    /// stellt die Zwischenablage danach wieder her. Wartet insgesamt höchstens
    /// 300 ms auf eine neue `changeCount` und darauf, dass sie zur Ruhe kommt;
    /// ohne Änderung (nichts markiert, App reagiert nicht) kommt `nil`.
    ///
    /// Läuft gerade eine Wiederherstellung von `paste` (bis 0,41 s nach einem
    /// Diktat), enthält die Zwischenablage nur den vorläufigen Diktattext. Ein
    /// eigener Snapshot würde diesen als „Original" sichern und später
    /// zurückschreiben. Deshalb wartet die Methode, bis die Wiederherstellung
    /// durch ist (höchstens 0,6 s); sonst gibt sie `nil` zurück.
    @MainActor
    func copySelection() async -> String? {
        var gewartet = 0
        while restorePending && gewartet < 12 {
            try? await Task.sleep(nanoseconds: 50_000_000)
            gewartet += 1
        }
        if restorePending { return nil }

        let pasteboard = NSPasteboard.general
        let gesichert = Self.snapshot(of: pasteboard)
        let zaehlerVorher = pasteboard.changeCount

        postKey(virtualKeyC, flags: .maskCommand)

        // Höchstens 30 × 10 ms = 300 ms insgesamt — für das erste Hochzählen
        // und das Zur-Ruhe-Kommen zusammen.
        let schritte = 30
        var schritt = 0
        while schritt < schritte, pasteboard.changeCount == zaehlerVorher {
            try? await Task.sleep(nanoseconds: 10_000_000)
            schritt += 1
        }
        guard pasteboard.changeCount != zaehlerVorher else { return nil }

        // Manche Apps schreiben in mehreren Schritten (erst leeren, dann die
        // Typen nacheinander). Erst lesen, wenn der Zähler 30 ms lang still
        // steht und Text da ist — sonst fehlte der Text, oder ein später
        // Schreibschritt landete nach dem Wiederherstellen und überschriebe
        // die Zwischenablage des Nutzers.
        var zaehler = pasteboard.changeCount
        var ruhig = 0
        while schritt < schritte, !(ruhig >= 3 && pasteboard.string(forType: .string) != nil) {
            try? await Task.sleep(nanoseconds: 10_000_000)
            schritt += 1
            let jetzt = pasteboard.changeCount
            if jetzt == zaehler { ruhig += 1 } else { zaehler = jetzt; ruhig = 0 }
        }
        let text = pasteboard.string(forType: .string)

        pasteboard.clearContents()
        if let gesichert, !gesichert.isEmpty { pasteboard.writeObjects(gesichert) }
        return text
    }

    /// Sendet ⇧← `steps`-mal (markiert so viele Zeichen links vom Cursor). Alle
    /// Ereignisse gehen in einem Zug raus: Der Ereignisstrom ist geordnet, eine
    /// Pause dazwischen hat sich als unnötig erwiesen.
    func selectLeft(_ steps: Int) {
        guard steps > 0 else { return }
        for _ in 0..<steps { postKey(virtualKeyLeftArrow, flags: .maskShift) }
    }

    /// Legt `text` dauerhaft in die Zwischenablage: Klartext, keine
    /// Concealed-/Transient-Marker, und eine noch geplante Wiederherstellung von
    /// `paste` wird verworfen, damit sie ihn nicht überschreibt.
    func copyPersistent(_ text: String) {
        restoreWorkItem?.cancel()
        restoreWorkItem = nil
        savedItems = nil
        restorePending = false
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    private func postCommandV() {
        postKey(virtualKeyV, flags: .maskCommand)
    }

    /// Ein synthetischer Tastendruck, getaggt mit `syntheticEventTag`.
    private func postKey(_ key: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .combinedSessionState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
        keyDown?.flags = flags
        keyDown?.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        keyUp?.flags = flags
        keyUp?.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }
}

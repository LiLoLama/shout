import Foundation

/// Woher der Text kommt, den „Umformen“ bearbeitet.
enum RewriteSource: Equatable {
    /// Die Markierung in der App davor. `editable`: lässt sie sich zurückschreiben?
    case selection(text: String, editable: Bool)
    /// Das zuletzt eingefügte Diktat.
    case recentDictation(text: String)

    var text: String {
        switch self {
        case .selection(let text, _), .recentDictation(let text): return text
        }
    }
}

/// Das zuletzt in eine fremde App eingefügte Diktat — solange es noch frisch ist
/// und niemand dazwischen getippt hat, lässt es sich per Zeichenschritten
/// vor dem Cursor wiederfinden und umformen.
struct RecentDictation: Equatable {
    /// So lange gilt ein Diktat als „gerade eben“.
    static let window: TimeInterval = 60

    let text: String
    let bundleID: String?
    let insertedAt: TimeInterval
    private(set) var invalidated: Bool

    init(text: String, bundleID: String?, insertedAt: TimeInterval) {
        self.text = text
        self.bundleID = bundleID
        self.insertedAt = insertedAt
        self.invalidated = false
    }

    /// Nach Tippen oder Klicken im Zielfeld stimmt der Cursor nicht mehr.
    mutating func invalidate() { invalidated = true }

    func isValid(now: TimeInterval, frontBundleID: String?) -> Bool {
        !invalidated && now - insertedAt <= Self.window && frontBundleID == bundleID
    }

    /// Zeichenschritte (Grapheme) vom Ende des Diktats bis zu seinem Anfang.
    var leftSteps: Int { text.count }

    /// Bereich (UTF-16) des Diktats direkt vor dem Cursor, wenn er genau passt.
    static func rangeBeforeCursor(value: String, cursor: Int, text: String) -> NSRange? {
        let ns = value as NSString
        let length = text.utf16.count
        let start = cursor - length
        guard length > 0, start >= 0, cursor <= ns.length else { return nil }
        let range = NSRange(location: start, length: length)
        return ns.substring(with: range) == text ? range : nil
    }
}

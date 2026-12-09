import Foundation
import Combine

/// Einstellungen für „Umformen in jeder App“: ein Hauptschalter und drei Wege
/// (Taste, Pillen-Taste nach dem Diktat, Diktat über markiertem Text).
/// Alles standardmäßig an. In den UserDefaults.
@MainActor
final class RewriteSettings: ObservableObject {

    @Published var isEnabled: Bool {
        didSet { d.set(isEnabled, forKey: K.aktiv); onChange?() }
    }
    @Published var keyEnabled: Bool {
        didSet { d.set(keyEnabled, forKey: K.taste); onChange?() }
    }
    @Published var pillButton: Bool {
        didSet { d.set(pillButton, forKey: K.pille); onChange?() }
    }
    @Published var selectionDictation: Bool {
        didSet { d.set(selectionDictation, forKey: K.auswahl); onChange?() }
    }

    /// Ein Schalter geändert — der AppDelegate registriert neu.
    var onChange: (() -> Void)?

    var keyActive: Bool { isEnabled && keyEnabled }
    var pillButtonActive: Bool { isEnabled && pillButton }
    var selectionDictationActive: Bool { isEnabled && selectionDictation }

    private let d: UserDefaults
    private enum K {
        static let aktiv = "rewrite.enabled"
        static let taste = "rewrite.key"
        static let pille = "rewrite.pillButton"
        static let auswahl = "rewrite.selectionDictation"
    }

    init(defaults: UserDefaults = .standard) {
        d = defaults
        isEnabled = defaults.object(forKey: K.aktiv) as? Bool ?? true
        keyEnabled = defaults.object(forKey: K.taste) as? Bool ?? true
        pillButton = defaults.object(forKey: K.pille) as? Bool ?? true
        selectionDictation = defaults.object(forKey: K.auswahl) as? Bool ?? true
    }

    /// Fürs Backup — einfache Werte: Das Backup läuft auch auf iOS.
    struct BackupFields: Equatable {
        var enabled: Bool
        var key: Bool
        var pillButton: Bool
        var selectionDictation: Bool
    }

    var backupFields: BackupFields {
        BackupFields(enabled: isEnabled, key: keyEnabled, pillButton: pillButton,
                     selectionDictation: selectionDictation)
    }

    func apply(_ felder: BackupFields) {
        isEnabled = felder.enabled
        keyEnabled = felder.key
        pillButton = felder.pillButton
        selectionDictation = felder.selectionDictation
    }
}

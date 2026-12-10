import SwiftUI

/// „Umformen“: Hauptschalter als Bühne, darunter die drei Wege (Taste, Knopf
/// an der Pille, Diktat über Markierung) und die eigenen Transforms. Die Wege
/// sind ausgegraut, solange der Hauptschalter aus ist.
struct RewriteSettingsView: View {
    var rewrite: RewriteSettings?
    var hotkeys: ScratchpadSettings?
    var onCapture: (ScratchpadSettings.Role) -> Void = { _ in }
    var transforms: TransformStore?

    var body: some View {
        MonolithPage {
            if let rewrite, let hotkeys {
                RewriteSettingsSection(rewrite: rewrite, hotkeys: hotkeys, onCapture: onCapture)
            }
            if let transforms { TransformSettingsSection(store: transforms) }
        }
    }
}

private struct RewriteSettingsSection: View {
    @ObservedObject var rewrite: RewriteSettings
    @ObservedObject var hotkeys: ScratchpadSettings
    let onCapture: (ScratchpadSettings.Role) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            stage

            ConsolePanel(title: Loc.t("Wege")) {
                FieldRow(title: Loc.t("Umformen-Taste"), help: Loc.t("Markieren, Taste drücken"),
                         tip: Loc.t("Text markieren, Taste drücken: An der Pille klappt die Leiste auf. Ohne Markierung wirkt sie auf das letzte Diktat.")) {
                    MonoSwitch(isOn: $rewrite.keyEnabled)
                }
                if rewrite.keyEnabled {
                    ConsoleDivider()
                    HotkeyRoleRow(settings: hotkeys, role: .rewrite, title: Loc.t("Taste"),
                                  help: "", onCapture: onCapture)
                        .help(Loc.t("Gilt in jeder App, solange shout. läuft."))
                }
                ConsoleDivider()
                FieldRow(title: Loc.t("An der Pille"), help: Loc.t("Nach dem Diktat kurz anbieten"),
                         tip: Loc.t("Nach dem Einfügen zeigt die Pille ein paar Sekunden lang „Umformen“. Ein Klick öffnet die Leiste für dieses Diktat.")) {
                    MonoSwitch(isOn: $rewrite.pillButton)
                }
                ConsoleDivider()
                FieldRow(title: Loc.t("Per Diktat"), help: Loc.t("Markieren und sprechen formt um"),
                         tip: Loc.t("Markieren und diktieren formt den Text um, statt ihn zu ersetzen.")) {
                    MonoSwitch(isOn: $rewrite.selectionDictation)
                }
            }
            .disabled(!rewrite.isEnabled)
            .opacity(rewrite.isEnabled ? 1 : 0.45)
            .animation(.easeOut(duration: 0.18), value: rewrite.isEnabled)
        }
        // Tabwechsel oder Fenster weg: Sonst bliebe die Aufnahme der Taste aktiv und die Tasten abgemeldet.
        .onDisappear { if hotkeys.capturing == .rewrite { hotkeys.cancelCapture() } }
        // Hauptschalter oder Taste aus, während die Taste aufgenommen wird: Aufnahme beenden.
        .onChange(of: rewrite.keyActive) { _, aktiv in
            if !aktiv, hotkeys.capturing == .rewrite { hotkeys.cancelCapture() }
        }
    }

    /// Hauptschalter: groß, mit den drei Beispielen als Tasten.
    private var stage: some View {
        HStack(alignment: .center, spacing: 18) {
            ZStack {
                SculptedWell(shape: Circle())
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(rewrite.isEnabled ? Mono.accent : Mono.inkFaint)
            }
            .frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 5) {
                Text(Loc.t("Umformen in jeder App"))
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(Mono.ink)
                Text(Loc.t("Als Mail, kürzer, als Liste oder nach eigener Anweisung."))
                    .font(.system(size: 12)).foregroundStyle(Mono.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .help(Loc.t("Text in jeder App mit dem Sprachmodell umschreiben: als Mail, kürzer, als Liste oder nach eigener Anweisung. Aus heißt auch: kein Zauberstab in den Notizen."))
            Spacer(minLength: 12)
            MonoSwitch(isOn: $rewrite.isEnabled)
                .scaleEffect(1.15)
        }
        .padding(.horizontal, 22).padding(.vertical, 20)
        .background { MonolithSurface(radius: 18) }
    }
}

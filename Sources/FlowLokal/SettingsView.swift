import SwiftUI

/// „Aufnahme & Text“: oben die Diktier-Taste als große Tastenkappe mit der
/// Aufnahme-Art, darunter Text, Aufnahme, Sprache und Mikrofon.
struct SettingsView: View {
    @ObservedObject var settings: RecordingSettings
    let onRecordHotkey: () -> Void

    @AppStorage("formattingEnabled") private var formattingEnabled = true
    @AppStorage("speechCommandsEnabled") private var speechCommands = false
    @AppStorage("keepInClipboard") private var keepInClipboard = false
    @AppStorage("transcriptionLanguage") private var language = "de"
    @AppStorage("soundCuesEnabled") private var soundCues = true
    @AppStorage("preferredMicUID") private var micUID = ""
    @State private var devices: [AudioDevices.Device] = []

    /// Die gewählte Aufnahme-Art in einem Satz.
    private var modeHelp: String {
        switch settings.mode {
        case .hold: return Loc.t("Halten und sprechen, loslassen fügt ein.")
        case .toggle: return Loc.t("Drücken startet, nochmal drücken fügt ein.")
        case .doubleTap: return Loc.t("Zweimal tippen startet, einmal tippen fügt ein.")
        }
    }

    var body: some View {
        MonolithPage {
            stage

            AdaptiveColumns {
                ConsolePanel(title: Loc.t("Text")) {
                    FieldRow(title: Loc.t("Text aufräumen"), help: Loc.t("Füllwörter raus, Satzzeichen rein")) {
                        MonoSwitch(isOn: $formattingEnabled)
                    }
                    ConsoleDivider()
                    FieldRow(title: Loc.t("Sprachbefehle"), help: Loc.t("„Komma“, „neue Zeile“ …"),
                             tip: Loc.t("‚Komma', ‚Punkt', ‚Fragezeichen', ‚neue Zeile', ‚neuer Absatz' werden zu echten Satzzeichen/Umbrüchen.")) {
                        MonoSwitch(isOn: $speechCommands)
                    }
                    ConsoleDivider()
                    FieldRow(title: Loc.t("In Zwischenablage behalten"),
                             tip: Loc.t("Das Diktat bleibt zusätzlich in der Zwischenablage — sonst wird der vorherige Inhalt wiederhergestellt.")) {
                        MonoSwitch(isOn: $keepInClipboard)
                    }
                }

                ConsolePanel(title: Loc.t("Aufnahme")) {
                    FieldRow(title: Loc.t("Von selbst aufhören"), help: Loc.t("Nach einer Sprechpause"),
                             tip: Loc.t("Stoppt automatisch nach kurzer Sprechpause (im Umschalt- und Doppeltipp-Modus).")) {
                        MonoSwitch(isOn: $settings.autoStop)
                    }
                    if settings.autoStop {
                        ConsoleDivider()
                        FieldRow(title: Loc.t("Pause bis Stopp")) {
                            HStack(spacing: 10) {
                                Slider(value: $settings.silenceSeconds, in: 0.5...3.0, step: 0.1)
                                    .frame(width: 96).tint(Color.shoutLive)
                                Keycap(text: String(format: "%.1f s", settings.silenceSeconds), size: 11.5)
                            }
                        }
                    }
                    ConsoleDivider()
                    FieldRow(title: Loc.t("Mikrofon")) {
                        MonolithPicker(selection: $micUID,
                                       options: [("", Loc.t("Systemstandard"))] + devices.map { ($0.uid, $0.name) })

                    }
                }
            }

            ConsolePanel(title: Loc.t("Sprache & Ton")) {
                FieldRow(title: Loc.t("Diktier-Sprache"),
                         tip: Loc.t("Sprache der Transkription. „Automatisch“ erkennt sie pro Aufnahme selbst.")) {
                    ConsoleSegmented(selection: $language, options: [
                        ("de", Loc.t("Deutsch")), ("en", Loc.t("English")), ("auto", Loc.t("Automatisch")),
                    ])
                }
                ConsoleDivider()
                FieldRow(title: Loc.t("Klang-Signale"),
                         tip: Loc.t("Dezente Töne beim Start der Aufnahme und wenn der Text eingefügt ist.")) {
                    MonoSwitch(isOn: $soundCues)
                }
            }
        }
        .onAppear { devices = AudioDevices.inputDevices() }
    }

    // MARK: - Bühne

    /// Die Diktier-Taste als große Kappe; darunter die drei Aufnahme-Arten.
    private var stage: some View {
        VStack(spacing: 18) {
            HStack(alignment: .center, spacing: 14) {
                Text(settings.isCapturing ? (settings.captureHint ?? Loc.t("Taste drücken …")) : settings.hotkeyDescription)
                    .font(.system(size: 24, weight: .medium, design: .monospaced))
                    .foregroundStyle(Mono.ink)
                    .padding(.horizontal, 26).padding(.vertical, 15)
                    .frame(minWidth: 150)
                    .background { KeycapSurface(radius: 14, pressed: settings.isCapturing) }
                    .animation(.easeOut(duration: 0.15), value: settings.isCapturing)
                Button(Loc.t("Ändern"), action: onRecordHotkey)
                    .buttonStyle(TactileKeycapButtonStyle(size: 13))
                    .disabled(settings.isCapturing)
            }
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    modeKey(.hold, Loc.t("Halten"))
                    modeKey(.toggle, Loc.t("Umschalten"))
                    modeKey(.doubleTap, Loc.t("Doppeltipp"))
                }
                Text(modeHelp)
                    .font(.system(size: 12.5)).foregroundStyle(Mono.inkMuted)
                    .contentTransition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34).padding(.horizontal, 20)
        .trayWell(radius: 28)
    }

    private func modeKey(_ mode: RecordingSettings.Mode, _ title: String) -> some View {
        Button(title) { settings.mode = mode }
            .buttonStyle(TactileKeycapButtonStyle(active: settings.mode == mode))
    }
}

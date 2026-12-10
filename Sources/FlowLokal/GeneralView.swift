import AppKit
import ServiceManagement
import SwiftUI

/// „Allgemein“: Oberflächensprache, Start und Aktualisierung, Sicherung als
/// Datei (bewusst ohne Cloud) und Unterstützen.
struct GeneralView: View {
    let onExport: () -> String
    let onImport: () -> String
    var updates: UpdateBridge = .disabled
    /// Tasten für die Animation (Scratchpad, Eingang, Diktat, Umformen).
    var explainerKeys: [String] = []

    @AppStorage(Loc.storageKey) private var uiLanguage = "system"
    @State private var loginItem = SMAppService.mainApp.status == .enabled
    @State private var autoUpdate = true
    @State private var status = ""
    @State private var showTour = false

    /// Der Rundgang aus dem Onboarding (`Resources/Explainers/onboarding.html`).
    static let tourVideo = "onboarding"
    private static let donateURL = "https://ko-fi.com/lilolama"
    private static let githubURL = "https://github.com/LiLoLama/shout"

    var body: some View {
        MonolithPage {
            PageTitle(title: Loc.t("Allgemein"))

            ConsolePanel(title: Loc.t("App")) {
                FieldRow(title: Loc.t("Oberfläche"),
                         tip: Loc.t("Sprache der Bedienoberfläche. „Wie das System“ folgt der Sprache von macOS.")) {
                    MonolithPicker(selection: Binding(get: { uiLanguage },
                                                      set: { Loc.shared.apply($0) }),   // baut die UI neu auf
                                   options: Loc.languageOptions.map { ($0.key, $0.label) },
                                   minWidth: 150)
                }
                ConsoleDivider()
                FieldRow(title: Loc.t("Beim Login starten")) {
                    MonoSwitch(isOn: Binding(get: { loginItem }, set: { setLoginItem($0) }))
                }
                ConsoleDivider()
                FieldRow(title: Loc.t("Automatisch aktualisieren")) {
                    HStack(spacing: 10) {
                        Button(Loc.t("Jetzt prüfen")) { updates.check() }
                            .buttonStyle(TactileKeycapButtonStyle(size: 13))
                        MonoSwitch(isOn: Binding(get: { autoUpdate },
                                                 set: { autoUpdate = $0; updates.setAutomatic($0) }))
                    }
                }
            }

            if ExplainerController.url(for: Self.tourVideo) != nil {
                ConsolePanel(title: Loc.t("Einführung")) {
                    FieldRow(title: Loc.t("Rundgang"), help: Loc.t("Alle Funktionen in gut einer Minute.")) {
                        Button { showTour = true } label: {
                            Label(Loc.t("Ansehen"), systemImage: "play.rectangle.fill")
                        }
                        .buttonStyle(TactileKeycapButtonStyle(size: 13, accent: true))
                    }
                }
            }

            ConsolePanel(title: Loc.t("Sicherung")) {
                FieldRow(title: Loc.t("Daten als Datei"),
                         help: status.isEmpty ? Loc.t("Für ein zweites Gerät, auch Windows und iPhone.") : status,
                         tip: Loc.t("Wörterbuch, Verlauf, Statistiken und Einstellungen. Beim Import werden die Daten auf diesem Gerät ersetzt.")) {
                    HStack(spacing: 8) {
                        Button(Loc.t("Exportieren …")) { status = onExport() }
                            .buttonStyle(TactileKeycapButtonStyle(size: 13))
                        Button(Loc.t("Importieren …")) { status = onImport() }
                            .buttonStyle(TactileKeycapButtonStyle(size: 13))
                    }
                }
                Text(Loc.t("Die Datei enthält deinen Verlauf im Klartext."))
                    .font(.system(size: 11)).foregroundStyle(Mono.inkFaint)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.bottom, 12)
            }

            supportCard
        }
        .sheet(isPresented: $showTour) {
            ExplainerSheet(name: Self.tourVideo, keys: explainerKeys) { showTour = false }
        }
        .onAppear { autoUpdate = updates.automatic() }
    }

    private var supportCard: some View {
        HStack(spacing: 16) {
            ZStack {
                SculptedWell(shape: Circle())
                Image(systemName: "heart.fill").font(.system(size: 18))
                    .foregroundStyle(Mono.accent)
            }
            .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(Loc.t("shout. ist Open Source")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Mono.ink)
                Text(Loc.t("Kostenlos, quelloffen und komplett lokal.")).font(.system(size: 12)).foregroundStyle(Mono.inkMuted)
            }
            Spacer(minLength: 10)
            Button { open(Self.githubURL) } label: {
                Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
            }
            .buttonStyle(TactileKeycapButtonStyle(size: 13))
            Button { open(Self.donateURL) } label: {
                Label(Loc.t("Unterstützen"), systemImage: "cup.and.saucer.fill")
            }
            .buttonStyle(TactileKeycapButtonStyle(size: 13, accent: true))
        }
        .padding(18)
        .background { MonolithSurface(radius: 16) }
    }

    private func open(_ link: String) {
        if let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }

    private func setLoginItem(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("shout: Login-Objekt konnte nicht geändert werden: \(error)")
        }
        loginItem = SMAppService.mainApp.status == .enabled
    }
}

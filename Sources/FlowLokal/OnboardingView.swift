import SwiftUI
import AppKit
import AVFoundation
import ApplicationServices

/// Erststart-Assistent: führt durch Mikrofon- und Bedienungshilfen-Freigabe,
/// zeigt den Modell-Download und lässt ein Probediktat machen.
struct OnboardingView: View {
    @ObservedObject var dashboard: DashboardModel
    @ObservedObject var settings: RecordingSettings
    /// Abschluss — mit dem Tab, auf dem das Dashboard danach stehen soll.
    /// Ohne dieses Ziel landete der Hinweis „Schon Modelle auf dem Rechner?"
    /// doch wieder auf „Aufnahme", weil der Abschluss den Tab selbst setzt.
    let onFinish: (DashboardModel.Tab) -> Void
    let onRetryModel: () -> Void
    /// Tasten für den Rundgang (Scratchpad, Eingang, Diktat, Umformen).
    var explainerKeys: [String] = []

    @State private var step = 0
    @State private var micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var axTrusted = AXIsProcessTrusted()
    @State private var testText = ""
    /// Der Rundgang im ersten Schritt; entsteht erst beim Erscheinen.
    @State private var tour: ExplainerController?

    private let stepCount = 5
    private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Color.white.opacity(0.06))
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 40).padding(.vertical, 30)
            footer
        }
        .frame(width: 640, height: 600)
        .background(Color.shoutWindow)
        .preferredColorScheme(.dark)
        .tint(Color.shoutLive)
        .onReceive(poll) { _ in
            micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
            axTrusted = AXIsProcessTrusted()
        }
    }

    // MARK: - Kopf

    private var header: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                Text("shout").font(.system(size: 20, weight: .bold))
                Text(".").font(.system(size: 20, weight: .bold)).foregroundStyle(Color.shoutLive)
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(0..<stepCount, id: \.self) { i in
                    Capsule()
                        .fill(i == step ? Color.shoutLive : Color.white.opacity(i < step ? 0.35 : 0.14))
                        .frame(width: i == step ? 18 : 7, height: 7)
                        .animation(.easeInOut(duration: 0.2), value: step)
                }
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 16)
    }

    // MARK: - Inhalt

    @ViewBuilder private var content: some View {
        switch step {
        case 0: welcomeStep
        case 1: micStep
        case 2: accessibilityStep
        case 3: modelStep
        default: testStep
        }
    }

    /// Erster Schritt: kurzer Gruß und der Rundgang durch alle Funktionen.
    /// Ohne Video (Datei fehlt) bleibt es beim Text.
    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(Loc.t("Willkommen bei shout.")).font(.system(size: 22, weight: .semibold)).foregroundStyle(Color(white: 0.95))
                Text(Loc.t("Diktieren in jede App, komplett lokal auf deinem Mac. Schau kurz rein, was shout. kann. Danach ist in vier Schritten alles startklar."))
                    .font(.system(size: 14)).foregroundStyle(Color(white: 0.62))
                    .fixedSize(horizontal: false, vertical: true).lineSpacing(3)
            }
            if let tour {
                ExplainerView(controller: tour, maxStageHeight: 300)
                    .frame(maxWidth: .infinity)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            if tour == nil, ExplainerController.url(for: GeneralView.tourVideo) != nil {
                tour = ExplainerController(name: GeneralView.tourVideo, german: Loc.isGerman, keys: explainerKeys, autoplay: true)
            }
        }
        .onDisappear { tour?.pause() }
    }

    private var micStep: some View {
        let granted = micStatus == .authorized
        return stepBody(icon: granted ? "checkmark.circle.fill" : "mic.circle.fill",
                        iconColor: granted ? .green : Color.shoutLive,
                        title: Loc.t("Mikrofon"),
                        text: granted
                            ? Loc.t("Perfekt — shout. darf dein Mikrofon nutzen.")
                            : Loc.t("shout. braucht Zugriff auf dein Mikrofon, um deine Sprache lokal in Text umzuwandeln.")) {
            if !granted {
                if micStatus == .denied || micStatus == .restricted {
                    Button(Loc.t("In Systemeinstellungen öffnen")) {
                        openSettings("Privacy_Microphone")
                    }.buttonStyle(PrimaryOnboardButton())
                } else {
                    Button(Loc.t("Mikrofon erlauben")) {
                        AVCaptureDevice.requestAccess(for: .audio) { ok in
                            DispatchQueue.main.async { micStatus = ok ? .authorized : .denied }
                        }
                    }.buttonStyle(PrimaryOnboardButton())
                }
            }
        }
    }

    private var accessibilityStep: some View {
        stepBody(icon: axTrusted ? "checkmark.circle.fill" : "hand.raised.circle.fill",
                 iconColor: axTrusted ? .green : Color.shoutLive,
                 title: Loc.t("Bedienungshilfen"),
                 text: axTrusted
                    ? Loc.t("Alles bereit — shout. kann Text an der Cursor-Position einfügen.")
                    : Loc.t("Damit shout. den fertigen Text an der Cursor-Position einfügen kann, aktiviere es unter „Bedienungshilfen“. Danach erkennt shout. die Freigabe automatisch.")) {
            if !axTrusted {
                Button(Loc.t("Bedienungshilfen öffnen")) {
                    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                    _ = AXIsProcessTrustedWithOptions(opts)
                    openSettings("Privacy_Accessibility")
                }.buttonStyle(PrimaryOnboardButton())
            }
        }
    }

    private var modelStep: some View {
        let ready = dashboard.transcriberReady
        let failed = dashboard.asrLoadFailed
        let icon = ready ? "checkmark.circle.fill" : (failed ? "exclamationmark.triangle.fill" : "arrow.down.circle.fill")
        let text: String = {
            if ready { return Loc.t("Das Sprachmodell ist geladen und liegt lokal auf deinem Mac.") }
            if !Hardware.lokaleModelle { return Loc.t("Auf Intel-Macs erkennt shout. Sprache nur über einen Anbieter. Richte ihn unter „Modelle“ ein.") }
            if failed { return Loc.t("Das Sprachmodell konnte nicht geladen werden — meist fehlt beim ersten Start die Internet-Verbindung. Prüfe die Verbindung und versuch es erneut.") }
            return Loc.t("Beim ersten Start lädt shout. das Sprachmodell einmalig herunter (danach läuft alles offline). Das kann je nach Verbindung ein paar Minuten dauern.")
        }()
        return stepBody(icon: icon,
                        iconColor: ready ? .green : Color.shoutLive,
                        title: Loc.t("Sprachmodell"),
                        text: text) {
            if !Hardware.lokaleModelle && !ready {
                Button(Loc.t("Modelle öffnen")) { zeigeModelleSeite() }.buttonStyle(PrimaryOnboardButton())
            } else if failed {
                Button(Loc.t("Erneut versuchen")) { onRetryModel() }.buttonStyle(PrimaryOnboardButton())
            } else if !ready {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small).tint(Color.shoutLive)
                    Text(Loc.t("Modell wird geladen …")).font(.system(size: 12)).foregroundStyle(Color(white: 0.6))
                }
            }
            // Eine Zeile, kein zusätzlicher Schritt: Wer zu schwache Hardware
            // hat, trifft zuerst das Onboarding — und genau dort wird ihm ein
            // Mehr-Gigabyte-Download vorgeschlagen, den seine Maschine nicht
            // tragen kann. Ohne diesen Hinweis findet er die Alternative nie.
            Text(Loc.t("Rechner zu schwach? Du kannst beide Schritte stattdessen bei einem Anbieter deiner Wahl laufen lassen — später unter „Modelle“."))
                .font(.system(size: 11)).foregroundStyle(Color(white: 0.45))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            // Ebenfalls kein eigener Schritt: Wer schon Modelle auf der Platte
            // hat (z. B. aus LM Studio), soll das hier erfahren — genau an der
            // Stelle, an der shout. sonst mehrere Gigabyte neu herunterladen
            // will. Der Abschnitt dazu liegt auf der Modelle-Seite.
            Button(Loc.t("Schon Modelle auf dem Rechner?")) {
                zeigeModelleSeite()
            }
            .buttonStyle(.link)
            .font(.system(size: 11))
            .padding(.top, 2)
        }
    }

    private var testStep: some View {
        stepBody(icon: "keyboard.fill", title: Loc.t("Probier es aus"),
                 text: Loc.f("Klick ins Feld, halte %@ und sprich einen Satz. Dein Text erscheint direkt hier.", settings.hotkeyDescription)) {
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $testText)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(height: 90)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.11)))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.08)))
                Text(Loc.t("Tipp: Aufnahme-Art und Taste kannst du später unter „Aufnahme & Text“ ändern."))
                    .font(.system(size: 11)).foregroundStyle(Color(white: 0.45))
            }
        }
    }

    // MARK: - Fuß

    private var footer: some View {
        HStack {
            if step > 0 {
                Button(Loc.t("Zurück")) { step -= 1 }.buttonStyle(ConsoleButtonStyle())
            }
            Spacer()
            if step < stepCount - 1 {
                Button(Loc.t("Weiter")) { step += 1 }.buttonStyle(PrimaryOnboardButton())
            } else {
                Button(Loc.t("Los geht’s")) { onFinish(.aufnahme) }.buttonStyle(PrimaryOnboardButton())
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 16)
    }

    // MARK: - Helfer

    @ViewBuilder
    private func stepBody<Extra: View>(icon: String, iconColor: Color = Color.shoutLive,
                                       title: String, text: String,
                                       @ViewBuilder extra: () -> Extra) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: icon).font(.system(size: 44)).foregroundStyle(iconColor)
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.system(size: 22, weight: .semibold)).foregroundStyle(Color(white: 0.95))
                Text(text).font(.system(size: 14)).foregroundStyle(Color(white: 0.62))
                    .fixedSize(horizontal: false, vertical: true).lineSpacing(3)
            }
            extra()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Springt aus dem Onboarding direkt zur Modelle-Seite: den vorhandenen
    /// Abschluss-Übergang nehmen und ihm „Modelle“ als Ziel mitgeben — keine
    /// eigene Navigation bauen.
    ///
    /// Den Tab hier selbst zu setzen reichte nicht: Der Abschluss öffnet das
    /// Dashboard und bestimmt dabei den Tab, der Wunsch wäre also sofort wieder
    /// überschrieben.
    private func zeigeModelleSeite() {
        onFinish(.modelle)
    }

    private func openSettings(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Hervorgehobener Onboarding-Knopf in der Signalfarbe.
private struct PrimaryOnboardButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.shoutLive))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

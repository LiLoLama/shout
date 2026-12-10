import AppKit
import SwiftUI

/// „Meeting" — Besprechungen mitschneiden und daraus ein Transkript machen.
///
/// Eigene Seite statt eines Kastens auf „Dateien": Aufnehmen ist ein anderer
/// Vorgang als eine vorhandene Datei einzuwerfen. Hier entsteht das Material erst,
/// und während der Aufnahme will man eine ruhige Fläche sehen und keine
/// Ablagezone daneben.
///
/// Die Warteschlange ist dieselbe wie auf „Dateien" — es gibt nur einen
/// Verarbeitungsweg. Angezeigt werden hier ausschließlich die eigenen Mitschnitte,
/// drüben ausschließlich die eingeworfenen Dateien.
struct MeetingView: View {
    @ObservedObject var queue: FileTranscriptionQueue
    @ObservedObject var recorder: MeetingRecorder
    let modelReady: Bool
    let formatterReady: Bool
    let onOpenResult: (FileTranscriptionJob) -> Void
    let onCloseResult: (UUID) -> Void

    @AppStorage("meetingSource") private var source = MeetingSource.microphone.rawValue
    @AppStorage("meetingLegalHintShown") private var legalHintShown = false
    @State private var showLegalHint = false
    @State private var recorderError: String?
    @State private var finished: URL?
    @State private var naming = false
    @State private var name = ""
    @AppStorage("meetingDetect") private var detect = "ask"
    /// Programme, bei denen nie gefragt wird. Steht als Liste in den
    /// Voreinstellungen; „Nie bei Zoom" auf der Karte schreibt hierhin.
    @State private var muted: [String] = MeetingDetector.mutedPrefixes

    /// Nur eigene Mitschnitte — eingeworfene Dateien stehen auf „Dateien".
    private var recordings: [FileTranscriptionJob] {
        queue.jobs.filter { MeetingRecorder.isOwnRecording($0.url) }
    }

    var body: some View {
        MonolithPage {
            if modelReady {
                stage
                if !recorder.isRecording {
                    AdaptiveColumns {
                        ProcessingOptionsPanel(formatterReady: formatterReady)
                        detectionPanel
                    }
                }
                recordingsPanel
            } else {
                PageTitle(title: Loc.t("Meeting"))
                MonoNotice(icon: "arrow.down.circle",
                           text: Hardware.lokaleModelle ? Loc.t("Erst das Sprachmodell unter „Modelle“ laden.")
                                                        : Loc.t("Auf Intel-Macs zuerst einen Anbieter unter „Modelle“ einrichten."))
            }

            Text(Loc.t("Bleibt auf diesem Mac. Mitschneiden nur mit Einverständnis aller."))
                .font(.system(size: 11)).foregroundStyle(Mono.inkFaint)
                .help(Loc.t("Der Mitschnitt bleibt auf diesem Rechner und wird hier transkribiert. Ein Gespräch ohne Einverständnis der anderen mitzuschneiden ist in Deutschland und Österreich strafbar."))
        }
        // Liegengebliebene Mitschnitte zurück in die Liste — sonst wäre eine
        // Aufnahme nach einem Neustart der App unauffindbar.
        .task {
            guard !recorder.isRecording else { return }
            queue.restore(MeetingRecorder.existingRecordings())
        }
        .alert(Loc.t("Kurz vorweg"), isPresented: $showLegalHint) {
            Button(Loc.t("Verstanden")) { legalHintShown = true; beginRecording() }
            Button(Loc.t("Abbrechen"), role: .cancel) {}
        } message: {
            Text(Loc.t("Ein Gespräch mitzuschneiden ist ohne Einverständnis der anderen Beteiligten in Deutschland und Österreich strafbar. Frag kurz, bevor du aufnimmst."))
        }
        .alert(Loc.t("Wie soll die Aufnahme heißen?"), isPresented: $naming) {
            TextField(Loc.t("Name"), text: $name)
            Button(Loc.t("Sichern")) { hand(over: true) }
            Button(Loc.t("Später"), role: .cancel) { hand(over: false) }
        } message: {
            Text(Loc.t("Du kannst sie auch später in der Liste umbenennen."))
        }
    }

    // MARK: - Bühne

    /// Die große Fläche oben: im Ruhezustand die Quellenwahl, während der Aufnahme
    /// Zeit und Pegel. Bewusst dieselbe Fläche, damit der Blick nicht springt.
    private var stage: some View {
        VStack(spacing: 0) {
            if recorder.isRecording { running } else { idle }
        }
        .frame(maxWidth: .infinity)
        .trayWell(radius: 28)
    }

    private func startTapped() {
        recorderError = nil
        legalHintShown ? beginRecording() : (showLegalHint = true)
    }

    private var idle: some View {
        VStack(spacing: 18) {
            RecordButton(recording: false, action: startTapped)
            VStack(spacing: 6) {
                Text(Loc.t("Meeting aufnehmen"))
                    .font(.system(size: 24, weight: .bold)).tracking(-0.3).foregroundStyle(Mono.ink)
                Text(recorderError ?? sourceHelp)
                    .font(.system(size: 12.5))
                    .foregroundStyle(recorderError == nil ? Mono.inkMuted : Mono.warn)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 420)
            }
            HStack(spacing: 10) {
                MonolithPicker(selection: $source, options: [
                    (MeetingSource.microphone.rawValue, Loc.t("Mikrofon")),
                    (MeetingSource.systemAudio.rawValue, Loc.t("Systemton")),
                    (MeetingSource.both.rawValue, Loc.t("Beides")),
                ])
                Button(Loc.t("Aufnehmen"), action: startTapped)
                    .buttonStyle(TactileKeycapButtonStyle(size: 13.5))
            }
        }
        .padding(.vertical, 12).padding(.horizontal, 20)
    }

    private var running: some View {
        VStack(spacing: 16) {
            // Derselbe Knopf wie im Ruhezustand, nur jetzt eingeschaltet: Das
            // Licht geht an, wo eben noch der dunkle Ring war.
            RecordButton(recording: !recorder.isPaused) { stopRecording() }
                .help(Loc.t("Stoppen"))
            VStack(spacing: 4) {
                Text(Self.clock(recorder.duration))
                    .font(.system(size: 40, weight: .light, design: .rounded)).monospacedDigit()
                    .foregroundStyle(recorder.isPaused ? Mono.inkFaint : Mono.ink)
                    .contentTransition(.numericText())
                Text(recorder.isPaused ? Loc.t("Pausiert") : "\(Loc.t("Nimmt auf …"))  ·  \(sourceLabel)")
                    .font(.system(size: 11.5)).foregroundStyle(Mono.inkMuted)
            }
            LevelMeter(level: recorder.isPaused ? 0 : Double(recorder.level))
                .frame(maxWidth: 400)

            if let note = recorder.signalNote {
                Text(note)
                    .font(.system(size: 11.5)).foregroundStyle(Mono.warn)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 420)
            }

            HStack(spacing: 10) {
                Button(recorder.isPaused ? Loc.t("Fortsetzen") : Loc.t("Pause")) {
                    recorder.isPaused ? recorder.resume() : recorder.pause()
                }
                .buttonStyle(TactileKeycapButtonStyle(size: 13.5))
                Button(Loc.t("Stoppen")) { stopRecording() }
                    .buttonStyle(TactileKeycapButtonStyle(size: 13.5, accent: true))
            }
            .help(Loc.t("Diktieren geht weiter — Mitschnitt und Diktat stören sich nicht."))
        }
        .padding(.vertical, 28).padding(.horizontal, 20)
    }

    /// „Meeting erkennen" — ob und wie von selbst gefragt wird.
    ///
    /// Voreinstellung ist „fragen": Eine Frage ist keine Aufnahme. „Von selbst
    /// aufnehmen" gibt es nur auf ausdrücklichen Wunsch, weil ein Mitschnitt ohne
    /// Einverständnis der anderen strafbar ist — das darf eine App nicht von sich
    /// aus tun.
    private var detectionPanel: some View {
        ConsolePanel(title: Loc.t("Meeting erkennen")) {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(Loc.t("Wenn ein Meeting läuft"))
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Mono.ink)
                    ConsoleSegmented(selection: $detect, options: [
                        ("off", Loc.t("Nichts tun")),
                        ("ask", Loc.t("Fragen")),
                        ("auto", Loc.t("Aufnehmen")),
                    ], fill: true)
                }
                .help(Loc.t("Erkannt werden Zoom, Teams, Webex, Skype, FaceTime, Discord, Slack und Jitsi — daran, dass ihr Ton läuft. Dein Mikrofon spielt dabei keine Rolle, du kannst also stumm dabeisitzen."))
                .padding(.horizontal, 18).padding(.vertical, 12)
                if !muted.isEmpty {
                    ConsoleDivider()
                    FieldRow(title: Loc.t("Nie fragen bei"), help: mutedNames) {
                        Button(Loc.t("Wieder fragen")) {
                            MeetingDetector.mutedPrefixes = []
                            muted = []
                            NotificationCenter.default.post(name: .shoutMeetingDetectChanged, object: nil)
                        }
                        .buttonStyle(ConsoleButtonStyle())
                    }
                }
            }
        }
        .onChange(of: detect) { _, _ in
            NotificationCenter.default.post(name: .shoutMeetingDetectChanged, object: nil)
        }
        .onAppear { muted = MeetingDetector.mutedPrefixes }
    }

    /// Aus den gemerkten Präfixen wieder lesbare Namen machen.
    private var mutedNames: String {
        let names = muted.compactMap { prefix in
            MeetingDetector.known.first { $0.prefix == prefix }?.name
        }
        return names.isEmpty ? muted.joined(separator: ", ") : names.joined(separator: ", ")
    }

    private var recordingsPanel: some View {
        ConsolePanel(title: Loc.t("Mitschnitte")) {
            if recordings.isEmpty {
                EmptyWell(text: Loc.t("Noch nichts aufgenommen"))
                    .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 14)
            }
            VStack(spacing: 0) {
                ForEach(Array(recordings.enumerated()), id: \.element.id) { index, job in
                    JobRow(job: job,
                           selected: job.id == queue.selectedJobID,
                           onSelect: { queue.selectedJobID = job.id },
                           onOpen: { onOpenResult(job) },
                           onCancel: { queue.cancel(job) },
                           onRemove: { onCloseResult(job.id); queue.remove(job) },
                           onStart: { queue.start(job, options: .fromSettings()) })
                    if index < recordings.count - 1 { ConsoleDivider() }
                }
            }
        }
    }

    // MARK: - Texte und Steuerung

    private var sourceLabel: String {
        switch MeetingSource(rawValue: source) ?? .microphone {
        case .microphone: return Loc.t("Mikrofon")
        case .systemAudio: return Loc.t("Systemton")
        case .both: return Loc.t("Beides")
        }
    }

    private var sourceHelp: String {
        switch MeetingSource(rawValue: source) ?? .microphone {
        case .microphone:
            return Loc.t("Für Besprechungen im Raum.")
        case .systemAudio:
            return Loc.t("Ton anderer Programme. Deine Stimme fehlt dann.")
        case .both:
            return Loc.t("Mikrofon und Ton anderer Programme zusammen")
        }
    }

    private func beginRecording() {
        do {
            try recorder.start(source: MeetingSource(rawValue: source) ?? .microphone)
        } catch {
            recorderError = error.localizedDescription
        }
    }

    private func stopRecording() {
        guard let url = recorder.stop() else { return }
        name = url.deletingPathExtension().lastPathComponent
        finished = url
        naming = true
    }

    /// Übergibt die fertige Aufnahme an die Warteschlange — mit oder ohne neuen
    /// Namen. Dieser Weg wird IMMER durchlaufen: Eine Aufnahme, die niemand
    /// übernimmt, wäre verloren.
    private func hand(over rename: Bool) {
        guard let url = finished else { return }
        finished = nil
        queue.add([rename ? MeetingRecorder.rename(url, to: name) : url])
    }

    /// „1:02:44" bzw. „7:31" — ohne führende Stunde, solange keine gebraucht wird.
    private static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Die Verarbeitungs-Schalter. Gelten für beide Wege — was hier steht, wird beim
/// **Hinzufügen** eines Auftrags gelesen, also gleich beim Stoppen der Aufnahme.
struct ProcessingOptionsPanel: View {
    let formatterReady: Bool

    @AppStorage("fileFormattingEnabled") private var formattingEnabled = true
    @AppStorage("fileSpeechCommandsEnabled") private var speechCommands = false
    /// Standard AUS: Sie kostet einen Modell-Download, Speicher und Zeit — das soll
    /// niemand ungefragt bezahlen, der nur ein Transkript will.
    @AppStorage("fileDiarizationEnabled") private var diarization = false

    var body: some View {
        ConsolePanel(title: Loc.t("Verarbeitung")) {
            FieldRow(title: Loc.t("Protokoll erstellen"),
                     help: formatterReady ? nil : Loc.t("Textmodell noch nicht geladen"),
                     tip: formatterReady
                        ? Loc.t("Zusätzlich zum Rohtext ein Protokoll: Zusammenfassung, Kernpunkte und der gegliederte Text. Dauert bei langen Dateien deutlich länger.")
                        : Loc.t("Das Modell zum Aufbereiten ist noch nicht geladen. Sobald es bereit ist, lässt sich der Schalter umlegen — bis dahin kommt das Rohtranskript.")) {
                MonoSwitch(isOn: $formattingEnabled).disabled(!formatterReady)
            }
            ConsoleDivider()
            FieldRow(title: Loc.t("Sprecher erkennen"),
                     tip: Loc.t("Trennt die Stimmen und stellt „Sprecher 1“, „Sprecher 2“ voran. Lädt beim ersten Mal ein zusätzliches Modell und braucht die ganze Datei im Speicher — bei einer Stunde rund 230 MB.")) {
                MonoSwitch(isOn: $diarization)
            }
            ConsoleDivider()
            FieldRow(title: Loc.t("Sprachbefehle anwenden"),
                     tip: Loc.t("Standardmäßig aus: In einer Aufzeichnung ist „Punkt“ meist ein normales Wort und kein Satzzeichen.")) {
                MonoSwitch(isOn: $speechCommands)
            }
        }
    }
}

/// Der große Aufnahmeknopf: eingelassener Ring, darin ein konzentrisch
/// leuchtender Vermillion-Ring. Während der Aufnahme atmet der Schein.
private struct RecordButton: View {
    var recording: Bool
    var size: CGFloat = 124
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathe = false

    var body: some View {
        Button(action: action) {
            ZStack {
                // Am Fuß des Knopfs fällt ein schmaler Saum Licht auf die Bühne —
                // nur dort, wohin das Licht des Rings über die Fase reicht.
                Circle()
                    .stroke(Mono.accent.opacity(breathe ? 0.26 : 0.20), lineWidth: 10)
                    .blur(radius: 9)
                    .frame(width: size + 6, height: size + 6)
                    .opacity(recording ? 1 : 0)
                    .allowsHitTesting(false)
                // Außenfuge und Metallfase fangen dasselbe Licht wie die Bühne.
                SculptedWell(shape: Circle())
                    .shadow(color: .white.opacity(0.13), radius: 5, x: -3, y: -3)
                    .shadow(color: .black.opacity(0.55), radius: 7, x: 2, y: 5)
                    .frame(width: size, height: size)
                Circle()
                    .fill(LinearGradient(colors: [Color(white: 0.32), Mono.keyBottom, Color(white: 0.10)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Circle().strokeBorder(Mono.topLight, lineWidth: 1))
                    // Die Innenkante der Fase liegt direkt am Ring und fängt sein Licht.
                    .overlay {
                        Circle().inset(by: size * 0.045)
                            .strokeBorder(Mono.accent.opacity(recording ? (breathe ? 0.42 : 0.34) : 0), lineWidth: size * 0.03)
                            .blur(radius: 3)
                            .clipShape(Circle())
                    }
                    .padding(size * 0.035)
                    .frame(width: size, height: size)
                Circle()
                    .fill(LinearGradient(colors: [Mono.well, Mono.keyTop, Mono.keyBottom],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .graphiteGrain(in: Circle())
                    .overlay(MoldedBevel(width: 7, light: 0.12, dark: 0.6, inverted: true))
                    // Das Licht des Rings fällt auf die Fläche im Knopf.
                    .overlay(Circle().fill(RadialGradient(colors: [.clear, Mono.accent.opacity(recording ? 0.16 : 0)],
                                                          center: .center, startRadius: size * 0.12, endRadius: size * 0.4)))
                    .padding(size * 0.095)
                    .frame(width: size, height: size)
                // Ring: aus ist er eine dunkle, gläserne Röhre; an leuchtet er.
                ring(padding: size * 0.13, line: size * 0.035, spread: 8)
                if recording {
                    RoundedRectangle(cornerRadius: size * 0.04)
                        .fill(Mono.accent)
                        .frame(width: size * 0.2, height: size * 0.2)
                        .bloom(0.8, radius: 8)
                } else {
                    ring(padding: size * 0.33, line: size * 0.03, spread: 6)
                }
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(PressSink())
        .accessibilityLabel(Text(recording ? Loc.t("Stoppen") : Loc.t("Aufnehmen")))
        .animation(.easeOut(duration: reduceMotion ? 0.1 : 0.35), value: recording)
        .onAppear { updateBreath() }
        .onChange(of: recording) { _, _ in updateBreath() }
    }

    @ViewBuilder private func ring(padding: CGFloat, line: CGFloat, spread: CGFloat) -> some View {
        ZStack {
            Circle()
                .inset(by: padding + line / 2)
                .stroke(LinearGradient(colors: [Color(red: 0.36, green: 0.16, blue: 0.10), Color(red: 0.22, green: 0.11, blue: 0.08)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: line)
            LightPipe(shape: Circle(), line: line, spread: spread, intensity: breathe ? 1 : 0.85)
                .padding(padding)
                .opacity(recording ? 1 : 0)
        }
        .frame(width: size, height: size)
    }

    private func updateBreath() {
        guard recording, !reduceMotion else { breathe = false; return }
        withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { breathe = true }
    }
}

/// Knopf sinkt beim Drücken leicht ein.
private struct PressSink: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .offset(y: configuration.isPressed ? 1.5 : 0)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// Pegel als LED-Kette wie an einem Mischpult.
private struct LevelMeter: View {
    var level: Double
    private let count = 28

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<count, id: \.self) { i in
                let lit = Double(i) / Double(count) < level
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(lit ? Mono.accent : Color(white: 0.2))
                    .frame(height: 8)
                    .shadow(color: lit ? Mono.accent.opacity(0.7) : .clear, radius: 3)
            }
        }
        .padding(8)
        .sculptedWell(radius: 8, depth: 0.8)
        .animation(.linear(duration: 0.08), value: level)
    }
}

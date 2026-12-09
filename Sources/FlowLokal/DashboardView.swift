import SwiftUI

/// Hält die ausgewählte Dashboard-Seite (von Menüpunkten steuerbar).
@MainActor
final class DashboardModel: ObservableObject {
    enum Tab: Hashable { case aufnahme, meeting, dateien, notizen, woerterbuch, verlauf, statistik, modelle, sync, unterstuetzen, neuigkeiten }
    @Published var tab: Tab = .aufnahme

    // Modell-Zustand zentral (überlebt Tab-Wechsel, damit Spinner/Auswahl
    // konsistent bleiben und Modellwechsel sich nicht überlappen können).
    @Published var activeASR = UserDefaults.standard.string(forKey: "asrModel") ?? ModelCatalog.defaultASR
    @Published var activeFormat = UserDefaults.standard.string(forKey: "formatModel") ?? ModelCatalog.defaultFormatting
    @Published var asrLoadingID: String?      // gerade ladende ASR-Modell-ID
    @Published var formatLoadingID: String?   // gerade ladende Format-Modell-ID
    @Published var asrProgress: Double?       // Download-/Ladefortschritt 0…1
    @Published var formatProgress: Double?
    @Published var modelNote: String?         // z. B. Hinweis „Wechsel während Aufnahme nicht möglich"
    @Published var transcriberReady = false   // Transkriptions-Modell geladen (fürs Onboarding)
    /// Formatierungs-Modell geladen. Die Datei-Seite graut den Schalter „Text
    /// aufbereiten" sonst aus — er würde still nichts tun, weil `Formatter.format`
    /// ohne geladenes Modell den Rohtext zurückgibt.
    @Published var formatterReady = false
    @Published var asrLoadFailed = false      // Laden des ASR-Modells fehlgeschlagen (Onboarding zeigt Wiederholen)

    /// „Über shout." — vom Klick auf die Wortmarke und vom Menüpunkt gesteuert.
    @Published var showAbout = false

    var isSwitchingModel: Bool { asrLoadingID != nil || formatLoadingID != nil }
}

/// Hauptfenster im Mischpult-Look: eigene Graphit-Seitenleiste mit Wortmarke,
/// rechts die Einstellungs-Panels.
struct DashboardView: View {
    @ObservedObject var model: DashboardModel
    @ObservedObject var settings: RecordingSettings
    @ObservedObject var dictionary: PersonalDictionary
    @ObservedObject var history: DictationHistory
    @ObservedObject var stats: StatsStore
    let onRecordHotkey: () -> Void
    let generateProfile: (String) async -> String?
    let onExport: () -> String
    let onImport: () -> String
    let onInsertHistory: (String) -> Void
    let onSelectASR: (String) async -> Void
    let onSelectFormat: (String) async -> Void
    let onEngineChanged: (EnginePurpose) async -> Void
    var onPersistentPillChanged: (Bool) -> Void = { _ in }
    var onPillPositionChanged: () -> Void = {}
    /// Warteschlange der Datei-Transkriptionen (vom AppDelegate durchgereicht).
    @ObservedObject var files: FileTranscriptionQueue
    @ObservedObject var meetingRecorder: MeetingRecorder
    /// Seite „Notizen“. Modell und Store leben beim AppDelegate, damit beim
    /// Schließen und Beenden gesichert wird.
    @ObservedObject var notes: NotesPageModel
    @ObservedObject var scratchpadSettings: ScratchpadSettings
    var onScratchpadCapture: (ScratchpadSettings.Role) -> Void = { _ in }
    var noteTools: NoteToolbox? = nil
    /// Umformen in jeder App — Abschnitt auf der Seite „Aufnahme & Text“.
    var rewriteSettings: RewriteSettings? = nil
    var onOpenNoteInPanel: ((UUID) -> Void)? = nil
    /// Öffnet bzw. schließt das Ergebnisfenster eines Auftrags. Die Fenster liegen
    /// beim AppDelegate, weil sie das Dashboard überdauern können.
    var onOpenResult: (FileTranscriptionJob) -> Void = { _ in }
    var onCloseResult: (UUID) -> Void = { _ in }
    var updates: UpdateBridge = .disabled
    /// Einträge aus `CHANGELOG.md` für die Seite „Neuigkeiten“.
    var changelog: [ChangelogEntry] = []
    /// Anzeige der aktuellen Scratchpad- und Eingangs-Taste für die Animation.
    /// Eine Closure, damit sie bei jedem Aufbau der Seite frisch gelesen wird
    /// (die Tasten lassen sich ändern, die View entsteht nur einmal).
    var explainerKeys: () -> [String] = { [] }

    /// Sprachwechsel: die Texte stecken in den fertig gebauten Views, daher baut
    /// `.id(loc.language)` den Baum nach dem Umschalten komplett neu auf (wie die
    /// Windows-App das Fenster neu aufbaut).
    @ObservedObject private var loc = Loc.shared

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 224)
                .background(Color.shoutSidebar)
            Rectangle().fill(Color.black.opacity(0.45)).frame(width: 1)
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.shoutWindow)
        }
        .id(loc.language)
        .frame(minWidth: 780, minHeight: 580)
        .tint(Color.shoutLive)
        .preferredColorScheme(.dark)
        .ignoresSafeArea()
    }

    // MARK: - Seitenleiste

    private var statusText: String { settings.triggerDescription }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Kopfbereich: Wortmarke (öffnet „Über shout.") + Status
            VStack(alignment: .leading, spacing: 6) {
                Button { model.showAbout.toggle() } label: {
                    HStack(spacing: 8) {
                        HStack(spacing: 0) {
                            Text("shout").font(.system(size: 23, weight: .bold))
                            Text(".").font(.system(size: 23, weight: .bold)).foregroundStyle(Color.shoutLive)
                        }
                        .foregroundStyle(Color.white)
                        Text("Open Source")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Capsule().fill(Color.shoutLive.opacity(0.20)))
                            .foregroundStyle(Color.shoutLive)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Loc.t("Über shout."))
                .popover(isPresented: $model.showAbout, arrowEdge: .bottom) {
                    AboutView(updates: updates)
                }
                // Ohne Erkenner nicht „Bereit“ behaupten — sonst sucht man den
                // Fehler bei der Taste statt bei der Spracherkennung.
                HStack(spacing: 6) {
                    Circle().fill(model.asrLoadFailed ? Color(white: 0.4) : Color.shoutLive).frame(width: 6, height: 6)
                    Text(!model.asrLoadFailed ? Loc.f("Bereit · %@", statusText)
                         : Hardware.lokaleModelle ? Loc.t("Sprachmodell nicht geladen")
                         : Loc.t("Spracherkennung: Anbieter unter „Modelle“ einrichten"))
                        .font(.system(size: 11)).foregroundStyle(Color(white: 0.55))
                }
            }
            .padding(.horizontal, 18).padding(.top, 42).padding(.bottom, 20)

            navRow(.aufnahme, Loc.t("Aufnahme & Text"), "mic.fill")
            navRow(.meeting, Loc.t("Meeting"), "record.circle")
            navRow(.dateien, Loc.t("Dateien"), "doc.text.below.ecg")
            navRow(.notizen, Loc.t("Notizen"), "note.text")
            navRow(.woerterbuch, Loc.t("Wörterbuch"), "text.book.closed.fill")
            navRow(.verlauf, Loc.t("Verlauf"), "clock.arrow.circlepath")
            navRow(.statistik, Loc.t("Statistiken"), "chart.bar.xaxis")
            navRow(.modelle, Loc.t("Modelle"), "cpu")
            navRow(.sync, Loc.t("Sync & Geräte"), "arrow.triangle.2.circlepath")
            navRow(.unterstuetzen, Loc.t("Unterstützen"), "heart.fill")
            navRow(.neuigkeiten, Loc.t("Neuigkeiten"), "sparkles")

            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func navRow(_ tab: DashboardModel.Tab, _ title: String, _ icon: String, soon: Bool = false) -> some View {
        let active = model.tab == tab
        return Button { model.tab = tab } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 13)).frame(width: 20)
                Text(title).font(.system(size: 13, weight: active ? .semibold : .regular))
                Spacer(minLength: 4)
                if soon {
                    Text(Loc.t("Bald")).font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.10)))
                        .foregroundStyle(Color(white: 0.5))
                }
            }
            .foregroundStyle(active ? Color.white : Color(white: 0.64))
            .padding(.horizontal, 11).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(active ? Color.shoutLive.opacity(0.18) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .padding(.vertical, 1)
    }

    // MARK: - Detail

    @ViewBuilder private var detail: some View {
        switch model.tab {
        case .aufnahme:
            SettingsView(settings: settings, onRecordHotkey: onRecordHotkey,
                         onPersistentPillChanged: onPersistentPillChanged,
                         onPillPositionChanged: onPillPositionChanged,
                         rewriteSettings: rewriteSettings,
                         hotkeys: scratchpadSettings,
                         onHotkeyCapture: onScratchpadCapture,
                         transforms: noteTools?.transforms)
        case .meeting:
            MeetingView(queue: files, recorder: meetingRecorder,
                        modelReady: model.transcriberReady,
                        formatterReady: model.formatterReady,
                        onOpenResult: onOpenResult, onCloseResult: onCloseResult)
        case .dateien:
            FilesView(queue: files,
                      modelReady: model.transcriberReady,
                      formatterReady: model.formatterReady,
                      onOpenResult: onOpenResult, onCloseResult: onCloseResult)
        case .notizen:
            NotesView(model: notes, store: notes.store, scratchpadSettings: scratchpadSettings,
                      onScratchpadCapture: onScratchpadCapture, tools: noteTools,
                      onOpenInPanel: onOpenNoteInPanel)
        case .woerterbuch:
            DictionaryView(dictionary: dictionary)
        case .verlauf:
            HistoryView(history: history, onInsert: onInsertHistory)
        case .statistik:
            StatisticsView(stats: stats, history: history, dictionary: dictionary, generateProfile: generateProfile)
        case .modelle:
            ModelsView(model: model, onSelectASR: onSelectASR,
                       onSelectFormat: onSelectFormat, onEngineChanged: onEngineChanged)
        case .sync:
            SyncView(onExport: onExport, onImport: onImport)
        case .unterstuetzen:
            SupportView()
        case .neuigkeiten:
            NewsView(entries: changelog, keys: explainerKeys())
        }
    }
}

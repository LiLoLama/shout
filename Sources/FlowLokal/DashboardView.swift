import SwiftUI

/// Hält die ausgewählte Dashboard-Seite (von Menüpunkten steuerbar).
@MainActor
final class DashboardModel: ObservableObject {
    enum Tab: Hashable { case aufnahme, pille, umformen, meeting, dateien, notizen, woerterbuch, verlauf, statistik, modelle, allgemein, neuigkeiten }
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

    @Namespace private var navNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            // Die echten Fensterknöpfe liegen über diesem Gehäusestreifen.
            Rectangle()
                .fill(LinearGradient(colors: [Mono.keyTop, Mono.window], startPoint: .top, endPoint: .bottom))
                .graphiteGrain(in: Rectangle())
                .frame(height: 32)
                .overlay(alignment: .bottom) { Color.black.opacity(0.65).frame(height: 1) }
                .allowsHitTesting(false)
            HStack(spacing: 0) {
                ViewThatFits(in: .vertical) {
                    sidebar.fixedSize(horizontal: false, vertical: true)
                    ScrollView { sidebar }.noScrollEdgeEffect()
                }
                .frame(width: 224)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Mono.sidebar)
                Rectangle().fill(Color.black.opacity(0.62)).frame(width: 1)
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Mono.page)
            }
        }
        .background(Mono.window)
        .id(loc.language)
        .frame(minWidth: 900, minHeight: 620)
        .tint(Color.shoutLive)
        .preferredColorScheme(.dark)
        .ignoresSafeArea()
    }

    // MARK: - Seitenleiste

    private var statusText: String { settings.triggerDescription }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Kopfbereich: Wortmarke (öffnet „Über shout.") + Status
            VStack(alignment: .leading, spacing: 14) {
                Button { model.showAbout.toggle() } label: {
                    HStack(alignment: .center, spacing: 10) {
                        HStack(spacing: 0) {
                            Text("shout").font(.system(size: 27, weight: .bold)).tracking(-0.8)
                            Text(".").font(.system(size: 27, weight: .bold)).foregroundStyle(Color.shoutLive)
                        }
                        .foregroundStyle(Mono.ink)
                        Spacer(minLength: 0)
                        Text("Open Source")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .overlay(Capsule().strokeBorder(Color.shoutLive.opacity(0.45), lineWidth: 1))
                            .foregroundStyle(Mono.accent)
                            .fixedSize()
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
                HStack(spacing: 8) {
                    LED(on: !model.asrLoadFailed, size: 5)
                    Text(!model.asrLoadFailed ? Loc.f("Bereit · %@", statusText)
                         : Hardware.lokaleModelle ? Loc.t("Sprachmodell nicht geladen")
                         : Loc.t("Spracherkennung: Anbieter unter „Modelle“ einrichten"))
                        .font(.system(size: 11)).foregroundStyle(Mono.inkMuted)
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .sculptedWell(radius: 8, depth: 0.6)
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 24)

            VStack(alignment: .leading, spacing: 12) {
                navGroup {
                    navRow(.aufnahme, Loc.t("Aufnahme & Text"), "mic")
                    navRow(.pille, Loc.t("Pille"), "capsule")
                    navRow(.umformen, Loc.t("Umformen"), "wand.and.stars")
                    navRow(.meeting, Loc.t("Meeting"), "headphones")
                }
                navGroup {
                    navRow(.dateien, Loc.t("Dateien"), "folder")
                    navRow(.notizen, Loc.t("Notizen"), "square.and.pencil")
                    navRow(.woerterbuch, Loc.t("Wörterbuch"), "book.closed")
                }
                navGroup {
                    navRow(.verlauf, Loc.t("Verlauf"), "clock.arrow.circlepath")
                    navRow(.statistik, Loc.t("Statistiken"), "chart.bar")
                    navRow(.modelle, Loc.t("Modelle"), "cpu")
                }
                navGroup {
                    navRow(.allgemein, Loc.t("Allgemein"), "gearshape")
                    navRow(.neuigkeiten, Loc.t("Neuigkeiten"), "sparkles")
                }
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func navGroup<C: View>(@ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 3) { rows() }
    }

    private func navRow(_ tab: DashboardModel.Tab, _ title: String, _ icon: String) -> some View {
        let active = model.tab == tab
        return Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82)) { model.tab = tab }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(Color.shoutLive.opacity(active ? 1 : 0.8))
                    .frame(width: 22)
                Text(title).font(.system(size: 15, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? Mono.ink : Mono.ink.opacity(0.86))
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background {
                if active {
                    let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                    // Wie im Mockup: erhabene Platte, deren Rand orange leuchtet —
                    // unten am stärksten, mit einem Hauch Licht darunter.
                    KeycapSurface(radius: 9)
                        .overlay {
                            shape.strokeBorder(LinearGradient(colors: [Mono.accent.opacity(0.25), Mono.accent.opacity(0.55)],
                                                              startPoint: .top, endPoint: .bottom), lineWidth: 6)
                                .blur(radius: 5).clipShape(shape)
                        }
                        .overlay(shape.strokeBorder(LinearGradient(colors: [Mono.accent.opacity(0.35), Mono.accent.opacity(0.85)],
                                                                   startPoint: .top, endPoint: .bottom), lineWidth: 1))
                        .shadow(color: Mono.accent.opacity(0.35), radius: 4, y: 2)
                        .shadow(color: Mono.accent.opacity(0.18), radius: 12, y: 5)
                        .matchedGeometryEffect(id: "navPlate", in: navNamespace)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
    }

    // MARK: - Detail

    @ViewBuilder private var detail: some View {
        switch model.tab {
        case .aufnahme:
            SettingsView(settings: settings, onRecordHotkey: onRecordHotkey)
        case .pille:
            PillSettingsView(history: history, openHistory: { model.tab = .verlauf },
                             onPersistentPillChanged: onPersistentPillChanged,
                             onPillPositionChanged: onPillPositionChanged)
        case .umformen:
            RewriteSettingsView(rewrite: rewriteSettings, hotkeys: scratchpadSettings,
                                onCapture: onScratchpadCapture, transforms: noteTools?.transforms)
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
        case .allgemein:
            GeneralView(onExport: onExport, onImport: onImport, updates: updates, explainerKeys: explainerKeys())
        case .neuigkeiten:
            NewsView(entries: changelog, keys: explainerKeys())
        }
    }
}

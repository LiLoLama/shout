import SwiftUI

@main
struct ShoutMobileApp: App {
    @StateObject private var engine = MobileEngine()

    var body: some Scene {
        WindowGroup {
            RootView(engine: engine)
        }
    }
}

/// Eigene View statt direkt in der Scene, damit der Sprachwechsel greifen kann:
/// `.id(loc.language)` baut den Baum neu auf, weil die Texte schon in den
/// fertigen Views stecken (wie am Mac in DashboardView).
private struct RootView: View {
    @ObservedObject var engine: MobileEngine
    @ObservedObject private var loc = Loc.shared
    @AppStorage("didCompleteOnboardingIOS") private var didOnboard = false
    /// „Neu in shout.“ — einmal nach einem Update (siehe `MobileChangelog`).
    @State private var whatsNew: [ChangelogEntry] = []
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(engine: engine)
                .tabItem { Label(Loc.t("Diktieren"), systemImage: "mic.fill") }
                .tag(0)
            // „Meetings" statt „Dateien": Unter Dateien sucht niemand die
            // Mitschnitt-Funktion — und eine ausgewählte Datei ist fast immer
            // eine Besprechung oder ein Interview.
            MobileFilesView(engine: engine, queue: engine.fileQueue)
                .tabItem { Label(Loc.t("Meetings"), systemImage: "record.circle") }
                .tag(1)
            MobileHistoryView(history: engine.history) { selectedTab = 0 }
                .tabItem { Label(Loc.t("Verlauf"), systemImage: "clock.arrow.circlepath") }
                .tag(2)
            MobileDictionaryView(dictionary: engine.dictionary)
                .tabItem { Label(Loc.t("Wörterbuch"), systemImage: "text.book.closed.fill") }
                .tag(3)
            MobileSettingsView(engine: engine)
                .tabItem { Label(Loc.t("Einstellungen"), systemImage: "gearshape.fill") }
                .tag(4)
        }
        .id(loc.language)
        .tint(Color.shoutLive)
        .sheet(isPresented: .init(get: { !didOnboard }, set: { didOnboard = !$0 })) {
            MobileOnboardingView(engine: engine) {
                didOnboard = true
                // Wer neu einsteigt, bekommt alles im Onboarding vorgestellt.
                MobileChangelog.markCurrentSeen()
            }
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: .init(get: { didOnboard && !whatsNew.isEmpty },
                                  set: { if !$0 { whatsNew = []; MobileChangelog.markCurrentSeen() } })) {
            MobileWhatsNewSheet(entries: whatsNew) {
                whatsNew = []
                MobileChangelog.markCurrentSeen()
            }
        }
        .task {
            let zeigen = MobileChangelog.toShow(onboardingDone: didOnboard)
            if zeigen.isEmpty { if didOnboard { MobileChangelog.markCurrentSeen() } }
            else { whatsNew = zeigen }
        }
        // Aus der shout-Tastatur geöffnet: auf den Diktier-Tab und aufnehmen.
        .onOpenURL { url in
            guard url.scheme == "shout" else { return }
            switch url.host {
            case "dictate":
                selectedTab = 0
                engine.requestDictation(fromKeyboard: true)
            case "keyboard-settings":
                selectedTab = 4
            default:
                break
            }
        }
        // Action Button/Siri verwendet eine Notification statt einer URL. Auch
        // dort muss die sichtbare Oberfläche zur laufenden Aufnahme passen.
        .onReceive(NotificationCenter.default.publisher(for: .shoutStartDictation)) { _ in
            selectedTab = 0
        }
    }
}

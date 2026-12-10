import SwiftUI

/// Statistiken + „Dein Sprachprofil" (KI, lokal via Gemma).
struct StatisticsView: View {
    @ObservedObject var stats: StatsStore
    @ObservedObject var history: DictationHistory
    @ObservedObject var dictionary: PersonalDictionary
    /// Erzeugt das Sprachprofil aus einem Text-Sample (lokales LLM).
    let generateProfile: (String) async -> String?

    @AppStorage("voiceProfile") private var voiceProfile = ""
    @ObservedObject private var usage = ProviderUsageStore.shared
    @State private var generating = false

    private let unlockAt = 5   // Diktate bis „Dein Sprachprofil"

    var body: some View {
        MonolithPage {
                PageTitle(title: Loc.t("Statistiken"))

                // Anzeigetafel: vier Werte in einer gefrästen Leiste, wie die
                // Displays an einem Gerät.
                HStack(spacing: 0) {
                    readout(stats.data.totalWords.formatted(), Loc.t("Wörter gesamt"))
                    etch
                    readout("\(stats.averageWPM)", Loc.t("Ø Wörter/Minute"))
                    etch
                    readout("\(stats.data.totalDictations)", Loc.t("Diktate"))
                    etch
                    readout("\(dictionary.contents.corrections.count)", Loc.t("Korrekturen gelernt"))
                }
                .padding(.vertical, 18)
                .sculptedWell(radius: 18)

                providerPanel

                ConsolePanel(title: Loc.t("Streak")) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            metric("\(stats.currentStreak)", Loc.t("Tage aktuell"))
                            metric("\(stats.longestStreak)", Loc.t("längster"))
                        }
                        Heatmap(stats: stats)
                    }
                    .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 16)
                }

                AdaptiveColumns {
                    infoCard(title: Loc.t("Meistgenutztes Wort"), value: mostUsedWord ?? "—")
                    infoCard(title: Loc.t("Aktivste Zeit"), value: peakTime ?? "—")
                }

                voiceSection
        }
    }

    // MARK: - Karten

    private func readout(_ value: String, _ label: String) -> some View {
        VStack(spacing: 5) {
            Text(value).font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(Mono.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 11)).foregroundStyle(Mono.inkMuted).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
    }

    private var etch: some View {
        HStack(spacing: 0) {
            Rectangle().fill(Color.black.opacity(0.5)).frame(width: 1)
            Rectangle().fill(Color.white.opacity(0.04)).frame(width: 1)
        }
        .frame(height: 38)
    }

    private func infoCard(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            EngravedLabel(text: title)
            Text(value).font(.system(size: 18, weight: .semibold)).foregroundStyle(Mono.ink).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(18)
        .background { MonolithSurface(radius: 16) }
    }

    private func metric(_ value: String, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value).font(.system(size: 24, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(Color.shoutLive)
            Text(label).font(.system(size: 12)).foregroundStyle(Mono.inkMuted)
        }
    }

    // MARK: - Sprachprofil

    /// Verbrauch bei Anbietern — nur sichtbar, wenn überhaupt etwas anfiel.
    /// Wer alles lokal verarbeitet, soll hier keine leere Zeile sehen.
    @ViewBuilder private var providerPanel: some View {
        if let monat = usage.month(), !monat.isEmpty {
            let (kosten, unbekannt) = usage.cost()
            ConsolePanel(title: Loc.t("Anbieter · dieser Monat")) {
                VStack(spacing: 0) {
                    ForEach(monat.tokens.keys.sorted(), id: \.self) { schluessel in
                        let anzahl = monat.tokens[schluessel] ?? TokenCount()
                        FieldRow(title: schluessel) {
                            Text(Loc.f("%@ Token", (anzahl.prompt + anzahl.completion).formatted()))
                                .font(.system(size: 12)).foregroundStyle(Mono.inkMuted)
                        }
                        ConsoleDivider()
                    }
                    ForEach(monat.seconds.keys.sorted(), id: \.self) { schluessel in
                        FieldRow(title: schluessel) {
                            Text(Loc.f("%@ Minuten Audio",
                                       String(format: "%.1f", (monat.seconds[schluessel] ?? 0) / 60)))
                                .font(.system(size: 12)).foregroundStyle(Mono.inkMuted)
                        }
                        ConsoleDivider()
                    }
                    FieldRow(title: Loc.t("Geschätzte Kosten"),
                             tip: unbekannt
                                 ? Loc.t("Ohne die Modelle mit unbekanntem Preis. Abgerechnet wird beim Anbieter.")
                                 : Loc.t("Näherung — abgerechnet wird beim Anbieter.")) {
                        Text(ProviderCosts.format(usd: kosten))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Mono.ink)
                    }
                }
            }
        }
    }

    @ViewBuilder private var voiceSection: some View {
        ConsolePanel(title: Loc.t("Dein Sprachprofil")) {
            VStack(alignment: .leading, spacing: 12) {
                if stats.data.totalDictations < unlockAt {
                    let remaining = unlockAt - stats.data.totalDictations
                    HStack(spacing: 10) {
                        Image(systemName: "lock.fill").foregroundStyle(Mono.inkFaint)
                        Text(Loc.f("Wird nach %d weiteren Diktaten freigeschaltet.", remaining))
                            .font(.system(size: 13)).foregroundStyle(Mono.inkMuted)
                    }
                } else {
                    if voiceProfile.isEmpty {
                        Text(Loc.t("Ein kurzes Profil deines Sprachstils, lokal erstellt."))
                            .font(.system(size: 13)).foregroundStyle(Mono.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(voiceProfile)
                            .font(.system(size: 14)).foregroundStyle(Mono.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button {
                        Task { await makeProfile() }
                    } label: {
                        HStack(spacing: 6) {
                            if generating { ProgressView().controlSize(.small) }
                            Text(generating ? Loc.t("Erstelle …")
                                            : (voiceProfile.isEmpty ? Loc.t("Profil erstellen") : Loc.t("Aktualisieren")))
                        }
                    }
                    .buttonStyle(TactileKeycapButtonStyle(size: 13))
                    .disabled(generating)
                }
            }
            .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 16)
        }
    }

    private func makeProfile() async {
        generating = true
        defer { generating = false }
        let sample = history.entries.prefix(25).map(\.text).joined(separator: "\n").prefix(2000)
        if let profile = await generateProfile(String(sample)), !profile.isEmpty {
            voiceProfile = profile
        }
    }

    // MARK: - Ableitungen aus dem Verlauf

    private var mostUsedWord: String? {
        var counts: [String: Int] = [:]
        for entry in history.entries {
            for raw in entry.text.lowercased().split(whereSeparator: { !$0.isLetter }) {
                let w = String(raw)
                guard w.count >= 4, !Self.stopwords.contains(w) else { continue }
                counts[w, default: 0] += 1
            }
        }
        return counts.max { $0.value < $1.value }?.key
    }

    private var peakTime: String? {
        guard !history.entries.isEmpty else { return nil }
        let cal = Calendar.current
        var buckets: [Int: Int] = [:]
        for e in history.entries { buckets[cal.component(.hour, from: e.date), default: 0] += 1 }
        guard let hour = buckets.max(by: { $0.value < $1.value })?.key else { return nil }
        switch hour {
        case 5..<11: return Loc.t("Vormittags")
        case 11..<14: return Loc.t("Mittags")
        case 14..<18: return Loc.t("Nachmittags")
        case 18..<23: return Loc.t("Abends")
        default: return Loc.t("Nachts")
        }
    }

    private static let stopwords: Set<String> = [
        "und", "oder", "aber", "dass", "eine", "einen", "einem", "einer", "nicht", "auch",
        "dann", "wenn", "also", "dieser", "diese", "dieses", "noch", "schon", "sein", "sind",
        "haben", "hier", "dort", "mein", "dein", "kann", "können", "wird", "werden", "mich",
        "dich", "sich", "wir", "ihr", "ihre", "über", "unter", "beim", "vom", "zum", "zur",
    ]
}

/// Kleiner Aktivitäts-Kalender (letzte 8 Wochen).
private struct Heatmap: View {
    @ObservedObject var stats: StatsStore

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let days = (0..<56).map { cal.date(byAdding: .day, value: -55 + $0, to: today)! }
        let weeks = stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<min($0 + 7, days.count)]) }
        return HStack(spacing: 3) {
            ForEach(weeks.indices, id: \.self) { w in
                VStack(spacing: 3) {
                    ForEach(weeks[w], id: \.self) { day in
                        let on = stats.isActive(day)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(on ? AnyShapeStyle(Color.shoutLive)
                                     : AnyShapeStyle(Mono.well.shadow(.inner(color: .black.opacity(0.8), radius: 1.5, y: 1))))
                            .frame(width: 13, height: 13)
                    }
                }
            }
        }
    }
}

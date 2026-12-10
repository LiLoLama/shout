import SwiftUI

/// Update-Log der iPhone-App (`CHANGELOG-iOS.md`). Die iPhone-App zählt eigene
/// Versionen; das Mac-Log würde Mac-Funktionen ankündigen.
enum MobileChangelog {
    /// Alle Einträge bis zur laufenden Version, die neueste zuerst.
    static func entries() -> [ChangelogEntry] {
        let all = ChangelogParser.loadBundled(resource: "CHANGELOG-iOS") ?? []
        guard let current = AppVersion.running else { return all }
        return all.filter { $0.version <= current }
    }

    /// Erste iPhone-Version ohne „Neu in shout.“ — wer von dort aktualisiert,
    /// hat sich noch nichts gemerkt.
    static let baseline = AppVersion("1.1.0")!

    /// Was einmal nach einem Update gezeigt wird (leer bei Neuinstallation).
    static func toShow(onboardingDone: Bool) -> [ChangelogEntry] {
        guard let current = AppVersion.running else { return [] }
        return WhatsNewDecider.entriesToShow(
            all: ChangelogParser.loadBundled(resource: "CHANGELOG-iOS") ?? [],
            lastSeen: WhatsNewState().lastSeen, current: current,
            onboardingDone: onboardingDone, baseline: baseline)
    }

    static func markCurrentSeen() {
        if let v = AppVersion.running { WhatsNewState().markSeen(v) }
    }
}

/// Liste der Versionen (Einstellungen → Neuigkeiten).
struct MobileNewsView: View {
    var entries: [ChangelogEntry] = MobileChangelog.entries()

    var body: some View {
        List {
            if entries.isEmpty {
                Text(Loc.t("Keine Neuigkeiten gefunden.")).foregroundStyle(.secondary)
            }
            ForEach(entries) { entry in
                Section {
                    MobileChangelogText(markdown: entry.text(german: Loc.isGerman))
                        .padding(.vertical, 4)
                } header: {
                    HStack {
                        Text(entry.version.description).font(.headline.monospacedDigit())
                        Spacer()
                        Text(entry.date).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(Loc.t("Neuigkeiten"))
    }
}

/// „Neu in shout.“ — einmal nach einem Update.
struct MobileWhatsNewSheet: View {
    let entries: [ChangelogEntry]
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            MobileNewsView(entries: entries)
                .navigationTitle(Loc.t("Neu in shout."))
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(Loc.t("Weiter"), action: onClose)
                    }
                }
        }
    }
}

/// Absätze und „- “-Listen aus dem Update-Log; **fett** wird fett.
struct MobileChangelogText: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                Text(Self.inline(paragraph)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.subheadline)
    }

    private var paragraphs: [String] {
        markdown.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { block in
                block.split(separator: "\n").map { line in
                    let t = line.trimmingCharacters(in: .whitespaces)
                    return t.hasPrefix("- ") ? "• " + t.dropFirst(2) : t
                }.joined(separator: "\n")
            }
    }

    private static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text,
                               options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

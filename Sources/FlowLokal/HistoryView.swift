import SwiftUI
import AppKit

/// Verlauf der Diktate — nach Tagen gruppiert, mit Kopieren/Löschen.
struct HistoryView: View {
    @ObservedObject var history: DictationHistory
    let onInsert: (String) -> Void

    /// Einträge, deren Roh-Transkript gerade aufgeklappt ist.
    @State private var expandedRaw: Set<UUID> = []

    var body: some View {
        MonolithPage {
                HStack {
                    PageTitle(title: Loc.t("Verlauf"))
                    Spacer()
                    if !history.entries.isEmpty {
                        Button(Loc.t("Alle löschen")) { history.clear() }.buttonStyle(ConsoleButtonStyle())
                    }
                }

                if history.entries.isEmpty {
                    emptyState
                } else {
                    ForEach(groups, id: \.label) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            EngravedLabel(text: group.label).padding(.leading, 4)
                            ForEach(group.items) { entry in row(entry) }
                        }
                    }
                }
        }
    }

    private func row(_ entry: DictationHistory.Entry) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(Self.time.string(from: entry.date))
                .font(.system(size: 12, design: .monospaced)).foregroundStyle(Mono.inkFaint)
                .frame(width: 48, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                Text(entry.text)
                    .font(.system(size: 13.5)).foregroundStyle(Mono.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let raw = entry.raw { rawSection(raw, id: entry.id) }
            }
            HStack(spacing: 8) {
                Button { onInsert(entry.text) } label: { Image(systemName: "arrow.down.doc") }
                    .help(Loc.t("Am Cursor einfügen (in der zuletzt aktiven App)"))
                Button { copy(entry.text) } label: { Image(systemName: "doc.on.doc") }
                    .help(Loc.t("In die Zwischenablage kopieren"))
                Button { history.delete(entry) } label: { Image(systemName: "trash") }
                    .help(Loc.t("Löschen"))
            }
            .buttonStyle(.borderless).foregroundStyle(Mono.inkMuted).font(.system(size: 12))
        }
        .padding(16)
        .background { MonolithSurface(radius: 14) }
    }

    /// Roh-Transkript der Spracherkennung, auf-/zuklappbar. Sichtbar nur, wenn es
    /// sich vom Ergebnis unterscheidet (sonst speichert der Verlauf gar kein `raw`).
    private func rawSection(_ raw: String, id: UUID) -> some View {
        let expanded = expandedRaw.contains(id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    if expanded { expandedRaw.remove(id) } else { expandedRaw.insert(id) }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                        Text(expanded ? Loc.t("Original ausblenden") : Loc.t("Original anzeigen"))
                            .font(.system(size: 11.5))
                    }
                }
                .buttonStyle(.plain).foregroundStyle(Mono.inkMuted)
                .help(Loc.t("Rohtext der Spracherkennung — vor Befehlen, Aufbereitung und Korrekturen."))
                if expanded {
                    Button { copy(raw) } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.borderless).foregroundStyle(Mono.inkFaint)
                        .font(.system(size: 11))
                        .help(Loc.t("Original in die Zwischenablage kopieren"))
                }
            }
            if expanded {
                Text(raw)
                    .font(.system(size: 12.5)).foregroundStyle(Mono.inkMuted)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .sculptedWell(radius: 9, depth: 0.8)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 30, weight: .light)).foregroundStyle(Mono.inkFaint)
            Text(Loc.t("Noch keine Diktate")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Mono.inkMuted)
            Text(Loc.t("Was du diktierst, steht hier zum Kopieren bereit."))
                .font(.system(size: 12)).foregroundStyle(Mono.inkFaint)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 54)
        .trayWell(radius: 28)
    }

    // MARK: - Gruppierung nach Tag

    private struct Group { let label: String; let items: [DictationHistory.Entry] }

    private var groups: [Group] {
        let cal = Calendar.current
        var order: [Date] = []
        var map: [Date: [DictationHistory.Entry]] = [:]
        for entry in history.entries {
            let day = cal.startOfDay(for: entry.date)
            if map[day] == nil { order.append(day) }
            map[day, default: []].append(entry)
        }
        return order.map { Group(label: Self.dayLabel($0), items: map[$0] ?? []) }
    }

    @MainActor
    private static func dayLabel(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return Loc.t("Heute") }
        if cal.isDateInYesterday(day) { return Loc.t("Gestern") }
        return dateFmt.string(from: day)
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private static let time: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()
    /// Berechnet, damit ein Sprachwechsel sofort greift (statt beim ersten
    /// Zugriff einzufrieren wie ein `static let`).
    @MainActor
    private static var dateFmt: DateFormatter {
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .none
        f.locale = Locale(identifier: Loc.isGerman ? "de_DE" : "en_US"); return f
    }
}

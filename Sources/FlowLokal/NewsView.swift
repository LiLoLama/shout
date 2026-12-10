import SwiftUI

/// Rendert den Markdown eines Update-Log-Eintrags: Absätze, `- `-Listen und
/// Inline-Auszeichnung (fett, kursiv, Code, Links).
struct ChangelogText: View {
    private let blocks: [Block]

    enum Block: Equatable {
        case paragraph(String)
        case list([String])
    }

    init(_ markdown: String) {
        blocks = Self.blocks(of: markdown)
    }

    /// Teilt an Leerzeilen in Absätze; zusammenhängende `- `-Zeilen werden eine Liste.
    static func blocks(of markdown: String) -> [Block] {
        let zeilen = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var ergebnis: [Block] = []
        var absatz: [String] = []
        var liste: [String] = []

        func abschliessen() {
            if !absatz.isEmpty { ergebnis.append(.paragraph(absatz.joined(separator: "\n"))); absatz = [] }
            if !liste.isEmpty { ergebnis.append(.list(liste)); liste = [] }
        }

        for zeile in zeilen {
            let t = zeile.trimmingCharacters(in: .whitespaces)
            if t.isEmpty {
                abschliessen()
            } else if t.hasPrefix("- ") {
                if !absatz.isEmpty { ergebnis.append(.paragraph(absatz.joined(separator: "\n"))); absatz = [] }
                liste.append(String(t.dropFirst(2)).trimmingCharacters(in: .whitespaces))
            } else if !liste.isEmpty, zeile.first?.isWhitespace == true {
                // eingerückte Fortsetzung eines Listenpunkts
                liste[liste.count - 1] += " " + t
            } else {
                if !liste.isEmpty { ergebnis.append(.list(liste)); liste = [] }
                absatz.append(t)
            }
        }
        abschliessen()
        return ergebnis
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let text):
                    inline(text)
                case .list(let punkte):
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(punkte.enumerated()), id: \.offset) { _, punkt in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Circle().fill(Color.shoutLive.opacity(0.8)).frame(width: 4, height: 4)
                                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 4 }
                                inline(punkt)
                            }
                        }
                    }
                }
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(Mono.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inline(_ text: String) -> some View {
        let attributed = (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
        return Text(attributed)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Dashboard-Seite „Neuigkeiten“: alle Einträge aus `CHANGELOG.md`, neueste zuerst.
struct NewsView: View {
    let entries: [ChangelogEntry]
    let keys: [String]

    @State private var videoEntry: ChangelogEntry?

    init(entries: [ChangelogEntry], keys: [String]) {
        self.entries = entries
        self.keys = keys
    }

    var body: some View {
        MonolithPage {
            PageTitle(title: Loc.t("Neuigkeiten"))

            if entries.isEmpty {
                EmptyWell(text: Loc.t("Keine Neuigkeiten gefunden."))
            } else {
                ForEach(entries) { entry in
                    entryView(entry, newest: entry.id == entries.first?.id)
                }
            }
        }
        .sheet(item: $videoEntry) { entry in
            if let name = entry.video {
                ExplainerSheet(name: name, keys: keys) { videoEntry = nil }
            }
        }
    }

    private func entryView(_ entry: ChangelogEntry, newest: Bool) -> some View {
        ConsolePanel {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Keycap(text: entry.version.description, size: 13)
                    Text(entry.date).font(.system(size: 12)).foregroundStyle(Mono.inkFaint)
                    Spacer()
                    if newest { LED(on: true, size: 6) }
                }
                ChangelogText(entry.text(german: Loc.isGerman))
                if let name = entry.video, ExplainerController.url(for: name) != nil {
                    Button { videoEntry = entry } label: {
                        Label(Loc.t("Video ansehen"), systemImage: "play.rectangle.fill")
                    }
                    .buttonStyle(TactileKeycapButtonStyle(size: 13, accent: true))
                }
            }
            .padding(18)
        }
    }
}

/// Der Player im Sheet: 900 breit, das Video füllt die Breite, darunter „Schließen“.
/// Auch von „Allgemein“ für den Rundgang genutzt.
struct ExplainerSheet: View {
    let name: String
    let keys: [String]
    let onClose: () -> Void
    /// Entsteht erst beim Erscheinen — nicht im `init`, das SwiftUI oft mehrfach aufruft.
    @State private var controller: ExplainerController?

    init(name: String, keys: [String], onClose: @escaping () -> Void) {
        self.name = name
        self.keys = keys
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 14) {
            if let controller {
                ExplainerView(controller: controller)
            }
            HStack {
                Spacer()
                Button(Loc.t("Schließen"), action: onClose)
                    .buttonStyle(ConsoleButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 900)
        .background(Mono.window)
        .preferredColorScheme(.dark)
        .onAppear {
            if controller == nil {
                controller = ExplainerController(name: name, german: Loc.isGerman, keys: keys, autoplay: true)
            }
        }
        .onDisappear { controller?.stop() }
    }
}

import SwiftUI
import AppKit
import Contacts
import UniformTypeIdentifiers

/// Wörterbuch im Mischpult-Look: Begriffe + Korrekturen selbst verwalten.
struct DictionaryView: View {
    @ObservedObject var dictionary: PersonalDictionary

    @State private var newTerm = ""
    @State private var newWrong = ""
    @State private var newRight = ""
    @State private var importStatus = ""
    @State private var termNote = ""
    /// Aus manuellen Ausbesserungen von selbst lernen.
    @AppStorage("autoLearnCorrections") private var autoLearn = true

    var body: some View {
        MonolithPage {
                PageTitle(title: Loc.t("Wörterbuch"))
                ConsolePanel(title: Loc.t("Begriffe")) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            consoleField(Loc.t("Neuer Begriff (z. B. inthezone)"), text: $newTerm) { addTerm() }
                            Button(Loc.t("Hinzufügen"), action: addTerm)
                                .buttonStyle(TactileKeycapButtonStyle(size: 13, accent: true))
                                .disabled(newTerm.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        HStack(spacing: 8) {
                            Button(Loc.t("Aus Datei (CSV/TXT) …"), action: importFromFile).buttonStyle(ConsoleButtonStyle())
                            Button(Loc.t("Aus Kontakten …"), action: importFromContacts).buttonStyle(ConsoleButtonStyle())
                            if !importStatus.isEmpty {
                                Text(importStatus).font(.system(size: 11)).foregroundStyle(Color.shoutLive)
                            }
                        }
                        if !termNote.isEmpty {
                            Text(termNote).font(.system(size: 11))
                                .foregroundStyle(Mono.warn)
                        }
                        if dictionary.contents.terms.isEmpty {
                            EmptyWell(text: Loc.t("Noch keine Begriffe."))
                        } else {
                            FlowChips(terms: dictionary.contents.terms) { dictionary.removeTerm($0) }
                        }
                    }
                    .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 16)
                }
                .help(Loc.t("Wörter, die shout. richtig schreiben soll"))

                ConsolePanel(title: Loc.t("Korrekturen")) {
                    VStack(alignment: .leading, spacing: 12) {
                        FieldRow(title: Loc.t("Von selbst lernen"), help: Loc.t("Merkt sich, was du nach dem Diktat ausbesserst"),
                                 tip: Loc.t("Verbesserst du nach dem Diktat ein Wort im Text, merkt sich shout. das Paar. Abgeschaltet bleibt das Wörterbuch unberührt — und kein fremdes Textfeld wird beobachtet.")) {
                            MonoSwitch(isOn: $autoLearn)
                        }
                        .padding(.horizontal, -18).padding(.top, -4)
                        ConsoleDivider().padding(.horizontal, -18)
                        HStack(spacing: 8) {
                            consoleField(Loc.t("falsch"), text: $newWrong) {}
                            Image(systemName: "arrow.right").font(.system(size: 11)).foregroundStyle(Mono.inkFaint)
                            consoleField(Loc.t("richtig"), text: $newRight) { addCorrection() }
                            Button(Loc.t("Hinzufügen"), action: addCorrection)
                                .buttonStyle(TactileKeycapButtonStyle(size: 13, accent: true))
                                .disabled(newWrong.trimmingCharacters(in: .whitespaces).isEmpty
                                          || newRight.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        if dictionary.contents.corrections.isEmpty {
                            EmptyWell(text: Loc.t("Noch keine Korrekturen."))
                        } else {
                            ForEach(dictionary.contents.corrections) { c in
                                HStack(spacing: 9) {
                                    Text(c.wrong).foregroundStyle(Mono.inkMuted).strikethrough()
                                    Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(Mono.inkFaint)
                                    Text(c.right).fontWeight(.semibold).foregroundStyle(Color.shoutLive)
                                    Spacer()
                                    Button { dictionary.removeCorrection(c) } label: {
                                        Image(systemName: "trash").foregroundStyle(Mono.inkFaint)
                                    }.buttonStyle(.borderless)
                                }
                                .font(.system(size: 13))
                                .padding(.vertical, 3)
                            }
                        }
                    }
                    .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 16)
                }
        }
    }

    private func consoleField(_ placeholder: String, text: Binding<String>, onSubmit: @escaping () -> Void) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(Mono.ink)
            .padding(.horizontal, 11).padding(.vertical, 8)
            .sculptedWell(radius: 9, depth: 0.85)
            .onSubmit(onSubmit)
    }

    private func addTerm() {
        guard dictionary.addTerm(newTerm) else {
            termNote = Loc.f("Höchstens %d Zeichen — das sieht nach einem versehentlich mitgelernten Link aus.",
                             PersonalDictionary.maxLength)
            return
        }
        newTerm = ""
        termNote = ""
    }
    private func addCorrection() {
        dictionary.addCorrection(wrong: newWrong, right: newRight); newWrong = ""; newRight = ""
    }

    // MARK: - Massen-Import

    /// Importiert Begriffe aus einer CSV/TXT — jeweils das erste Feld pro Zeile.
    private func importFromFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText, .text]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let content = try? String(contentsOf: url, encoding: .utf8) else { return }

        let before = dictionary.contents.terms.count
        for line in content.split(whereSeparator: \.isNewline) {
            let field = line.split(separator: ",", maxSplits: 1).first.map(String.init) ?? String(line)
            let term = field.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'"))
            if !term.isEmpty { dictionary.addTerm(term) }
        }
        importStatus = Loc.f("%d neue Begriffe.", dictionary.contents.terms.count - before)
    }

    /// Importiert Vor-/Nachnamen und Firmen aus den lokalen Kontakten (bleiben on-device).
    private func importFromContacts() {
        let store = CNContactStore()
        store.requestAccess(for: .contacts) { granted, _ in
            guard granted else {
                Task { @MainActor in importStatus = Loc.t("Kein Zugriff auf Kontakte.") }
                return
            }
            let keys = [CNContactGivenNameKey, CNContactFamilyNameKey,
                        CNContactOrganizationNameKey] as [CNKeyDescriptor]
            let request = CNContactFetchRequest(keysToFetch: keys)
            var names = Set<String>()
            try? store.enumerateContacts(with: request) { c, _ in
                for n in [c.givenName, c.familyName, c.organizationName]
                where !n.trimmingCharacters(in: .whitespaces).isEmpty {
                    names.insert(n)
                }
            }
            Task { @MainActor in
                let before = dictionary.contents.terms.count
                for n in names { dictionary.addTerm(n) }
                importStatus = Loc.f("%d Namen aus Kontakten.", dictionary.contents.terms.count - before)
            }
        }
    }
}

/// Begriffe als umbrechende „Chips" mit Löschen-Button.
private struct FlowChips: View {
    let terms: [String]
    let onDelete: (String) -> Void

    var body: some View {
        FlexWrap(spacing: 7, lineSpacing: 7) {
            ForEach(terms, id: \.self) { term in
                HStack(spacing: 6) {
                    Text(term).font(.system(size: 13))
                        .lineLimit(1).truncationMode(.middle)
                        .help(term)
                    Button { onDelete(term) } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    }.buttonStyle(.borderless).foregroundStyle(Mono.inkFaint)
                }
                .foregroundStyle(Mono.ink)
                .padding(.horizontal, 11).padding(.vertical, 6)
                .background { KeycapSurface(radius: 8) }
            }
        }
    }
}

/// Einfaches umbrechendes Layout für die Chips.
///
/// Die Breite jedes Chips wird auf die verfügbare Breite **geklemmt**. Ohne das
/// bekam ein versehentlich gelernter Begriff — eine 582 Zeichen lange Google-URL
/// etwa — seine volle Wunschbreite von mehreren tausend Punkten zugeteilt, und
/// sein Löschen-Knopf lag weit außerhalb des Fensters: Der Eintrag war nicht mehr
/// zu entfernen. Geklemmt kürzt der Text in der Mitte und das ✕ bleibt erreichbar.
private struct FlexWrap: Layout {
    var spacing: CGFloat = 7
    var lineSpacing: CGFloat = 7

    /// Wunschgröße, auf die Zeilenbreite begrenzt.
    private func size(of subview: LayoutSubview, limit: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard ideal.width > limit, limit.isFinite else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: limit, height: nil))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0
        for v in subviews {
            let s = size(of: v, limit: maxWidth)
            if x + s.width > maxWidth, x > 0 { x = 0; y += lineH + lineSpacing; lineH = 0 }
            x += s.width + spacing; lineH = max(lineH, s.height)
        }
        return CGSize(width: maxWidth == .infinity ? x : maxWidth, height: y + lineH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineH: CGFloat = 0
        for v in subviews {
            let s = size(of: v, limit: bounds.width)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += lineH + lineSpacing; lineH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; lineH = max(lineH, s.height)
        }
    }
}

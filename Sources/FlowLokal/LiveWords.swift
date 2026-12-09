import Foundation

/// Ein Wort im Live-Text der Pille. Die `id` bleibt gleich, solange das Wort
/// stehen bleibt — so rutscht es beim nächsten Wort nur nach links, statt neu
/// einzublenden.
struct LiveWord: Identifiable, Equatable {
    let id: UUID
    let text: String
}

/// Reine Logik des Live-Texts: welche Wörter die Pille zeigt und welche davon
/// beim nächsten Durchgang stehen bleiben. Abhängigkeitsfrei, damit testbar.
enum LiveWords {

    /// So viele Wörter zeigt die Pille.
    static let count = 3

    /// Die letzten Wörter eines erkannten Textes. Satzzeichen bleiben am Wort.
    static func last(of text: String) -> [String] {
        let alle = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return Array(alle.suffix(count))
    }

    /// Ordnet die neuen Wörter den alten zu: Wörter, die stehen bleiben (das
    /// Ende der alten Reihe ist der Anfang der neuen), behalten ihre `id`.
    static func merge(_ alt: [LiveWord], with neu: [String]) -> [LiveWord] {
        let alteTexte = alt.map(\.text)
        var ueberlappung = 0
        for k in stride(from: min(alteTexte.count, neu.count), through: 1, by: -1)
        where Array(alteTexte.suffix(k)) == Array(neu.prefix(k)) {
            ueberlappung = k
            break
        }
        // Gegenprobe: Hat die Erkennung nur ein Wort an Ort und Stelle
        // korrigiert („Pro“ → „Probleme“), passen die Positionen besser als
        // eine Verschiebung — dann bleiben die übrigen Wörter ruhig stehen.
        let gleichePositionen = zip(alteTexte, neu).filter { $0 == $1 }.count
        if alt.count == neu.count, gleichePositionen > ueberlappung {
            return zip(alt, neu).map { $0.text == $1 ? $0 : LiveWord(id: UUID(), text: $1) }
        }
        let bleibend = Array(alt.suffix(ueberlappung))
        let dazu = neu.dropFirst(ueberlappung).map { LiveWord(id: UUID(), text: $0) }
        return bleibend + dazu
    }

    /// Steckt in diesen Samples (16 kHz) Sprache? Lautestes 0,1-s-Fenster über
    /// der Schwelle, ab der auch das Zuschneiden der Aufnahme Sprache annimmt.
    /// In Pausen spart das die Erkennung, und die Wörter bleiben stehen.
    static func hasVoice(_ samples: ArraySlice<Float>, threshold: Float = 0.004) -> Bool {
        let window = 1_600
        var start = samples.startIndex
        while start < samples.endIndex {
            let end = min(start + window, samples.endIndex)
            var sum: Float = 0
            for i in start..<end { sum += samples[i] * samples[i] }
            if (sum / Float(end - start)).squareRoot() > threshold { return true }
            start = end
        }
        return false
    }
}

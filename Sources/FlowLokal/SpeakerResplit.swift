import Foundation

/// Ein Zeitabschnitt in Sekunden ab Dateibeginn.
struct TimeSpan: Equatable, Sendable {
    let start: Double
    let end: Double
}

/// Schneidet einen langen Transkript-Abschnitt an den Sprecherwechseln.
///
/// Cohere Transcribe 2 liefert Abschnitte bis 30 s. Die Sprecherzuordnung vergibt
/// pro Abschnitt genau einen Sprecher — wechselt mittendrin die Person, ginge ein
/// Teil des Gesagten der falschen zu. Diese reine Funktion liefert die Spannen,
/// an denen der Abschnitt zu teilen ist.
enum SpeakerResplit {

    /// Kürzere Sprecherbereiche gelten als Einwurf („hm", „ja") und bleiben beim Nachbarn.
    static let minTurnSeconds: Double = 1.0

    /// `nil`, wenn im Abschnitt nur ein Sprecher (nach Zusammenlegen) redet.
    static func spans(of segment: TranscriptSegment, ranges: [SpeakerRange],
                      minTurnSeconds: Double = minTurnSeconds) -> [TimeSpan]? {
        // 1. Auf den Abschnitt beschneiden — Pyannote-Bereiche reichen oft darüber hinaus.
        var turns = ranges
            .map { SpeakerRange(speaker: $0.speaker, start: max($0.start, segment.start), end: min($0.end, segment.end)) }
            .filter { $0.end > $0.start }
            .sorted { $0.start < $1.start }

        // 2. Direkt folgende Bereiche desselben Sprechers zusammenlegen.
        turns = mergingNeighbours(turns)

        // 3. Einwürfe dem Vorgänger zuschlagen, am Anfang dem Nachfolger.
        var absorbed: [SpeakerRange] = []
        var carriedStart: Double?   // Beginn eines Einwurfs ohne Vorgänger
        for turn in turns {
            if turn.end - turn.start < minTurnSeconds {
                if let last = absorbed.last {
                    absorbed[absorbed.count - 1] = SpeakerRange(speaker: last.speaker, start: last.start, end: turn.end)
                } else if carriedStart == nil {
                    carriedStart = turn.start
                }
            } else {
                absorbed.append(SpeakerRange(speaker: turn.speaker, start: carriedStart ?? turn.start, end: turn.end))
                carriedStart = nil
            }
        }

        // 4. Durch das Schlucken können wieder gleiche Sprecher nebeneinander liegen.
        turns = mergingNeighbours(absorbed)

        // 5. Ein Sprecher: nichts zu teilen.
        guard turns.count > 1 else { return nil }

        // 6. Grenze in der Mitte zwischen zwei Bereichen (Lücke oder Überlappung).
        //    Verschachtelte Bereiche (B liegt ganz in A) könnten die Grenzen rückwärts
        //    laufen lassen — deshalb nie vor die vorige Grenze und nie hinter das Ende.
        var boundaries: [Double] = [segment.start]
        for i in 0..<(turns.count - 1) {
            let middle = (turns[i].end + turns[i + 1].start) / 2
            boundaries.append(min(max(middle, boundaries[i]), segment.end))
        }
        boundaries.append(segment.end)
        let spans = (0..<(boundaries.count - 1))
            .map { TimeSpan(start: boundaries[$0], end: boundaries[$0 + 1]) }
            .filter { $0.end - $0.start > 0 }
        return spans.count > 1 ? spans : nil
    }

    private static func mergingNeighbours(_ turns: [SpeakerRange]) -> [SpeakerRange] {
        var merged: [SpeakerRange] = []
        for turn in turns {
            if let last = merged.last, last.speaker == turn.speaker {
                merged[merged.count - 1] = SpeakerRange(speaker: last.speaker, start: last.start, end: max(last.end, turn.end))
            } else {
                merged.append(turn)
            }
        }
        return merged
    }
}

import Foundation
import MLXLLM
import MLXLMCommon
import MLXHuggingFace
import HuggingFace
import Tokenizers

/// `promptlab tempo <modell-id> …`: misst mehrere lokale Modelle mit dem Prompt
/// der App an echten Diktaten — Ladezeit, Speicher und Zeit je Aufbereitung.
///
/// Die Modelle laufen nacheinander im selben Prozess. Der Speicher wird als
/// Zuwachs gegenüber dem Stand vor dem Laden gemessen (`phys_footprint`, das
/// schließt die Metal-Puffer ein).
///
/// Der Bericht enthält echte Diktate — nicht ins Repo legen.
func tempoVergleich(modelle: [String]) async throws {
    let lauefe = 2
    var diktate = echteDiktate(anzahl: 10)
    diktate.insert(faelle[4], at: 0)

    struct Ergebnis { var id: String; var laden: Double; var speicherMB: Double; var zeiten: [Double]; var verworfen: Int }
    var ergebnisse: [Ergebnis] = []

    for id in modelle {
        print("\n████ \(id)")
        let vorher = speicherMB()
        let start = Date()
        let container: ModelContainer
        do {
            container = try await #huggingFaceLoadModelContainer(
                configuration: ModelConfiguration(id: id)
            ) { _ in }
        } catch {
            print("LADEN FEHLGESCHLAGEN: \(error)")
            continue
        }
        let laden = Date().timeIntervalSince(start)

        func lauf(_ text: String) async throws -> String {
            // Längengrenze: Qwen 3.5 lief beim längsten Diktat ohne Grenze
            // endlos weiter. Denkmodus aus, sonst misst man das Nachdenken mit.
            let session = ChatSession(container,
                                      instructions: FormatterPrompt.system(for: nil, termHint: nil),
                                      generateParameters: GenerateParameters(maxTokens: max(256, text.count / 2 + 200),
                                                                             temperature: 0.2),
                                      additionalContext: ["enable_thinking": false])
            return try await session.respond(to: FormatterPrompt.user(for: text))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Aufwärmen: Der erste Lauf kompiliert die Metal-Kernel.
        _ = try? await lauf("also das ist nur ein kurzer test")
        let speicher = speicherMB() - vorher
        print(String(format: "Laden %.1f s · Speicher +%.0f MB", laden, speicher))

        var zeiten: [Double] = []
        var verworfen = 0
        for (name, text) in diktate {
            print("\n═ \(name) (\(text.count) Zeichen)\nDIKTAT: \(text)")
            for i in 1...lauefe {
                let t0 = Date()
                let out = (try? await lauf(text)) ?? "FEHLER"
                let dauer = Date().timeIntervalSince(t0)
                zeiten.append(dauer)
                let u = urteil(text, out)
                if u != "ok" { verworfen += 1 }
                // Der zweite Lauf zählt nur für die Zeit; der Text ist bei
                // Temperatur 0,2 fast immer derselbe.
                if i == 1 { print("  [\(u) · \(String(format: "%.2f", dauer)) s] \(out)") }
                else { print("  [2. Lauf \(String(format: "%.2f", dauer)) s]") }
            }
        }
        ergebnisse.append(Ergebnis(id: id, laden: laden, speicherMB: speicher, zeiten: zeiten, verworfen: verworfen))
    }

    func median(_ z: [Double]) -> Double { z.isEmpty ? 0 : z.sorted()[z.count / 2] }
    print("\n════ ZUSAMMENFASSUNG (\(diktate.count) Diktate × \(lauefe) Läufe)")
    for e in ergebnisse {
        print(String(format: "%@ · Laden %.1f s · +%.0f MB · Median %.2f s · max %.2f s · verworfen %d",
                     e.id, e.laden, e.speicherMB, median(e.zeiten), e.zeiten.max() ?? 0, e.verworfen))
    }
}

/// Speicher des Prozesses in MB, wie ihn die Aktivitätsanzeige zeigt.
func speicherMB() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
}

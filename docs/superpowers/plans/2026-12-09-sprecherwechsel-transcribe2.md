# Sprecherwechsel bei Transcribe 2 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Bei Transcribe 2 mit Sprechertrennung beginnt in der Datei-Transkription an jedem Sprecherwechsel ein neuer Abschnitt statt nur alle 30 s.

**Architecture:** Der Erkenner meldet, ob seine Abschnitte grob sind. Ist das so, schneidet eine reine Funktion jeden Abschnitt, in dem mehrere Sprecher nennenswert reden, an den Sprecherwechseln in Zeitspannen. Nur diese Spannen werden neu erkannt. Danach läuft die bestehende `SpeakerAssignment.assign` unverändert und ordnet jedem Stück seinen Sprecher zu.

**Tech Stack:** Swift 6, XCTest, xcodegen.

**Spec:** `docs/superpowers/specs/2026-12-09-sprecherwechsel-transcribe2-design.md`

## Global Constraints

- Whisper und Anbieter ändern sich nicht. Der neue Weg greift nur, wenn der Erkenner `segmentsAreCoarse == true` meldet.
- Kein Abgleich über Modellnamen.
- Einwürfe unter 1,0 s hängen am Nachbarn.
- Scheitert die erneute Erkennung eines Stücks, bleibt das ursprüngliche Fenster stehen.
- Sprachbefehle (`SpeechCommands.apply`, nur wenn `job.options.commands`) und `dictionary.applyCorrections` laufen auf jedem neuen Stück wie heute je Abschnitt.
- Neue Quelldateien, die Tests brauchen, kommen in `project.yml` in die Quellenliste von `ShoutTests` (das Ziel listet Dateien einzeln).
- Test-Befehl: `xcodegen generate && xcodebuild test -project FlowLokal.xcodeproj -scheme ShoutTests -destination 'platform=macOS,arch=arm64' -skipPackagePluginValidation -skipMacroValidation 2>&1 | tail -25`

## Review Focus

- **Sprecherbereiche reichen über den Abschnitt hinaus:** Sie werden auf den Abschnitt beschnitten, die Spannen bleiben innerhalb `segment.start…segment.end`. Test in Task 1.
- **Überlappende Sprecher** (zwei reden gleichzeitig, Pyannote meldet Überlappung): Die Grenze liegt in der Mitte der Überlappung, die Spannen überlappen sich nicht. Test in Task 1.
- **Kurzer Einwurf am Anfang eines Abschnitts** (nicht in der Mitte): Er hängt am folgenden Sprecher, kein Absturz bei fehlendem Vorgänger. Test in Task 1.
- **Sprecherbereich ohne Abschnitt** (Lücke ohne Text): Keine leere Spanne, kein neu erkannter Leertext. Test in Task 1.
- **Erneute Erkennung liefert leeren Text** für alle Stücke eines Fensters: Das ursprüngliche Fenster bleibt, der Text geht nicht verloren. Abgedeckt in Task 2, Schritt 3.

---

### Task 1: Spannen an Sprecherwechseln (reine Funktion)

**Files:**
- Create: `Sources/FlowLokal/SpeakerResplit.swift`
- Modify: `project.yml` (Quellenliste `ShoutTests`, nach `Sources/FlowLokal/SpeakerAssignment.swift`)
- Test: `Tests/ShoutTests/SpeakerResplitTests.swift`

**Interfaces:**
- Consumes: `SpeakerRange(speaker:start:end:)`, `TranscriptSegment`
- Produces:
  ```swift
  struct TimeSpan: Equatable, Sendable { let start: Double; let end: Double }
  enum SpeakerResplit {
      static let minTurnSeconds: Double = 1.0
      /// `nil`, wenn im Abschnitt nur ein Sprecher (nach Zusammenlegen) redet.
      static func spans(of segment: TranscriptSegment, ranges: [SpeakerRange],
                        minTurnSeconds: Double = minTurnSeconds) -> [TimeSpan]?
  }
  ```

- [ ] **Step 1: Write the failing tests**

```swift
final class SpeakerResplitTests: XCTestCase {
    private func seg(_ s: Double, _ e: Double) -> TranscriptSegment { TranscriptSegment(text: "x", start: s, end: e) }
    private func r(_ sp: Int, _ s: Double, _ e: Double) -> SpeakerRange { SpeakerRange(speaker: sp, start: s, end: e) }

    func testEinSprecherLiefertNil() {
        XCTAssertNil(SpeakerResplit.spans(of: seg(0, 30), ranges: [r(0, 0, 30)]))
    }
    func testZweiSprecherGrenzeInDerLuecke() {
        XCTAssertEqual(SpeakerResplit.spans(of: seg(0, 30), ranges: [r(0, 0, 12), r(1, 12.5, 30)]),
                       [TimeSpan(start: 0, end: 12.25), TimeSpan(start: 12.25, end: 30)])
    }
    func testKurzerEinwurfWirdGeschluckt() {
        XCTAssertNil(SpeakerResplit.spans(of: seg(0, 30),
                                          ranges: [r(0, 0, 10), r(1, 10, 10.6), r(0, 10.6, 30)]))
    }
    func testKurzerEinwurfAmAnfangHaengtAmNachfolger() {
        XCTAssertNil(SpeakerResplit.spans(of: seg(0, 30), ranges: [r(1, 0, 0.5), r(0, 0.5, 30)]))
    }
    func testBereicheWerdenAufDenAbschnittBeschnitten() {
        XCTAssertEqual(SpeakerResplit.spans(of: seg(30, 60), ranges: [r(0, 20, 40), r(1, 40, 75)]),
                       [TimeSpan(start: 30, end: 40), TimeSpan(start: 40, end: 60)])
    }
    func testUeberlappungTeiltInDerMitte() {
        XCTAssertEqual(SpeakerResplit.spans(of: seg(0, 20), ranges: [r(0, 0, 11), r(1, 9, 20)]),
                       [TimeSpan(start: 0, end: 10), TimeSpan(start: 10, end: 20)])
    }
    func testDreiWechsel() {
        let spans = SpeakerResplit.spans(of: seg(0, 30), ranges: [r(0, 0, 8), r(1, 8, 18), r(0, 18, 30)])
        XCTAssertEqual(spans, [TimeSpan(start: 0, end: 8), TimeSpan(start: 8, end: 18), TimeSpan(start: 18, end: 30)])
    }
    func testKeineBereicheImAbschnittLiefertNil() {
        XCTAssertNil(SpeakerResplit.spans(of: seg(0, 30), ranges: [r(0, 40, 50)]))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: Test-Befehl aus den Global Constraints.
Expected: Build-Fehler „cannot find 'SpeakerResplit' in scope“.

- [ ] **Step 3: Implement `SpeakerResplit.spans` in `Sources/FlowLokal/SpeakerResplit.swift`**

Ablauf (die Tests legen ihn fest, die Reihenfolge ist wichtig):
1. Bereiche auf `segment.start…segment.end` beschneiden, leere verwerfen, nach `start` sortieren.
2. Direkt folgende Bereiche desselben Sprechers zusammenlegen.
3. Bereiche kürzer als `minTurnSeconds` dem Vorgänger zuschlagen, ohne Vorgänger dem Nachfolger.
4. Erneut gleiche Nachbarn zusammenlegen.
5. Höchstens ein Bereich übrig → `nil`.
6. Grenze zwischen Bereich i und i+1: `(i.end + (i+1).start) / 2`. Erste Spanne beginnt bei `segment.start`, letzte endet bei `segment.end`.

- [ ] **Step 4: Run tests to verify they pass**

Run: Test-Befehl. Expected: alle Tests grün, darunter die 8 neuen.

- [ ] **Step 5: Commit**

```bash
git add Sources/FlowLokal/SpeakerResplit.swift Tests/ShoutTests/SpeakerResplitTests.swift project.yml
git commit -m "Sprechertrennung: Spannen an Sprecherwechseln berechnen"
```

### Task 2: Grobe Abschnitte melden und neu erkennen

**Files:**
- Modify: `Sources/FlowLokal/SpeechEngine.swift` (Protokoll + Erweiterung)
- Modify: `Sources/FlowLokal/CohereSpeechEngine.swift`
- Modify: `Sources/FlowLokal/Transcriber.swift`
- Modify: `Sources/FlowLokal/FileTranscriptionQueue.swift:345-395`
- Modify: `Tests/ShoutTests/StubSpeechEngine.swift`
- Test: `Tests/ShoutTests/TranscriberRouterTests.swift`

**Interfaces:**
- Consumes: `SpeakerResplit.spans(of:ranges:)`, `TimeSpan` (Task 1)
- Produces:
  - `SpeechEngine.segmentsAreCoarse: Bool { get }` mit Standard `false` in einer Protokoll-Erweiterung.
  - `CohereSpeechEngine.segmentsAreCoarse` → `true`.
  - `Transcriber.segmentsAreCoarse: Bool { get async }` → `await engine?.segmentsAreCoarse ?? false`.

- [ ] **Step 1: Write the failing tests**

`StubSpeechEngine` bekommt einen Init-Parameter `coarse: Bool = false`, der `segmentsAreCoarse` setzt. In `TranscriberRouterTests`:

```swift
func testGrobeAbschnitteWerdenGemeldet() async throws {
    let t = Transcriber(makeEngine: { StubSpeechEngine(coarse: true) })
    try await t.load()
    let grob = await t.segmentsAreCoarse
    XCTAssertTrue(grob)
}
func testStandardSindFeineAbschnitte() async throws {
    let t = Transcriber(makeEngine: { StubSpeechEngine() })
    try await t.load()
    let grob = await t.segmentsAreCoarse
    XCTAssertFalse(grob)
}
```

(An den vorhandenen Init von `StubSpeechEngine` anpassen; er hat schon Parameter für Ergebnis und Bereitschaft.)

- [ ] **Step 2: Run tests to verify they fail**

Run: Test-Befehl. Expected: Build-Fehler „value of type 'Transcriber' has no member 'segmentsAreCoarse'“.

- [ ] **Step 3: Implement**

- Protokoll, Standard, Cohere, `Transcriber` wie in **Interfaces**.
- `FileTranscriptionQueue.process`:
  - Die Textbereinigung je Abschnitt aus der Schleife in `private func cleaned(_ text: String, commands: Bool) -> String?` ziehen. Sie trimmt, wendet Befehle und Korrekturen an und gibt `nil` bei leerem Ergebnis. Die Schleife nutzt sie, das Verhalten bleibt gleich.
  - Im Sprecher-Block nach `let ranges = try await separator.ranges(for: allSamples)` und **vor** `SpeakerAssignment.assign`: `if await transcriber.segmentsAreCoarse { collected = await resplit(collected, ranges: ranges, samples: allSamples, commands: useCommands) }`.
  - `private func resplit(_ segments: [TranscriptSegment], ranges: [SpeakerRange], samples: [Float], commands: Bool) async -> [TranscriptSegment]`:
    - Für jeden Abschnitt ohne `spans` bleibt er, wie er ist.
    - Mit `spans`:
      1. Jede Spanne als Ausschnitt aus `samples` nehmen, Indizes `Int(t * MediaDecoder.sampleRate)` auf `0…samples.count` begrenzen.
      2. `try? await transcriber.transcribeSegments(ausschnitt)`.
      3. Zeiten um `span.start` verschieben, Text mit `cleaned` bereinigen.
    - Liefert irgendeine Spanne `nil` (Fehler) **oder** ergeben alle Spannen zusammen keinen Text, bleibt der ursprüngliche Abschnitt.
  - `assign` danach unverändert: Es ordnet die neuen Stücke über die Überlappung dem richtigen Sprecher zu.

- [ ] **Step 4: Run tests to verify they pass**

Run: Test-Befehl. Expected: alles grün.

- [ ] **Step 5: Mac-Build prüfen**

Run: `xcodebuild -project FlowLokal.xcodeproj -scheme FlowLokal -configuration Debug -derivedDataPath build -skipPackagePluginValidation -skipMacroValidation build 2>&1 | tail -3`
Expected: `** BUILD SUCCEEDED **`. Den Debug-Build **nicht** starten (Memory: nur aus /Applications).

- [ ] **Step 6: Commit**

```bash
git add Sources/FlowLokal/SpeechEngine.swift Sources/FlowLokal/CohereSpeechEngine.swift Sources/FlowLokal/Transcriber.swift Sources/FlowLokal/FileTranscriptionQueue.swift Tests/ShoutTests/StubSpeechEngine.swift Tests/ShoutTests/TranscriberRouterTests.swift
git commit -m "Datei-Transkription: bei Transcribe 2 an Sprecherwechseln neu erkennen"
```

**Prüfung durch den Nutzer** (nach einem Release-Build in /Applications): Eine Datei mit zwei Sprechern und schnellen Wechseln mit Transcribe 2 Nano und eingeschalteter Sprechertrennung transkribieren. Die Sprecherwechsel liegen an den richtigen Stellen, nicht alle 30 s.

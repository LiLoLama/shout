# Umformen in jeder App Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Text in jeder App bei Bedarf umformen, auf drei einzeln abschaltbaren Wegen: Umformen-Taste mit Leiste (A), „Umformen“-Knopf an der Pille nach dem Diktat (B) und Diktat über markiertem Text als Anweisung (C). Dazu eigene Vorlagen, ein vom Aufbereitungs-Schalter entkoppelter Zauberstab und ein lokales Modell, das nur bei Bedarf geladen wird.

**Architecture:**
- **Reine Logik ohne AppKit, mit Tests:** Einstellungen, Leisten-Einträge, Gültigkeit des letzten Diktats, Zielwahl bei der Diktiertaste und Lebenszyklus des Modells im `Formatter`.
- **AppKit-Teile:** Bedienungshilfen, ⌘C/⇧←, Leiste und Pille. Sie liegen in eigenen Dateien und werden in der Release-App geprüft.
- **Steuerung:** Ein `RewriteController` verbindet alles. Die gesprochene Anweisung läuft über ein neues Diktat-Ziel `.rewrite`, damit Aufnahme und Erkennung den vorhandenen Weg nehmen.

**Tech Stack:** Swift 6, AppKit + SwiftUI, Carbon (`RegisterEventHotKey`), Accessibility (AXUIElement), XCTest, xcodegen.

**Spec:** `docs/superpowers/specs/2026-12-09-umformen-in-jeder-app-design.md`

## Global Constraints

- Jeder Weg ist einzeln abschaltbar. UserDefaults-Schlüssel: `rewrite.enabled`, `rewrite.key`, `rewrite.pillButton`, `rewrite.selectionDictation`. Alle Standardwerte sind `true`.
- Umformen-Taste: Rolle `.rewrite` in `ScratchpadSettings` mit Vorgabe ⌃⌥U (`keyCode: 32`). Sie läuft durch dieselbe Konfliktprüfung (`rejection`) wie die Notiz- und Eingangstaste.
- Die Leiste nimmt der Ziel-App nie den Fokus. Die Tasten 1–9, Leertaste, Esc und ↩ dürfen die Ziel-App nicht erreichen, solange die Leiste offen ist.
- Markierung lesen: für A erst Bedienungshilfen (`kAXSelectedTextAttribute`), dann ⌘C mit Wiederherstellung der Zwischenablage. Für C **nur** Bedienungshilfen.
- Letztes Diktat: Es gilt 60 s lang und nur, solange nicht getippt, geklickt oder die App gewechselt wurde. Wieder markieren geht über die Bedienungshilfen, sonst über ⇧← so oft, wie der Text Zeichen hat. **Nie ⌘Z.**
- Zurückschreiben immer mit `TextInjector.paste`. Bei nicht änderbarer Markierung landet das Ergebnis dauerhaft in der Zwischenablage, dazu ein Hinweis.
- Jedes Umform-Ergebnis kommt in den Verlauf (`history.add(ergebnis, raw: original)`), aber **nicht** in die Statistik.
- Fehler (kein Modell, leer, zu lang, Anbieterfehler): Der Originaltext bleibt, Fehlerton, Hinweis. Der Text kommt aus `NoteTransformRunner.message(for:)`.
- Modell: Ist die Aufbereitung an, bleibt es geladen wie heute. Ist sie aus, wird es bei Bedarf geladen (Umformen, `minutes`, `describeVoice`) und nach 600 s ohne Nutzung entladen.
- Oberflächentexte nur über `Loc.t` mit deutschem Schlüssel und englischer Übersetzung in `Localization.swift`. Keine doppelten Schlüssel, gerade Apostrophe beachten (Memory „Loc-Muster“).
- Neue Dateien mit Tests kommen in die Quellenliste von `ShoutTests` in `project.yml`.
- Debug-Builds werden nie gestartet. Geprüft wird in einer Release-App aus /Applications (Memory).
- Animationen (Leiste, Pillen-Zustand) baut Opus, nicht Sonnet oder Haiku (Memory).
- Test-Befehl: `xcodegen generate && xcodebuild test -project FlowLokal.xcodeproj -scheme ShoutTests -destination 'platform=macOS,arch=arm64' -skipPackagePluginValidation -skipMacroValidation 2>&1 | tail -25`
- Build-Befehl: `xcodebuild -project FlowLokal.xcodeproj -scheme FlowLokal -configuration Debug -derivedDataPath build -skipPackagePluginValidation -skipMacroValidation build 2>&1 | tail -3` → `** BUILD SUCCEEDED **`

## Review Focus

- **Leiste offen, Nutzer tippt eine Zahl:** Die Zahl darf nicht in der Ziel-App landen. Wird die Leiste geschlossen (Esc, Klick daneben, App-Wechsel, Umformen fertig), müssen alle vorübergehenden Tasten wieder abgemeldet sein. Sonst ließe sich „1“ systemweit nicht mehr tippen. Test in Task 5: Anmelden und Abmelden gehen immer paarweise, auch beim Schließen durch App-Wechsel.
- **Mehr als neun Vorlagen:** Die zehnte und weitere bekommen keine Zahl, bleiben aber per Klick erreichbar. Test in Task 2.
- **Diktat über Markierung, während C aus ist:** Es überschreibt wie heute. Test in Task 3.
- **Letztes Diktat mit Zeilenumbrüchen oder Emoji:** ⇧← zählt Zeichen (`String.count`), nicht UTF-16-Einheiten. Der Abgleich vor dem Cursor arbeitet in UTF-16 (AX-Bereiche). Tests in Task 3.
- **Umformen, während das Modell entladen ist und gerade lädt:** Der zweite Aufruf wartet auf dasselbe Laden statt doppelt zu laden. Test in Task 4.

---

### Task 1: Einstellungen und Umformen-Taste

**Files:**
- Create: `Sources/FlowLokal/RewriteSettings.swift`
- Modify: `Sources/FlowLokal/ScratchpadSettings.swift` (Rolle `.rewrite`, Vorgabe)
- Modify: `Sources/FlowLokal/HotkeyCombo.swift` (Vorgabe)
- Modify: `Sources/FlowLokal/Backup.swift` (Felder sichern und wiederherstellen, nach dem Muster von `ScratchpadSettings.BackupFields`)
- Modify: `project.yml` (`RewriteSettings.swift` ins Testziel)
- Test: `Tests/ShoutTests/RewriteSettingsTests.swift`

**Interfaces:**
- Produces:
  ```swift
  @MainActor final class RewriteSettings: ObservableObject {
      @Published var isEnabled: Bool          // "rewrite.enabled"
      @Published var keyEnabled: Bool         // "rewrite.key"
      @Published var pillButton: Bool         // "rewrite.pillButton"
      @Published var selectionDictation: Bool // "rewrite.selectionDictation"
      init(defaults: UserDefaults = .standard)
      var keyActive: Bool { get }             // isEnabled && keyEnabled
      var pillButtonActive: Bool { get }      // isEnabled && pillButton
      var selectionDictationActive: Bool { get } // isEnabled && selectionDictation
      var onChange: (() -> Void)?
  }
  extension HotkeyCombo { static let rewriteDefault = HotkeyCombo(keyCode: 32, flags: [.control, .option]) }
  // ScratchpadSettings.Role: case scratchpad, inbox, rewrite
  ```

- [ ] **Step 1: Write the failing tests**

```swift
@MainActor final class RewriteSettingsTests: XCTestCase {
    private func frisch() -> UserDefaults { let d = UserDefaults(suiteName: UUID().uuidString)!; return d }
    func testAllesStandardmaessigAn() {
        let s = RewriteSettings(defaults: frisch())
        XCTAssertTrue(s.keyActive); XCTAssertTrue(s.pillButtonActive); XCTAssertTrue(s.selectionDictationActive)
    }
    func testHauptschalterSchaltetAlleWegeAus() {
        let s = RewriteSettings(defaults: frisch()); s.isEnabled = false
        XCTAssertFalse(s.keyActive); XCTAssertFalse(s.pillButtonActive); XCTAssertFalse(s.selectionDictationActive)
    }
    func testWerteBleibenGespeichert() {
        let d = frisch(); RewriteSettings(defaults: d).pillButton = false
        XCTAssertFalse(RewriteSettings(defaults: d).pillButtonActive)
    }
    func testUmformenTasteHatVorgabe() {
        XCTAssertEqual(ScratchpadSettings(defaults: frisch()).combo(for: .rewrite), .rewriteDefault)
    }
    func testUmformenTasteKollidiertMitNotizTaste() {
        let s = ScratchpadSettings(defaults: frisch())
        XCTAssertNotNil(s.rejection(for: .scratchpadDefault, role: .rewrite, dictationKey: (0, 0, true)))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: Test-Befehl. Expected: Build-Fehler „cannot find 'RewriteSettings' in scope“.

- [ ] **Step 3: Implement** `RewriteSettings` wie in **Interfaces**. Jeder `didSet` schreibt den Schlüssel und ruft `onChange`. In `ScratchpadSettings.init` die Vorgabe je Rolle über einen `switch` statt des heutigen Zweiwege-Ausdrucks setzen. Backup: neue `RewriteSettings.BackupFields { enabled, key, pillButton, selectionDictation: Bool }` mit `backupFields`/`apply`. Die Taste läuft schon über `ScratchpadSettings.BackupFields.keys`, weil dort `Role.allCases` gilt.

- [ ] **Step 4: Run tests to verify they pass**

Run: Test-Befehl. Expected: grün.

- [ ] **Step 5: Commit**

```bash
git add Sources/FlowLokal/RewriteSettings.swift Sources/FlowLokal/ScratchpadSettings.swift Sources/FlowLokal/HotkeyCombo.swift Sources/FlowLokal/Backup.swift project.yml Tests/ShoutTests/RewriteSettingsTests.swift
git commit -m "Umformen: Einstellungen und Umformen-Taste"
```

### Task 2: Einträge der Leiste

**Files:**
- Create: `Sources/FlowLokal/RewriteMenu.swift`
- Modify: `project.yml` (Testziel)
- Test: `Tests/ShoutTests/RewriteMenuTests.swift`

**Interfaces:**
- Consumes: `BuiltinTransform` (`.instruction`, `.name`), `NoteTransform` (`name`, `prompt`)
- Produces:
  ```swift
  struct RewriteMenuItem: Equatable, Identifiable {
      enum Kind: Equatable { case builtin(BuiltinTransform), custom(UUID), lastInstruction }
      let id: String; let kind: Kind; let title: String; let instruction: String
      let digit: Int?      // 1…9 oder nil
  }
  enum RewriteMenu {
      /// Eingebaute zuerst, dann eigene. Die ersten neun bekommen 1–9. Die letzte Anweisung kommt ans Ende und hat keine Zahl.
      @MainActor static func items(custom: [NoteTransform], lastInstruction: String?) -> [RewriteMenuItem]
      /// Für die Tasten: Eintrag zur gedrückten Zahl.
      static func item(forDigit digit: Int, in items: [RewriteMenuItem]) -> RewriteMenuItem?
      /// keyCode der Zifferntasten 1–9 (US-Belegung): 18,19,20,21,23,22,26,28,25
      static let digitKeyCodes: [UInt16]
  }
  ```

- [ ] **Step 1: Write the failing tests**

```swift
@MainActor final class RewriteMenuTests: XCTestCase {
    private func eigene(_ n: Int) -> [NoteTransform] { (0..<n).map { NoteTransform(id: UUID(), name: "E\($0)", prompt: "P\($0)") } }
    func testEingebauteZuerstMitZahlen() {
        let items = RewriteMenu.items(custom: [], lastInstruction: nil)
        XCTAssertEqual(items.map(\.digit), [1, 2, 3, 4, 5])
        XCTAssertEqual(items.first?.kind, .builtin(.cleanUp))
    }
    func testAbDemZehntenKeineZahl() {
        let items = RewriteMenu.items(custom: eigene(6), lastInstruction: nil)
        XCTAssertEqual(items.count, 11)
        XCTAssertEqual(items[8].digit, 9); XCTAssertNil(items[9].digit); XCTAssertNil(items[10].digit)
    }
    func testLetzteAnweisungAmEndeOhneZahl() {
        let items = RewriteMenu.items(custom: [], lastInstruction: "freundlicher")
        XCTAssertEqual(items.last?.kind, .lastInstruction)
        XCTAssertEqual(items.last?.instruction, "freundlicher"); XCTAssertNil(items.last?.digit)
    }
    func testZifferFindetEintrag() {
        let items = RewriteMenu.items(custom: eigene(1), lastInstruction: nil)
        XCTAssertEqual(RewriteMenu.item(forDigit: 6, in: items)?.title, "E0")
        XCTAssertNil(RewriteMenu.item(forDigit: 7, in: items))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail** → Build-Fehler „cannot find 'RewriteMenu'“.
- [ ] **Step 3: Implement** wie in **Interfaces**. `id`: `builtin.<rawValue>`, `custom.<uuid>`, `last`.
- [ ] **Step 4: Run tests to verify they pass** → grün.
- [ ] **Step 5: Commit**

```bash
git add Sources/FlowLokal/RewriteMenu.swift project.yml Tests/ShoutTests/RewriteMenuTests.swift
git commit -m "Umformen: Einträge der Leiste mit Zahlentasten"
```

### Task 3: Letztes Diktat und Zielwahl bei der Diktiertaste

**Files:**
- Create: `Sources/FlowLokal/RecentDictation.swift`
- Modify: `Sources/FlowLokal/DictationTarget.swift`
- Modify: `project.yml` (Testziel)
- Test: `Tests/ShoutTests/RecentDictationTests.swift`, `Tests/ShoutTests/DictationTargetTests.swift` (anlegen oder erweitern, falls vorhanden)

**Interfaces:**
- Produces:
  ```swift
  enum RewriteSource: Equatable {
      case selection(text: String, editable: Bool)
      case recentDictation(text: String)
      var text: String { get }
  }
  // DictationTarget: neuer Fall
  case rewrite(source: RewriteSource, bundleID: String?)
  // isInstruction == true für .rewrite, formatterBundleID == nil, isFrontApp == false
  static func forDictationKey(panelIsKey: Bool, activeNote: UUID?, frontBundleID: String?,
                              selection: String? = nil, selectionDictation: Bool = false) -> DictationTarget

  struct RecentDictation: Equatable {
      static let window: TimeInterval = 60
      let text: String; let bundleID: String?; let insertedAt: TimeInterval
      private(set) var invalidated: Bool
      init(text: String, bundleID: String?, insertedAt: TimeInterval)
      mutating func invalidate()
      func isValid(now: TimeInterval, frontBundleID: String?) -> Bool
      var leftSteps: Int { get }   // text.count
      /// Bereich (UTF-16) des Diktats direkt vor dem Cursor, wenn er genau passt.
      static func rangeBeforeCursor(value: String, cursor: Int, text: String) -> NSRange?
  }
  ```

- [ ] **Step 1: Write the failing tests**

```swift
final class RecentDictationTests: XCTestCase {
    private let r = RecentDictation(text: "Hallo Welt", bundleID: "com.a", insertedAt: 100)
    func testGiltInnerhalbVon60s() { XCTAssertTrue(r.isValid(now: 159, frontBundleID: "com.a")) }
    func testAbgelaufen() { XCTAssertFalse(r.isValid(now: 161, frontBundleID: "com.a")) }
    func testAndereApp() { XCTAssertFalse(r.isValid(now: 110, frontBundleID: "com.b")) }
    func testNachTippenUngueltig() { var x = r; x.invalidate(); XCTAssertFalse(x.isValid(now: 101, frontBundleID: "com.a")) }
    func testSchritteZaehlenZeichen() {
        XCTAssertEqual(RecentDictation(text: "a\nb 👍🏽", bundleID: nil, insertedAt: 0).leftSteps, 5)
    }
    func testBereichVorDemCursor() {
        XCTAssertEqual(RecentDictation.rangeBeforeCursor(value: "Vorher Hallo Welt", cursor: 17, text: "Hallo Welt"),
                       NSRange(location: 7, length: 10))
    }
    func testBereichMitEmojiInUTF16() {
        XCTAssertEqual(RecentDictation.rangeBeforeCursor(value: "👍 Hi", cursor: 5, text: "Hi"), NSRange(location: 3, length: 2))
    }
    func testKeinTrefferWennTextNichtVorDemCursorSteht() {
        XCTAssertNil(RecentDictation.rangeBeforeCursor(value: "Hallo Welt!", cursor: 11, text: "Hallo Welt"))
    }
}

final class DictationTargetRewriteTests: XCTestCase {
    func testMarkierungMitCWirdAnweisung() {
        XCTAssertEqual(DictationTarget.forDictationKey(panelIsKey: false, activeNote: nil, frontBundleID: "com.a",
                                                       selection: "Text", selectionDictation: true),
                       .rewrite(source: .selection(text: "Text", editable: true), bundleID: "com.a"))
    }
    func testOhneCBleibtEsEinDiktat() {
        XCTAssertEqual(DictationTarget.forDictationKey(panelIsKey: false, activeNote: nil, frontBundleID: "com.a",
                                                       selection: "Text", selectionDictation: false),
                       .frontApp(bundleID: "com.a"))
    }
    func testLeereMarkierungIstKeine() {
        XCTAssertEqual(DictationTarget.forDictationKey(panelIsKey: false, activeNote: nil, frontBundleID: "com.a",
                                                       selection: "  \n", selectionDictation: true),
                       .frontApp(bundleID: "com.a"))
    }
    func testNotizPanelGehtVor() {
        let id = UUID()
        XCTAssertEqual(DictationTarget.forDictationKey(panelIsKey: true, activeNote: id, frontBundleID: "com.a",
                                                       selection: "Text", selectionDictation: true),
                       .scratchpad(noteID: id))
    }
    func testRewriteIstAnweisung() {
        XCTAssertTrue(DictationTarget.rewrite(source: .recentDictation(text: "x"), bundleID: nil).isInstruction)
    }
}
```

- [ ] **Step 2: Run tests to verify they fail** → Build-Fehler.
- [ ] **Step 3: Implement** wie in **Interfaces**. Die Markierung für C ist nach den Bedienungshilfen gelesen und gilt darum als `editable: true`. Ob sie wirklich änderbar ist, prüft Task 6 beim Zurückschreiben. `rangeBeforeCursor` arbeitet auf `value as NSString` und `text.utf16.count`.
- [ ] **Step 4: Run tests to verify they pass** → grün. Vorhandene `switch` über `DictationTarget` (z. B. `deliver`) bekommen einen Fall `.rewrite`, der vorerst nichts tut. Task 7 füllt ihn.
- [ ] **Step 5: Commit**

```bash
git add Sources/FlowLokal/RecentDictation.swift Sources/FlowLokal/DictationTarget.swift Sources/FlowLokal/AppDelegate.swift project.yml Tests/ShoutTests/RecentDictationTests.swift Tests/ShoutTests/DictationTargetTests.swift
git commit -m "Umformen: letztes Diktat und Ziel für Anweisungen auf Markierungen"
```

### Task 4: Modell bei Bedarf laden und entladen

**Files:**
- Modify: `Sources/FlowLokal/TextEngine.swift` (`unload`)
- Modify: `Sources/FlowLokal/LocalTextEngine.swift` (`unload`)
- Modify: `Sources/FlowLokal/Formatter.swift`
- Modify: `Tests/ShoutTests/StubTextEngine.swift` (`readyAfterPrepare`, `unloadCount`)
- Test: `Tests/ShoutTests/FormatterLifecycleTests.swift`

**Interfaces:**
- Produces:
  ```swift
  // TextEngine
  func unload() async            // Standard in einer Erweiterung: tut nichts (Anbieter)
  // Formatter
  struct Config { var minCharsForFormatting = 40; var idleUnloadSeconds: TimeInterval = 600 }
  func setKeepLoaded(_ keep: Bool) async   // true = Aufbereitung an
  func ensureLoaded() async                // lädt über die vorhandene loadChain, wenn nicht bereit
  ```
  `transform`, `minutes` und `describeVoice` rufen zuerst `ensureLoaded()` auf und zählen als Nutzung.

- [ ] **Step 1: Write the failing tests**

```swift
final class FormatterLifecycleTests: XCTestCase {
    func testTransformLaedtBeiBedarf() async throws {
        let stub = StubTextEngine(answers: ["Neu"], readyAfterPrepare: true)
        let f = Formatter(makeEngine: { stub })
        let out = try await f.transform("Alt", instruction: "x")
        XCTAssertEqual(out, "Neu")
        let n = await stub.prepareCount; XCTAssertEqual(n, 1)
    }
    func testZweiGleichzeitigeAufrufeLadenEinmal() async throws {
        let stub = StubTextEngine(answers: ["A", "B"], readyAfterPrepare: true, delay: .milliseconds(50))
        let f = Formatter(makeEngine: { stub })
        async let a = f.transform("x", instruction: "i"); async let b = f.transform("y", instruction: "i")
        _ = try await (a, b)
        let n = await stub.prepareCount; XCTAssertEqual(n, 1)
    }
    func testEntlaedtNachLeerlauf() async throws {
        let stub = StubTextEngine(answers: ["Neu"], readyAfterPrepare: true)
        let f = Formatter(config: .init(idleUnloadSeconds: 0.05), makeEngine: { stub })
        _ = try await f.transform("Alt", instruction: "x")
        try await Task.sleep(for: .milliseconds(200))
        let u = await stub.unloadCount; XCTAssertEqual(u, 1)
    }
    func testBleibtGeladenWennAufbereitungAn() async throws {
        let stub = StubTextEngine(answers: ["Neu"], readyAfterPrepare: true)
        let f = Formatter(config: .init(idleUnloadSeconds: 0.05), makeEngine: { stub })
        await f.setKeepLoaded(true)
        _ = try await f.transform("Alt", instruction: "x")
        try await Task.sleep(for: .milliseconds(200))
        let u = await stub.unloadCount; XCTAssertEqual(u, 0)
    }
}
```

- [ ] **Step 2: Run tests to verify they fail** → Build-Fehler (`readyAfterPrepare`, `unloadCount`, `idleUnloadSeconds`).
- [ ] **Step 3: Implement**
  - `StubTextEngine`: `readyAfterPrepare: Bool = false` (dann `isReady = false` bis `prepare`) und `unload()`, das `unloadCount` erhöht und `isReady = false` setzt.
  - `LocalTextEngine.unload`: `container = nil` und den MLX-Cache leeren (`MLX.GPU.clearCache()`, oder was die eingesetzte mlx-swift-Version dafür anbietet).
  - `Formatter`:
    - Bei jeder Nutzung den Leerlauf-Task neu starten. Er schläft `idleUnloadSeconds` und ruft dann, falls `!keepLoaded`, `engine?.unload()`.
    - `ensureLoaded` hängt sich an `enqueue(reset: false, …)`. Gleichzeitige Aufrufe warten deshalb auf dasselbe Laden.
- [ ] **Step 4: Run tests to verify they pass** → grün, auch die vorhandenen `Formatter*Tests`.
- [ ] **Step 5: Commit**

```bash
git add Sources/FlowLokal/TextEngine.swift Sources/FlowLokal/LocalTextEngine.swift Sources/FlowLokal/Formatter.swift Tests/ShoutTests/StubTextEngine.swift Tests/ShoutTests/FormatterLifecycleTests.swift
git commit -m "Aufbereitung: Modell bei Bedarf laden und nach Leerlauf entladen"
```

### Task 5: Text lesen und schreiben in fremden Apps, Tasten der Leiste

**Files:**
- Create: `Sources/FlowLokal/FocusedText.swift`
- Create: `Sources/FlowLokal/RewriteBarKeys.swift`
- Modify: `Sources/FlowLokal/TextInjector.swift`
- Test: `Tests/ShoutTests/RewriteBarKeysTests.swift` (nur die Paar-Logik)

**Interfaces:**
- Produces:
  ```swift
  enum FocusedText {
      struct Selection { let text: String; let editable: Bool }
      /// Nur über die Bedienungshilfen. `nil`, wenn nichts (oder nur Leerraum) markiert ist oder die App es nicht meldet.
      @MainActor static func selection() -> Selection?
      /// Markiert `text` direkt vor dem Cursor über die Bedienungshilfen. `false`, wenn das nicht geht.
      @MainActor static func reselectBeforeCursor(_ text: String) -> Bool
  }
  // TextInjector
  func copySelection() async -> String?          // ⌘C, max. 300 ms auf changeCount warten, Zwischenablage wiederherstellen
  func selectLeft(_ steps: Int)                   // ⇧← steps-mal, mit syntheticEventTag
  func copyPersistent(_ text: String)             // in die Zwischenablage, ohne Wiederherstellung und ohne Concealed-Marker

  @MainActor final class RewriteBarKeys {
      enum Key: Equatable { case digit(Int), space, escape, enter }
      init(register: @escaping (HotkeyCombo, @escaping () -> Void) -> AnyObject?,
           unregister: @escaping (AnyObject) -> Void)
      var onKey: (Key) -> Void
      func activate()      // meldet 1–9, Leertaste (49), Esc (53), ↩ (36) ohne Modifier an
      func deactivate()    // meldet alle wieder ab; mehrfach aufrufbar
      var isActive: Bool { get }
  }
  ```
  Im Betrieb bekommt `RewriteBarKeys` `register` als Closure, die ein `GlobalHotkey` baut, `register(_:)` aufruft und `onPress` setzt.

- [ ] **Step 1: Write the failing tests** (mit Zähl-Closures statt Carbon)

```swift
@MainActor final class RewriteBarKeysTests: XCTestCase {
    func testAktivierenMeldetZwoelfTastenAn() {
        var an = 0; let k = RewriteBarKeys(register: { _, _ in an += 1; return NSObject() }, unregister: { _ in })
        k.activate(); XCTAssertEqual(an, 12)
    }
    func testDeaktivierenMeldetAlleAbAuchDoppelt() {
        var ab = 0; let k = RewriteBarKeys(register: { _, _ in NSObject() }, unregister: { _ in ab += 1 })
        k.activate(); k.deactivate(); k.deactivate()
        XCTAssertEqual(ab, 12); XCTAssertFalse(k.isActive)
    }
    func testDoppeltesAktivierenMeldetNichtDoppeltAn() {
        var an = 0; let k = RewriteBarKeys(register: { _, _ in an += 1; return NSObject() }, unregister: { _ in })
        k.activate(); k.activate(); XCTAssertEqual(an, 12)
    }
    func testZifferWirdGemeldet() {
        var handler: [UInt16: () -> Void] = [:]
        let k = RewriteBarKeys(register: { c, h in handler[c.keyCode] = h; return NSObject() }, unregister: { _ in })
        var gedrueckt: RewriteBarKeys.Key?; k.onKey = { gedrueckt = $0 }
        k.activate(); handler[19]?()
        XCTAssertEqual(gedrueckt, .digit(2))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail** → Build-Fehler.
- [ ] **Step 3: Implement**
  - `RewriteBarKeys` wie in **Interfaces**. Ziffern über `RewriteMenu.digitKeyCodes`. Ob Carbon Tasten ohne Modifier wirklich verbraucht, zeigt erst die Release-Prüfung (Task 8). Tut es das nicht, wird `register` auf einen `CGEventTap` umgestellt, die Schnittstelle bleibt.
  - `FocusedText`:
    - Fokussiertes Element über `AXUIElementCreateSystemWide` und `kAXFocusedUIElementAttribute`.
    - Markierung über `kAXSelectedTextAttribute`.
    - `editable` über `AXUIElementIsAttributeSettable(kAXValueAttribute)`, ersatzweise `kAXSelectedTextAttribute`.
    - Wieder markieren:
      1. `kAXValueAttribute` und `kAXSelectedTextRangeAttribute` lesen.
      2. Den Bereich mit `RecentDictation.rangeBeforeCursor` bestimmen.
      3. Ihn über `kAXSelectedTextRangeAttribute` setzen.
  - `TextInjector`:
    - `copySelection` sichert die Zwischenablage wie `pasteWriting` und sendet ⌘C, getaggt mit `syntheticEventTag`.
    - Sie wartet, bis sich `changeCount` ändert (höchstens 300 ms), liest den String und stellt die Zwischenablage wieder her.
    - Ohne Änderung gibt sie `nil` zurück.
- [ ] **Step 4: Run tests to verify they pass** → grün. Build-Befehl → `BUILD SUCCEEDED`.
- [ ] **Step 5: Commit**

```bash
git add Sources/FlowLokal/FocusedText.swift Sources/FlowLokal/RewriteBarKeys.swift Sources/FlowLokal/TextInjector.swift project.yml Tests/ShoutTests/RewriteBarKeysTests.swift
git commit -m "Umformen: Markierung lesen, Text zurückschreiben, Tasten der Leiste"
```

### Task 6: Leiste und „Umformen“ an der Pille

**Files:**
- Create: `Sources/FlowLokal/RewriteBar.swift` (Panel + SwiftUI-Ansicht)
- Modify: `Sources/FlowLokal/RecordingIndicator.swift` (neuer Zustand `.offer`)

**Interfaces:**
- Consumes: `RewriteMenuItem` (Task 2), `RewriteBarKeys` (Task 5)
- Produces:
  ```swift
  @MainActor final class RewriteBar {
      var onPick: (RewriteMenuItem) -> Void
      var onSpeak: () -> Void
      var onClose: () -> Void
      /// header: „Markierung · 214 Zeichen“ oder „Letztes Diktat“ bzw. „Nichts zum Umformen markiert“ (dann ohne Einträge)
      func show(items: [RewriteMenuItem], header: String, below pillFrame: NSRect?)
      func close()     // ruft keys.deactivate(), blendet aus, ruft onClose genau einmal
      var isOpen: Bool { get }
  }
  // RecordingIndicator
  // Mode: case idle, armed, recording, processing, offer
  func showOffer(seconds: TimeInterval)     // „Umformen“ als klickbarer Knopf, danach finish()
  var onOffer: () -> Void                    // Klick auf den Knopf
  var frameOnScreen: NSRect? { get }         // für die Position der Leiste
  ```

- [ ] **Step 1: Leiste bauen.**
  - Nicht aktivierendes `NSPanel` (`.borderless, .nonactivatingPanel`, Ebene wie die Pille), direkt unter der Pille, im Pillen-Stil (`Theme.swift`).
  - **Inhalt laut Spec-Skizze:**
    - Zeilen mit Zifferntaste und Titel.
    - „↩ Letzte Anweisung: …“, falls vorhanden.
    - „␣ Sprechen: eigene Anweisung“.
    - „esc ✕“.
  - **Bedienung:**
    - Klick auf einen Eintrag ruft `onPick`.
    - `RewriteBarKeys.onKey` ordnet zu: Ziffer → Eintrag, ↩ → letzte Anweisung, Leertaste → `onSpeak`, Esc → `close`.
  - **Schließen:**
    - Klick daneben, beobachtet über einen globalen `leftMouseDown`/`rightMouseDown`-Monitor, solange die Leiste offen ist.
    - App-Wechsel über `NSWorkspace.didActivateApplicationNotification`.
  - Auf- und Zuklappen animiert, `accessibilityDisplayShouldReduceMotion` beachten.
- [ ] **Step 2: Pillen-Zustand `.offer` bauen.**
  - Größe ~110×30.
  - Text `Loc.t("Umformen")`, klickbar über den vorhandenen `FirstMouseHostingView`.
  - Nach `seconds` folgt `finish()`.
  - Ein neues Diktat oder `show()` beendet den Zustand sofort.
- [ ] **Step 3: Build-Befehl** → `BUILD SUCCEEDED`. Test-Befehl → grün.
- [ ] **Step 4: Commit**

```bash
git add Sources/FlowLokal/RewriteBar.swift Sources/FlowLokal/RecordingIndicator.swift
git commit -m "Umformen: Leiste unter der Pille und Knopf nach dem Diktat"
```

### Task 7: Steuerung und Verdrahtung

**Files:**
- Create: `Sources/FlowLokal/RewriteController.swift`
- Modify: `Sources/FlowLokal/AppDelegate.swift`
- Modify: `Sources/FlowLokal/Localization.swift`

**Interfaces:**
- Consumes: alles aus den Tasks 1–6, außerdem `Formatter.transform`, `DictationHistory.add(_:raw:)`, `NoteTransformRunner.message(for:)` und `toast.showInfo`.
- Produces:
  ```swift
  @MainActor final class RewriteController {
      var recent: RecentDictation?
      func openFromKey()                                // A
      func openForRecent()                              // B (Klick auf „Umformen“)
      func apply(instruction: String, source: RewriteSource, bundleID: String?) async   // gemeinsamer Kern
      func dictationInserted(_ text: String, bundleID: String?)   // setzt recent, zeigt ggf. showOffer(seconds: 4)
      func userActivity()                               // Tippen/Klick: recent?.invalidate()
  }
  ```

- [ ] **Step 1: `RewriteController` bauen.**
  - **`openFromKey`:**
    1. `FocusedText.selection()`.
    2. Sonst `await injector.copySelection()`, dann `.selection(text:, editable: true)`.
    3. Sonst ein gültiges `recent` als `.recentDictation`.
    4. Sonst die Leiste mit „Nichts zum Umformen markiert“.
  - **Leiste:** Sie zeigt `RewriteMenu.items(custom: transformStore.custom, lastInstruction: transformRunner.lastInstruction)`.
    - `onPick` → `apply(item.instruction, …)`.
    - `onSpeak` → `startRecording(target: .rewrite(source:, bundleID:))`.
  - **`apply`:**
    1. Pille `showProcessing`, dann `formatter.transform(source.text, instruction:)`.
    2. Bei `.recentDictation` zuerst `FocusedText.reselectBeforeCursor(text)`, sonst `injector.selectLeft(recent.leftSteps)`.
    3. Bei `.selection(editable: false)`: `copyPersistent` und Hinweis `Loc.t("Umgeformt – liegt in der Zwischenablage")`, sonst `injector.paste(ergebnis)`.
    4. `history.add(ergebnis, raw: source.text)`.
    5. `recent` auf das Ergebnis setzen, damit man gleich weiter umformen kann.
    6. Ton `.done`.
  - **Fehler:** Ton `.error` und `toast.showInfo(NoteTransformRunner.message(for: error))`. Der Text bleibt.
  - Eine gesprochene Anweisung wird zu `transformRunner.lastInstruction`, wie im Zauberstab.
- [ ] **Step 2: In `AppDelegate` verdrahten.**
  - **Umformen-Taste:**
    - Eigener `rewriteKey = GlobalHotkey()`, `onPress` → `rewriteController.openFromKey()`.
    - Angemeldet in einer `applyRewriteHotkey()`, wenn `rewriteSettings.keyActive` gilt und keine Tastenaufnahme läuft.
    - Aufgerufen von denselben Stellen wie `applyScratchpadHotkeys()` sowie über `rewriteSettings.onChange`.
    - `applyScratchpadHotkeys` meldet `.rewrite` nicht an.
  - **C in `startRecording`:**
    - Nur wenn `rewriteSettings.selectionDictationActive` gilt und das Ziel die App vorne wäre: `FocusedText.selection()?.text` an `forDictationKey(…, selection:, selectionDictation: true)`.
    - Die Abfrage läuft synchron und ohne ⌘C.
  - **`stopAndProcess`:** Bei `.rewrite` keine Aufbereitung und keine Sprachbefehle (`isInstruction`).
  - **`deliver`:** Der Fall `.rewrite` ruft `await rewriteController.apply(instruction: final, source:, bundleID:)`.
  - **Nach dem Einfügen** (`.frontApp`): `rewriteController.dictationInserted(final, bundleID:)`. Der Knopf erscheint nur, wenn `rewriteSettings.pillButtonActive` gilt.
  - **Ungültig machen:**
    - In `route(_:local:)` ruft jedes nicht synthetische `keyDown` `rewriteController.userActivity()` auf.
    - Neue globale Monitore für `.leftMouseDown` und `.rightMouseDown` tun dasselbe.
    - Ein App-Wechsel ist in `isValid` abgedeckt.
  - **Modell:**
    - Beim Start `loadFormatter()` nur aufrufen, wenn `formattingEnabled` gilt oder `EngineSelection.decide(for: .text) == .remote`.
    - `await formatter.setKeepLoaded(formattingEnabled)` beim Start und bei jedem Umschalten.
  - **Zauberstab:** `transformRunner.isAvailable = rewriteSettings.isEnabled && (Hardware.lokaleModelle || EngineSelection.decide(for: .text) == .remote)` statt `ready && formattingEnabled`.
- [ ] **Step 3: Einstellungen.**
  - Ein Abschnitt `ConsolePanel(title: Loc.t("Umformen"))` in `SettingsView`, direkt nach dem Schalter für die Aufbereitung.
  - **Inhalt:**
    - Hauptschalter.
    - Umformen-Taste: Schalter plus Tastenzeile wie `tastenZeile` in `NotesView`, für die Rolle `.rewrite`.
    - „Umformen an der Pille nach dem Diktat“.
    - „Markierten Text per Diktat umformen“, Hilfetext: `Loc.t("Markieren und diktieren formt den Text um, statt ihn zu ersetzen.")`.
    - Darunter `TransformSettingsSection(store: transformStore)`.
  - Unter-Schalter sind ausgegraut, solange der Hauptschalter aus ist.
- [ ] **Step 4: Texte.** Jeden neuen `Loc.t`-Schlüssel ins englische Wörterbuch eintragen. Danach auf doppelte Schlüssel prüfen: `grep -o '^ *"[^"]*":' Sources/FlowLokal/Localization.swift | sort | uniq -d` → keine Ausgabe.
- [ ] **Step 5: Test-Befehl** → grün. **Build-Befehl** → `BUILD SUCCEEDED`. Der iOS-Build ist nicht betroffen: Die neuen Dateien stehen nicht in der iOS-Quellenliste. Mit `xcodebuild -project FlowLokal.xcodeproj -scheme ShoutMobile -destination 'generic/platform=iOS' -skipPackagePluginValidation -skipMacroValidation build 2>&1 | tail -3` → `BUILD SUCCEEDED` bestätigen. Ändert sich ein gemeinsamer Typ wie `DictationTarget` oder `Formatter`, der auch auf iOS gebaut wird, dort ebenfalls nachziehen.
- [ ] **Step 6: Commit**

```bash
git add Sources/FlowLokal/RewriteController.swift Sources/FlowLokal/AppDelegate.swift Sources/FlowLokal/SettingsView.swift Sources/FlowLokal/Localization.swift
git commit -m "Umformen in jeder App: Taste, Pillen-Knopf und Diktat über Markierung"
```

### Task 8: Prüfung in der Release-App

**Files:** keine Codeänderung, außer was die Prüfung aufdeckt.

- [ ] **Step 1:** Release bauen und lokal nach /Applications installieren, wie bei 1.15.0 (Memory „Mac-Release-Ablauf“). **Nicht veröffentlichen.**
- [ ] **Step 2: Der Nutzer prüft diese Liste.**
  - **A in Notizen/TextEdit** (Bedienungshilfen-Weg): markieren, ⌃⌥U, „2“ → Mail ersetzt die Markierung. In TextEdit erscheint **keine** „2“.
  - **A in Slack oder Chrome** (⌘C-Weg): wie oben. Die Zwischenablage hat danach wieder den alten Inhalt.
  - **A auf einer Webseite** (nicht änderbar): Das Ergebnis liegt in der Zwischenablage, ein Hinweis erscheint.
  - **B:** diktieren, „Umformen“ an der Pille klicken, „1“ → das Diktat wird ersetzt. Dasselbe in Slack (⇧←-Weg).
  - **B nach Tippen:** diktieren, ein Zeichen tippen, Knopf klicken → „Nichts zum Umformen markiert“.
  - **C:** Satz markieren, Diktiertaste, „mach das freundlicher“ → ersetzt. Ist C aus, überschreibt dasselbe wie früher.
  - **Esc und App-Wechsel schließen die Leiste.** Danach lässt sich „1“ überall normal tippen.
  - **Schalter:** Jeder Schalter einzeln aus schaltet genau seinen Weg ab. Der Hauptschalter aus schaltet alles ab, auch den Zauberstab.
  - **Lokales Modell mit Aufbereitung aus:** Die Aktivitätsanzeige zeigt nach dem Start keinen Modellspeicher. Nach dem ersten Umformen ist er da, nach 10 min wieder weg.
- [ ] **Step 3:** Gefundene Fehler beheben, jeweils mit Test, wo die Logik betroffen ist. Danach Release neu bauen und erneut prüfen.
- [ ] **Step 4:** Aufräumen laut Memory: `build/` und `build-ios/` bei lsregister abmelden und in den Papierkorb, ebenso das DMG im Repo-Wurzelordner.

# Umformen in jeder App

Stand: 09.12.2026 · Design, noch nicht umgesetzt

## Worum es geht

Seit Transcribe 2 im „clean“-Modus erkennt, ist der Rohtext fürs Diktat meist
schon fertig: Füllwörter, Stottern, Satzzeichen und Großschreibung stimmen.
Der Nutzer hat die Aufbereitung nach jedem Diktat deshalb ausgeschaltet. Sie
kostete rund 1–2 s Wartezeit (ChatGPT-Abo über das Netz, lokal Gemma 4 E4B
~1,4 s), ohne dass sie für die meisten Diktate noch nötig war.

Was ohne Sprachmodell fehlt, braucht er nur manchmal: einen Text als Mail
gliedern, zusammenfassen, als Liste setzen, übersetzen oder frei umformulieren.
Das soll **bei Bedarf** gehen, direkt in der App, in der er gerade schreibt, und
nicht mehr bei jedem Diktat.

Dafür gibt es in shout. schon fast alles, nur an der falschen Stelle: Der
Zauberstab in den Notizen kann Vorlagen und gesprochene Anweisungen auf Text
anwenden, eigene Vorlagen („Eigene Transforms“) lassen sich in den
Einstellungen anlegen. Er wirkt aber nur im Notiz-Panel.

## Ziele

Drei Wege zum Umformen, **jeder einzeln in den Einstellungen abschaltbar**
(Wunsch des Nutzers: maximale Freiheit):

- **A · Umformen-Taste:** In einer beliebigen App Text markieren, eine eigene
  Taste drücken. Unter der Pille klappt die Umformen-Leiste auf. Ohne
  Markierung wirkt sie auf das letzte Diktat (siehe B).
- **B · Knopf an der Pille:** Nach dem Einfügen eines Diktats zeigt die Pille
  ein paar Sekunden lang „Umformen“. Ein Klick öffnet dieselbe Leiste für das
  gerade eingefügte Diktat.
- **C · Diktiertaste mit Markierung:** Ist beim Start der Diktiertaste in der
  App Text markiert, gilt das Gesprochene als Anweisung für diesen Text („mach
  das freundlicher“). Keine Leiste.
  **Bewusst in Kauf genommen:** Heute ersetzt ein Diktat über markiertem Text
  die Markierung (schnelles Korrigieren eines Worts). Ist C an, entfällt das:
  Markieren und Diktieren formt dann um. Ist C aus, bleibt das heutige
  Überschreiben. Entscheidung des Nutzers am 09.12.2026: C ist standardmäßig an.

Dazu:

- **Eigene Vorlagen** erscheinen in der Leiste, dieselben wie im Zauberstab.
- **Zauberstab und Aufbereitung entkoppeln:** Heute ist der Zauberstab in den
  Notizen aus, sobald die Aufbereitung aus ist
  (`transformRunner.isAvailable = ready && formattingEnabled`). Künftig hängen
  Zauberstab, A, B und C am Schalter fürs Umformen, nicht am Schalter für die
  Aufbereitung nach jedem Diktat.

## Nicht-Ziele

- Kein macOS-Kontextmenü (Dienste-Menü), kein Weg über das Notiz-Panel. Beides
  verworfen.
- Kein Sprach-Vorsatz („Als Mail: …“) und keine automatische Aufbereitung je
  App. Verworfen.
- Keine eigene Taste je Vorlage in dieser Runde (Wispr Flow hat das, ⌥1 …).
  Die Zahlentasten in der Leiste decken es ab.
- iPhone: Dort gibt es keine Pille und kein Einfügen in fremde Apps; nicht in
  dieser Runde. Windows: späterer Port, siehe „Offen für später“.

## Anti-Ziele (wäre ein Fehlschlag, auch wenn es technisch läuft)

- **Tastendrücke landen in der fremden App.** Drückt der Nutzer in der offenen
  Leiste „2“, darf keine „2“ die Markierung überschreiben.
- **Ein normales Diktat wird langsamer oder anders.** C darf ein Diktat ohne
  Markierung nie verzögern. Einzige gewollte Änderung: Diktat über Markierung
  formt bei eingeschaltetem C um (siehe Ziele).
- **Text geht verloren.** Scheitert das Umformen oder das Zurückschreiben,
  bleibt der Originaltext stehen, und das Ergebnis liegt in der
  Zwischenablage mit einem Hinweis.
- **Die Zwischenablage des Nutzers wird zerstört.** Jeder Umweg über die
  Zwischenablage stellt sie danach wieder her, wie heute beim Einfügen.
- **Ein lokales Modell belegt dauerhaft Gigabytes**, obwohl nur selten
  umgeformt wird.

## Bauwege (gewählt: Leiste an der Pille)

1. **Leiste an der Pille (gewählt).** Ein kleines, nicht aktivierendes Panel im
   Stil der Pille direkt darunter. Die Ziel-App behält den Fokus, das Ergebnis
   landet also sicher an der richtigen Stelle. A und B teilen sich die Leiste,
   C braucht keine. Am meisten neuer Code.
2. **macOS-Menü am Mauszeiger.** Wenig Aufwand, aber shout. müsste kurz den
   Fokus nehmen, in manchen Apps geht dabei die Markierung verloren, es sieht
   nicht nach shout. aus, und B bräuchte trotzdem etwas an der Pille.
3. **Über das Notiz-Panel.** Markierung in eine Notiz, dort Zauberstab, dann
   „Zurück einfügen“. Nutzt am meisten Vorhandenes, ist aber nicht im Text und
   kostet zwei Schritte mehr.

Der Nutzer hat am 09.12.2026 Weg 1 gewählt.

## Die Leiste

```
┌───────────────────────────────────────────────┐
│  ● Umformen · 214 Zeichen            esc ✕    │
│  1 Aufräumen   2 Als Mail   3 Zusammenfassen  │
│  4 To-do-Liste 5 Ins Englische  6 Meine …     │
│  ↩ Letzte Anweisung: „freundlicher“           │
│  ␣ Sprechen: eigene Anweisung                 │
└───────────────────────────────────────────────┘
```

- **Inhalt:** die fünf eingebauten Vorlagen aus `NoteTransform`, danach die
  eigenen aus `TransformStore`, in dieser Reihenfolge. Die ersten neun bekommen
  die Zahlentasten 1–9, weitere sind per Klick erreichbar. Gibt es eine letzte
  gesprochene Anweisung (`NoteTransformRunner.lastInstruction`), steht sie als
  eigene Zeile darin.
- **Bedienung:** Zahl oder Klick wendet die Vorlage an. Leertaste startet die
  Aufnahme einer eigenen Anweisung (die Pille zeigt dabei wie gewohnt die
  Aufnahme, wieder Leertaste oder die Diktiertaste beendet sie). Esc schließt.
  Klick daneben oder Wechsel der App schließt ebenfalls.
- **Während des Umformens:** Die Pille zeigt die vorhandene
  Verarbeiten-Animation, die Leiste schließt sich.
- **Kopfzeile:** worauf die Leiste wirkt, „Markierung · 214 Zeichen“ oder
  „Letztes Diktat“. So sieht der Nutzer, ob die Markierung erkannt wurde.

**Tasten ohne Fokus (Vorgabe):** Die Leiste nimmt der Ziel-App den Fokus nicht.
Die Tasten 1–9, Leertaste, Esc und ↩ müssen trotzdem bei shout. ankommen und
dürfen die fremde App **nicht** erreichen. Die heutigen `NSEvent`-Monitore sehen
Tasten nur mit, sie schlucken sie nicht. Vorschlag: Solange die Leiste offen
ist, diese Tasten vorübergehend als Carbon-Hotkeys registrieren (über das
vorhandene `GlobalHotkey`, das `RegisterEventHotKey` nutzt und Tasten
verbraucht) und beim Schließen wieder abmelden. Ob das ohne Modifier sauber
geht, prüft der erste Schritt der Umsetzung; Ersatzweg ist ein `CGEventTap`.

## Woher der Text kommt und wohin er geht

**Lesen der Markierung (A):**

1. Über die Bedienungshilfen: `kAXSelectedTextAttribute` des fokussierten
   Elements. Schnell, ohne Zwischenablage.
2. Liefert das nichts (häufig in Browsern und Electron-Apps wie Slack und
   Notion): ⌘C senden, Zwischenablage lesen, Zwischenablage wiederherstellen.

**Lesen der Markierung (C):** **nur** über die Bedienungshilfen, nie über ⌘C.
C prüft bei jedem Druck der Diktiertaste, und ein ⌘C bei jedem Diktat würde die
Zwischenablage ständig anfassen und Zeit kosten. Findet die Abfrage nichts, ist
es ein ganz normales Diktat. In Apps, die ihre Markierung nicht melden, gibt es
C darum nicht; A geht dort trotzdem.

**Das letzte Diktat (B, und A ohne Markierung):**

- Gilt nur, solange seit dem Einfügen nichts anderes passiert ist: kein Tippen,
  kein App-Wechsel, und höchstens eine kurze Zeit vergangen (Vorschlag 60 s,
  wie Wispr Flow). Sonst zeigt die Leiste nur „Nichts zum Umformen markiert“.
- Auch ein **Mausklick** beendet das Fenster für „letztes Diktat“, weil er den
  Cursor versetzen kann. *(Entscheidung des Designers nach der Prüfung.)*
- Zum Ersetzen muss der eingefügte Text wieder markiert werden:
  1. Über die Bedienungshilfen den Bereich direkt vor dem Cursor markieren,
     wenn er genau `lastInsertedText` entspricht
     (`kAXSelectedTextRangeAttribute`).
  2. Geht das nicht (Browser, Electron): so oft ⇧← senden, wie das Diktat
     Zeichen hat. Das ist dort verlässlich, weil seit dem Einfügen weder
     getippt noch geklickt wurde.
  3. **Kein blindes ⌘Z.** Es kann zu viel oder etwas anderes rückgängig machen.
  *(Entscheidung des Designers nach der Prüfung.)*

**Zurückschreiben:** immer über das vorhandene Einfügen (`TextInjector.paste`),
das die Markierung ersetzt und die Zwischenablage wiederherstellt. Danach geht
⌘Z in der Ziel-App wie gewohnt.

**Nicht bearbeitbare Markierung** (Webseite, PDF, gelesene Mail, Terminal-
Ausgabe): Meldet die Bedienungshilfe das Element als nicht änderbar, wird nicht
eingefügt, sondern das Ergebnis liegt in der Zwischenablage, mit Hinweis
(„Zusammengefasst – liegt in der Zwischenablage“). Auf dem ⌘C-Weg lässt sich
das nicht prüfen; dort wird eingefügt wie sonst. Damit dabei nichts verloren
geht, landet **jedes Umform-Ergebnis im Verlauf** (mit dem Original als Rohtext),
wie ein Diktat, aber ohne Zählung in der Statistik.
*(Entscheidung des Designers nach der Prüfung.)*

**Wenn etwas schiefgeht:** Modell nicht bereit, Fehler, leeres Ergebnis oder
Text zu lang (`TransformPrompt.maxLength`): Originaltext bleibt, Fehlerton,
kurzer Hinweis (`toast`). Liegt ein Ergebnis vor, kann aber nicht eingefügt
werden (keine Bedienungshilfen-Freigabe): Ergebnis in die Zwischenablage, wie
heute beim Diktat.

## Das Sprachmodell

- Umgeformt wird mit dem Modell, das unter „Aufbereitung“ eingestellt ist
  (ChatGPT-Abo, anderer Anbieter oder lokal), über `Formatter.transform`. Es
  gibt kein zweites Modell.
- **Laden bei Bedarf, für alle Nutzer des Modells:** Heute lädt
  `loadFormatter()` das Modell bei jedem App-Start, auch wenn die Aufbereitung
  aus ist. Künftig gilt für den ganzen `Formatter`:
  - Aufbereitung nach jedem Diktat **an**: wie heute beim Start laden und
    geladen lassen.
  - Aufbereitung **aus** und Modell lokal: beim Start nicht laden. Jeder
    Aufruf, der das Modell braucht, lädt es bei Bedarf: Umformen (A, B, C,
    Zauberstab), Protokolle bei Datei- und Meeting-Transkription
    (`Formatter.minutes`) und Stimmprofile (`describeVoice`). Jeder davon zählt
    als Nutzung. Nach einer Zeit ohne Nutzung (Vorschlag 10 min,
    Builder-Entscheidung) wird es entladen.
  - Die Pille zeigt beim Laden die Verarbeiten-Animation.
  - „Verfügbar“ heißt künftig: Umformen an und ein Modell eingestellt, nicht
    mehr „geladen“. Der Zauberstab richtet sich danach.
  *(Entscheidung des Designers nach der Prüfung.)*
- Bei einem Anbieter gibt es nichts zu laden.
- **Messwerte als Orientierung (M5 Max, Prompt der App, 11 echte Diktate):**
  Gemma 4 E4B ~1,4 s Median, ~5,2 GB; Gemma 4 E2B ~0,5 s, ~2,7 GB, streicht aber
  Inhalt. Weitere kleine Modelle (Qwen 3.5, LFM2.5, Ministral 3) werden noch
  gemessen; eine Empfehlung im Modellkatalog ist nicht Teil dieses Designs.

## Einstellungen

Ein neuer Abschnitt „Umformen“ (Platz: neben „Eigene Transforms“, die dorthin
mitwandern dürfen):

- **Umformen** an/aus: Hauptschalter. Aus heißt: keine Leiste, kein Knopf,
  kein C, Zauberstab in Notizen aus.
- **Umformen-Taste** (A): an/aus plus Tastenwahl mit dem vorhandenen
  Tasten-Recorder. Standardtaste ist Builder-Entscheidung; sie darf mit den
  Diktier-, Notiz- und Eingangstasten nicht kollidieren.
- **„Umformen“ an der Pille nach dem Diktat** (B): an/aus.
- **Markierten Text per Diktat umformen** (C): an/aus.
- **Eigene Transforms:** wie heute (Liste, Hinzufügen, Bearbeiten, Löschen).

Standardwerte: Umformen an, A an, B an, C an (C vom Nutzer bestätigt, die
übrigen Vorschlag). Der Hilfetext zu C sagt, dass markieren und diktieren dann
umformt statt ersetzt.

Die Aufbereitung nach jedem Diktat bleibt ein eigener Schalter wie heute.

## Texte

Alle neuen Oberflächentexte über `Loc.t` mit deutschem Text als Schlüssel und
englischer Übersetzung in `Localization.swift` (doppelte Schlüssel lassen die
App abstürzen, siehe Memory „Loc-Muster“).

## Tests

Reine Logik kommt testbar in eigene Dateien, ohne AppKit:

- Wann gilt „letztes Diktat“ noch (Zeit, Tippen, App-Wechsel)?
- Welche Vorlage hat welche Zahlentaste (eingebaut, eigene, mehr als neun)?
- Entscheidung für C: Markierung vorhanden → Anweisung, sonst Diktat.
- Der Abgleich „Text vor dem Cursor == lastInsertedText“ für das
  Wieder-Markieren.

Das Lesen und Schreiben über die Bedienungshilfen und die Leiste selbst prüft
der Nutzer in der installierten Release-App (Debug-Builds werden nicht
gestartet, siehe Memory).

## Was der Builder entscheidet

- Standardtaste für A, genaue Zeitgrenzen (letztes Diktat, Entladen).
- Aussehen und Animation der Leiste im Stil der Pille (Animationen mit Opus,
  siehe Memory).
- Ob die Tasten über Carbon-Hotkeys oder einen Event-Tap geschluckt werden.
- Aufteilung in Dateien und Typen.

## Offen für später

- Windows-Port (C#) mit derselben Logik.
- Eigene Taste je Vorlage.
- Live-Text in der Pille (vorgemerkt im Transcribe-2-Plan).

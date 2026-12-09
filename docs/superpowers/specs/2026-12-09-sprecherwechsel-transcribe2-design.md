# Sprecherwechsel bei Transcribe 2

Stand: 09.12.2026 · kurzes Design, noch nicht umgesetzt

**Warum:** Die Datei-Transkription ordnet Sprecher je Abschnitt zu
(`SpeakerAssignment.assign`, größte zeitliche Überlappung gewinnt). Whisper
liefert satzweise Abschnitte, Transcribe 2 über FluidAudio 0.18.6 aber nur einen
Abschnitt je Fenster von bis zu 30 s, weil Wortzeitmarken fehlen. Mit
Sprechertrennung bekäme so ein ganzes 30-s-Fenster einen Sprecher, auch wenn
darin drei Personen reden. Das ist gröber als vor 1.15.0 und soll vor dem
Release behoben sein.

**Ziel:** Bei Transcribe 2 mit Sprechertrennung beginnt ein neuer Abschnitt an
jedem Sprecherwechsel. **Nicht-Ziel:** Whisper und Anbieter ändern sich nicht,
dort bleibt alles beim Alten (Wunsch des Nutzers).

**Bauwege:**

1. **Gemischte Fenster nachträglich neu erkennen (gewählt).** Nach der
   Sprechertrennung jedes Fenster prüfen, in dem mehr als ein Sprecher
   nennenswert spricht. Nur diese an den Sprecherwechseln zerschneiden und die
   Stücke noch einmal erkennen. Fenster mit einem Sprecher bleiben, wie sie
   sind. Kostet bei Nano fast nichts, beim großen Modell nur den gemischten
   Anteil.
2. Erst trennen, dann erkennen: alle Fenster an Sprecherwechseln bilden, bevor
   überhaupt erkannt wird. Sauberer, aber der Text erscheint erst nach der
   Sprechertrennung statt fortlaufend, und die Reihenfolge im Ablauf ändert sich
   für alle Erkenner.
3. Auf Wortzeitmarken von FluidAudio warten. Unbekannt, wann sie kommen.

**Design:**

- Woran shout. erkennt, dass die Abschnitte grob sind: eine Eigenschaft am
  Erkenner (`SpeechEngine`, Standard „fein“), die `CohereSpeechEngine` auf
  „grob“ setzt. Kein Abgleich über Modellnamen.
- Sprecherbereiche desselben Sprechers, die direkt aufeinander folgen, werden
  zusammengelegt. Einwürfe unter etwa 1 s hängen am Nachbarn, damit kein
  einzelnes „Ja.“ als eigener Abschnitt erscheint.
- Ein Stück über 30 s wird wie bisher mit `CohereTranscript.windows` in einer
  Pause geteilt.
- Sprachbefehle und Wörterbuch-Korrekturen laufen auf den neu erkannten Stücken
  genauso wie heute je Abschnitt.
- Die Logik (Fenster + Sprecherbereiche → zu wiederholende Stücke mit Sprecher)
  ist eine reine Funktion mit Tests, ohne Modell.
- Scheitert die erneute Erkennung eines Stücks, bleibt das ursprüngliche
  Fenster mit der bisherigen Zuordnung stehen.

**Dem Builder überlassen:** genaue Schwellen („nennenswert“, Mindestlänge eines
Einwurfs) und wo die Funktion liegt.

# Cohere Transcribe 2 als lokale Erkennung

Stand: 08.12.2026 · Schritte 1–4 umgesetzt (macOS + iOS), Schritt 0 auf die
Meeting-Clips verkürzt. Offen: Diktat-Messung, Windows (5), Cohere-API (6),
Release (7).

**Abweichung vom Plan:** FluidAudio 0.18.6 liefert für Transcribe 2 noch keine
Wortzeitmarken. Ein Segment ist darum ein Fenster (bis 30 s) mit seinen echten
Zeitgrenzen, nicht ein Satz.

## Ziel

Transcribe 2 (2B) und Transcribe 2 Nano sollen auf dem Mac und auf dem iPhone
als lokale Erkennung neben Whisper wählbar sein. Der Grund ist der Vergleich vom
08.12.2026, der im Scratchpad liegt und nicht im Repo:

- In der Stille erfindet Transcribe 2 nichts. Whisper liefert dort „Vielen Dank.“.
- Bei Fachwörtern und Komposita liegt Transcribe 2 deutlich öfter richtig.
- Auf der GPU läuft es etwa dreimal so schnell.

Whisper bleibt im Katalog und vorerst auch Standard.

## Laufzeit: FluidAudio (Core ML)

Seit FluidAudio [v0.18.6](https://github.com/FluidInference/FluidAudio/releases/tag/v0.18.6)
vom 08.12.2026 laufen beide Modelle über dieselbe `CoherePipeline`:
`CohereAsrConfig.Model.transcribe2Nano` bzw. `.transcribe2`.

| | 2.0 Nano | 2.0 |
|---|---|---|
| Download | ~0,55 GB (INT8-Encoder 345 MB, FP16-Decoder 160 MB) | ~4 GB (nur FP16, INT8 zerstört die Ausgabe) |
| Speicher im Betrieb (RSS) | ~80 MB | ~4,2 GB |
| Rechenzeit je 35-s-Fenster (ANE, M5 Pro) | 70–95 ms | ~1,3 s |
| Modelle auf Hugging Face | `FluidInference/cohere-transcribe-2.0-nano-coreml` (`q8/`, `f16/`) | `FluidInference/cohere-transcribe-2.0-coreml` (`f16/`) |

Was FluidAudio dafür mitbringt:

- **Sprache:** wird erkannt, wenn `language: nil` übergeben wird.
- **Modus:** `transcriptMode: .clean` oder `.verbatim`.
- **Zeitmarken:** Wortzeitmarken als `wordTimings` im 10-ms-Raster.

Warum FluidAudio und nicht die anderen Wege:

- **Keine fremden Abhängigkeiten:** Es kommt kein Konflikt mit dem gepinnten
  swift-transformers oder mit MLX zustande.
- **Gleiche Plattformen:** macOS 14 und iOS 17 als Mindeststand, genau wie bei
  shout.
- **Gleiche Technik wie heute:** Es ist Core ML auf der ANE wie bei WhisperKit,
  also kein zweiter MLX-Speicherverbraucher neben dem Textmodell.

Rückfallweg, falls FluidAudio scheitert: `CohereTranscribeASR` aus
[soniqo/speech-swift](https://github.com/soniqo/speech-swift) läuft auf MLX und
nutzt die `aufklarer/Cohere-Transcribe-2B-MLX-*`-Gewichte. Es kommt dem
gemessenen Tempo am nächsten, nutzt laut Spokenly aber auf macOS 15 die GPU
nicht.

**Offen und zuerst zu messen:** Der Vergleich lief über mlx-audio auf der GPU
mit 0,4 s je 50 s Audio. Core ML auf der ANE ist für das 2B-Modell mit ~1,3 s je
Fenster langsamer. Für ein 30-s-Diktat ist das noch tragbar, das muss die
Messung in Schritt 0 aber bestätigen.

## Schritte

### 0. Messen, bevor Code entsteht

Das Tempo und die Texte der Core-ML-Modelle auf diesem Mac prüfen:

1. `fluidaudiocli` bauen.
2. `cohere-transcribe --model 2.0-nano` und `--model 2.0` auf die Clips aus
   `scratchpad/ct2/out/clips/` laufen lassen, je einmal mit `--transcript-mode
   clean` und `verbatim`.
3. Danach dieselben Läufe auf 5–10 echte Diktate.
4. Zum Vergleich WhisperKit über den Weg der App, nicht über mlx-whisper.

Ergebnis: eine kleine Tabelle mit Zeit je Diktat und den auffälligen
Unterschieden. Ist das 2B-Modell auf Core ML zu langsam, bekommt der Mac nur
Nano, oder das 2B-Modell läuft über den MLX-Rückfallweg.

### 1. Abhängigkeit

- **Wo:** `FluidAudio` ab 0.18.6 in `Package.swift` und in `project.yml`
  eintragen, für macOS und für `ShoutMobile`.
- **Größe:** FluidAudio bringt TTS, Diarisierung und ein NeMo-xcframework mit.
  Die App-Größe vorher und nachher vergleichen. Abschalten lässt sich das erst
  mit Swift-6.2-Traits, und dafür müsste `swift-tools-version` angehoben werden.
  Das ist ein eigener Schritt, und nur nötig, wenn die Größe stört.

### 2. Modellkatalog

`ModelCatalog.Option` bekommt eine Art (`.whisper` / `.cohere`). Dann erkennt
`EngineFactory` am Eintrag, welche Engine sie bauen muss, statt am ID-Muster.

- **macOS:**
  - `cohere-2.0-nano` als „Transcribe 2 Nano“, ~0,5 GB, ab 8 GB RAM.
  - `cohere-2.0` als „Transcribe 2“, ~4 GB, ab 16 GB RAM.
- **iOS:** nur Nano. Auf älteren iPhones prüfen, ob die INT8-Variante läuft;
  sonst `f16/` mit 685 MB nehmen.
- **Empfehlung (`recommendedASR`):** bleibt bis nach Schritt 7 unverändert.

### 3. `CohereSpeechEngine` (neu, analog zu `LocalSpeechEngine`)

Ein `actor`, der `SpeechEngine` umsetzt.

**`prepare`:**

- Die Modelle laden über FluidAudio.
- **Ablageort:** derselbe Basisordner wie bei den anderen Modellen
  (`ModelPaths`). Wird ein Ordner gewählt, geht er an FluidAudio als Modellordner.
- **Rückfall:** Bei `allowDownload: false` wird nur aus dem Cache geladen. Wie
  bei WhisperKit gilt: niemals mitten im Diktat ein Download.
- **Fortschritt:** geht an `onProgress`, damit iOS den Download zeigt.

**`transcribe`:**

1. **Zerlegen:** Die Aufnahme mit `AudioWindows.split(maxSeconds: 33,
   searchSeconds: 5)` zerlegen, statt FluidAudios Gleitfenster mit 5 s
   Überlappung zu nehmen. Das bisherige Verhalten bleibt damit gleich: Es wird in
   Pausen geschnitten und ohne Überlappung. Die Doppelung „bekommen. kommen“ aus
   dem Test entstand genau an einer solchen Überlappungsnaht.
2. **Erkennen:** Jedes Fenster geht mit `language` an die Pipeline (`nil` heißt
   automatisch erkennen) und mit `transcriptMode: .clean`.
3. **Segmente bilden:** Aus den `wordTimings` Satzsegmente machen und um
   `offsetSeconds` verschieben. Die Datei-Transkription braucht diese Segmente,
   und `TranscriptPlausibility.swallowedStart` braucht den Start des ersten
   Segments.

**`warmUp`:** wie bisher eine Sekunde Stille.

**Was Tests bekommt:** Die Segmentbildung kommt als reine Funktion in eine
eigene Datei im Testziel, also Wortzeitmarken + Fensterversatz → Segmente. Die
Engine selbst bleibt wie `LocalSpeechEngine` außerhalb.

### 4. Verdrahtung

- **Engine wählen:** `EngineFactory.speech()` und `speechFallback()` bauen je
  nach Art des gewählten Katalogeintrags `LocalSpeechEngine` oder
  `CohereSpeechEngine`.
- **iOS:** `MobileEngine`, Onboarding und Einstellungen zeigen den Katalog
  bereits generisch an. Dort reicht der Eintrag in `project.yml` (die
  Quellenliste von `ShoutMobile`).
- **Intel:** bleibt gesperrt (`Hardware.lokaleModelle`). Core ML liefe dort
  zwar, aber ungetestet und ohne ANE.
- **Filter für „Vielen Dank.“:** bleibt aktiv. Er schadet nicht und fängt einen
  Ausreißer ab, falls doch einmal einer vorkommt.

### 5. Windows

Auf Windows gibt es kein Core ML. Ein lokaler Weg wäre GGUF über CrispASR
(Nano Q8 ~530 MB) oder ONNX. Das ist ein eigenes Vorhaben mit eigener Messung
und kommt nicht in diese Version. Windows bleibt vorerst bei Whisper.net.

### 6. Cohere-API als Anbieter (optional, alle drei Plattformen)

Ein Eintrag im `ProviderCatalog`:

- `baseURL` `https://api.cohere.com/v2`, mit `canAudio` und ohne `canText`.
- `RemoteSpeechEngine` muss `language=auto` senden, wenn keine Sprache gesetzt
  ist. Cohere verlangt das Feld.

Vorher mit einem Testschlüssel zwei Dinge klären: die exakte Modell-ID
(`cohere-transcribe-2.0` oder `transcribe-2.0`) und die Preise. Die Preise je
Minute sind noch nicht veröffentlicht.

### 7. Prüfen und ausliefern

- Tests: `swift test` und die Windows-Tests mit `~/.dotnet/dotnet`.
- Ein Testlauf der installierten App aus `/Applications`. Gewechselt wird erst
  dann, kein Debug-Build.
- **Texte:** Einträge in „Neu in shout.“ und im CHANGELOG. Neue
  Oberflächentexte nach dem Loc-Muster, also mit dem deutschen Text als
  Schlüssel.
- **Standard umstellen:** Neue Installationen auf Apple Silicon bekommen
  Transcribe 2 erst nach etwa einer Woche Eigenbetrieb ohne Auffälligkeiten.
  Bestehende Nutzer behalten ihre Wahl.

## Entscheidungen

| Frage | Vorschlag |
|---|---|
| Welche Modelle | Beide auf dem Mac, nur Nano auf dem iPhone. Schritt 0 kann das ändern. |
| Clean oder verbatim | Clean für Diktat und Dateien. Ein Schalter erst, wenn jemand wörtliche Protokolle braucht. |
| Standard ab wann | Nach Eigenbetrieb, nicht mit der ersten Version. |
| Windows | Später, eigenes Vorhaben. |

## Vorgemerkt für danach (09.12.2026)

**Live-Text in der Pille.** Nano erkennt 30 s Audio in unter 0,1 s auf der ANE.
Während der Aufnahme lassen sich darum fertige Abschnitte schon erkennen und die
letzten ein bis drei gesprochenen Wörter in der Pille zeigen. Wie viele Wörter
gut aussehen, muss ein Test zeigen. Abschaltbar in den Einstellungen. Nebeneffekt:
Beim Loslassen bleibt nur der Rest zu erkennen, lange Diktate sind sofort da.

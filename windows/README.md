# shout. für Windows

Die Windows-Version von [shout.](https://github.com/LiLoLama/shout) — vollständig
lokale, private Diktier-App. Gleiches Prinzip wie am Mac: Hotkey drücken,
sprechen, fertig formatierter Text landet im aktiven Fenster. Nichts verlässt
den Rechner.

## Tech-Stack (bewusst anders als am Mac)

| Baustein | macOS | Windows |
|---|---|---|
| App | Swift/AppKit-Menüleisten-App | C# / .NET 8 Tray-App (WinForms) |
| Spracherkennung | WhisperKit (ANE) | **whisper.cpp** via [Whisper.net](https://github.com/sandrohanea/whisper.net) |
| KI-Formatierung | MLX (Gemma) | **llama.cpp** via [LLamaSharp](https://github.com/SciSharp/LLamaSharp) (Qwen 2.5) |
| Einfügen | CGEvent-Paste | Zwischenablage + simuliertes Strg+V |
| Hotkey (umschalten) | Carbon-Hotkey | `RegisterHotKey` |
| Hotkey (halten) | Event-Tap | Tastatur-Hook (`WH_KEYBOARD_LL`) |

Whisper-Modelle (ggml) und LLMs (GGUF) werden beim ersten Start automatisch von
Hugging Face geladen und unter `%LOCALAPPDATA%\shout\models\` gecached.
Nutzerdaten (Wörterbuch, Verlauf, Statistik, Einstellungen) liegen als JSON
unter `%APPDATA%\shout\`.

**Backups sind plattformübergreifend kompatibel:** Die Datei `shout-backup.json`
aus der Mac-/iOS-App lässt sich hier importieren (und umgekehrt) — Wörterbuch,
Verlauf, Statistiken und geteilte Einstellungen wandern mit.

## Installieren

1. `shout-win-Setup.exe` aus dem neuesten
   [Windows-Release](https://github.com/LiLoLama/shout/releases?q=windows) laden.
2. Ausführen — **kein Administrator nötig** (installiert nach
   `%LOCALAPPDATA%\shout`), Verknüpfungen landen im Startmenü und auf dem
   Desktop. Fehlt die **.NET 8 Desktop Runtime**, installiert das Setup sie mit.
3. Beim ersten Start lädt shout. das empfohlene Whisper-Modell.

Wer nichts installieren möchte, nimmt `shout-win-Portable.zip` — dann gibt es
allerdings keine automatische Aktualisierung (siehe unten).

## Aktualisieren

Installierte Kopien halten sich selbst aktuell ([Velopack](https://velopack.io),
das Windows-Pendant zu Sparkle in der Mac-App): beim Start wird still gegen die
GitHub-Releases geprüft, eine neue Version im Hintergrund geladen und gemeldet,
sobald sie bereitliegt — ein Neustart über das Tray-Menü übernimmt sie. Manuell
geht es über **Tray-Menü → „Nach Aktualisierungen suchen …"** oder
**Einstellungen → Allgemein → Automatisch aktualisieren → „Jetzt prüfen"**.

## Neuigkeiten

Die Windows-App führt ein eigenes Update-Log in `windows/CHANGELOG.md` (eigene
Versionsnummern, nicht die der Mac-App; Format steht im Kopf der Datei). Die Datei
wird in die Exe eingebettet. Die Seite **Neuigkeiten** zeigt alle Einträge bis zur
laufenden Version; Einträge mit `zeigen: ja` erscheinen nach einem Update einmal im
Fenster „Neu in shout.". Vor jedem Release einen Abschnitt für die neue Version
ergänzen.

## Bauen

Voraussetzungen: [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0)
(oder neuer). Kein Visual Studio nötig.

```powershell
cd windows
dotnet run --project src/Shout          # Entwicklung
dotnet publish src/Shout -c Release
# → verteilbarer Ordner unter src/Shout/bin/Release/net8.0-windows/publish/
```

### Tests

```powershell
cd windows
dotnet test tests/Shout.Tests           # läuft auf JEDEM System, auch Mac/Linux
```

Das Testprojekt zielt bewusst auf `net8.0` statt `net8.0-windows` und verlinkt die
zu prüfenden Quelldateien, statt die App zu referenzieren: Geprüft wird reine
Textlogik (Abschnitte, Sprachbefehle, Protokoll-Zerlegung, Untertitel, der Schutz
vor Modell-Antworten, das Lernen aus Korrekturen, der Doppeltipp). Damit lässt sich
der Port auch dort prüfen, wo er zum großen Teil entsteht — am Mac. Der Workflow
[`windows-ci.yml`](../.github/workflows/windows-ci.yml) baut zusätzlich bei jeder
Änderung unter `windows/` die App auf einem Windows-Runner.

Zum Ausführen braucht der Zielrechner die **.NET 8 Desktop Runtime**
(einmaliger ~55-MB-Download; Windows bietet ihn beim ersten Start automatisch an).

### Release erzeugen

```powershell
dotnet tool install -g vpk --version 1.2.0   # einmalig
cd windows
./release.ps1                                 # Version aus der csproj
```

Legt in `windows/release/` das Setup, die Portable-ZIP und den Update-Feed
(`releases.win.json`) ab. Veröffentlichen erledigt der Workflow
[`windows-release.yml`](../.github/workflows/windows-release.yml) — auf zwei
Wegen, die dasselbe Ergebnis haben:

```bash
git tag windows-v1.0.0 && git push origin windows-v1.0.0
```

Oder **ohne lokales Repo**: auf GitHub unter **Actions → Windows-Release → Run
workflow** die Version eintragen und „Veröffentlichen" ankreuzen. Ohne den Haken
wird nur gebaut und das Ergebnis als Artefakt abgelegt — der Probelauf. Den Tag
setzt der Workflow im Veröffentlichungsfall selbst, auf genau den Commit, den er
gebaut hat.

Wichtig: `releases.win.json` und die `.nupkg` müssen mit ins Release, sonst
finden installierte Kopien keine Aktualisierung.

Hinweis: Bewusst OHNE `-r win-x64 --self-contained` und OHNE
`PublishSingleFile` — beides plättet den `runtimes/`-Ordner, und das
LLamaSharp-CPU-Backend braucht seine AVX-Varianten (avx/avx2/avx512/noavx)
als Unterordner, weil llama.cpp die passende erst zur Laufzeit wählt
(NETSDK1152-Konflikt).

Hinweis: Auf macOS/Linux lässt sich das Projekt mit
`dotnet build -p:EnableWindowsTargeting=true` kompilieren (reiner
Compile-Check) — ausführen kann es nur Windows.

## Erste Schritte

Beim allerersten Start führt ein **Assistent** in fünf Schritten durch alles
Nötige: Willkommen, Mikrofon-Probe (mit Pegelbalken und Geräteauswahl),
Tastenkombination samt Aufnahme-Art, Sprachmodell-Download und ein Probediktat
direkt im Fenster. Danach öffnet sich das Hauptfenster; wer den Assistenten
schließt, bekommt ihn beim nächsten Start noch einmal.

1. App starten → oranger Ring erscheint im Infobereich (System-Tray).
2. Beim ersten Start lädt shout. das empfohlene Whisper-Modell (Empfehlung
   richtet sich nach dem Arbeitsspeicher).
3. **Strg + Alt + Leertaste** (änderbar) startet/stoppt das Diktat. Alternativ
   Doppelklick auf das Tray-Icon.
   > Ist die Kombination belegt — die Claude-Desktop-App hält sie z. B.
   > systemweit —, probiert shout. selbst eine Ausweich-Kombination
   > (Strg+Umschalt+Leertaste, dann weitere), speichert sie und sagt per
   > Hinweis, worauf es jetzt hört. Ändern lässt sich das jederzeit unter
   > „Aufnahme & Text".
4. Der erkannte Text wird ins aktive Fenster eingefügt und liegt zusätzlich in
   der Zwischenablage. Aus dem Tray-Menü lässt er sich **noch einmal einfügen**
   oder **korrigieren** — was du dort ausbesserst, lernt das Wörterbuch fürs
   nächste Mal. Das Diktat wird als „nicht in den Verlauf" gekennzeichnet und
   landet damit weder in der Windows-Zwischenablage-Historie (Win+V) noch in der
   Cloud-Zwischenablage.

**Aufnahme-Art** (Aufnahme & Text → Aufnahme-Art), wie am Mac:

- **Umschalten** (Standard): einmal drücken startet, nochmal drücken stoppt.
  Läuft über `RegisterHotKey` — günstig, kann aber belegt sein.
- **Doppeltipp**: zweimal kurz tippen startet, einmal tippen stoppt. Der erste
  Tipp lässt die Pille sichtbar pulsen, damit man weiß, dass er angekommen ist.
- **Halten**: Tasten gedrückt halten, beim Loslassen wird eingefügt. Dafür
  hängt shout. einen Tastatur-Hook ein, denn `RegisterHotKey` kennt kein
  Loslassen. Der Hook sieht die Tasten vor allen Hotkeys anderer Programme und
  verschluckt die eigene Kombination — im Halten-Modus gibt es also keine
  Kollisionen. Nur die selbst gesendeten Tastendrücke (das Strg+V beim
  Einfügen) überspringt er; Makro-Tastaturen und AutoHotkey lösen weiterhin aus.
  „Von selbst aufhören" wirkt nur im Umschalt-Modus — beim Halten stoppt das
  Loslassen.

Als Taste geht auch eine **Funktionstaste allein** (F1–F24) oder eine **einzelne
Modifier-Taste** (drücken und loslassen, z. B. Alt rechts) — beides kennt
`RegisterHotKey` nicht, dafür hängt shout. dann den Tastatur-Hook ein. Eine reine
Modifier-Taste wird dabei NICHT verschluckt: Auf deutschen Tastaturen ist Alt rechts
die AltGr-Taste, und ohne sie gäbe es kein @ und keine eckigen Klammern mehr.

Während der Aufnahme erscheint die **Pille** am Bildschirmrand: eine
pegelreaktive Wellenform zwischen ✕ (verwerfen) und ✓ (einfügen). Sie lässt sich
mit der Maus frei verschieben; Ecke und „immer anzeigen" stehen in den
Einstellungen. Die Einstellungen öffnest du über das Tray-Menü — oder mit
`shout.exe --settings` (eine bereits laufende Instanz holt ihr Fenster nach vorn).

## Externe Anbieter (optional)

Standardmäßig läuft alles auf diesem Rechner. Wer möchte, kann **jeden der beiden
Schritte einzeln** stattdessen an einen selbst gewählten, OpenAI-kompatiblen
Anbieter geben — unter **Modelle → „Wo transkribiert wird" / „Wo aufbereitet
wird"**. Beide sind unabhängig: lokal transkribieren und extern aufbereiten geht
genauso wie Groq fürs Audio und EURouter für den Text.

Mitgeliefert sind Vorlagen für OpenAI, OpenRouter, EURouter, Groq, Lemonfox,
Mistral, DeepSeek, Anthropic, Google Gemini, xAI, Ollama, LM Studio und „Eigener
Endpunkt". Eine Vorlage ist **reine Daten** — ein neuer Anbieter ist ein
Listeneintrag, kein Code, weil ein einziger OpenAI-kompatibler Client für alle
reicht. Ollama und LM Studio laufen auf dem eigenen Rechner; damit verlässt auch
in dieser Betriebsart nichts das eigene Netz.

- **Schlüssel** liegen mit **DPAPI** verschlüsselt in
  `%APPDATA%\shout\anbieter-schluessel.json`, an dein Windows-Benutzerkonto
  gebunden (das Gegenstück zur Keychain am Mac). Sie stehen nie in `settings.json`,
  nie im Backup und nie im Protokoll — auch nicht in Fehlermeldungen.
- **Ohne hinterlegten Schlüssel wird lokal gearbeitet, nicht gescheitert.** Das
  fängt einen importierten Sicherungsstand ab: Die Einstellung reist mit, der
  Schlüssel nicht.
- **„Verbindung testen"** prüft über die Modell-Liste statt über einen
  Probe-Aufruf: kostet nichts und prüft genau die drei Dinge, die schiefgehen —
  Adresse, Schlüssel und ob das Modell dort existiert.
- **Kosten** stehen gemessen in den Einstellungen und auf der Statistik-Seite:
  Token-Zahlen kommen aus jeder Antwort, Audio-Sekunden zählt shout. selbst. Die
  Preistabelle ist eine Näherung und sagt das auch; abgerechnet wird beim Anbieter.
- **Scheitert die Transkription beim Anbieter**, übernimmt ein bereits vorhandenes
  lokales Modell — aber nur aus dem Cache, nie mit Download mitten im Diktat.
- Bei Anbietern **ohne Zeitmarken** (OpenRouter etwa dokumentiert keine) entsteht
  ein Ersatzsegment über die ganze Länge: Diktat und `.txt` gehen weiter,
  Untertitel werden unbrauchbar. Die Vorlage sagt das vorher.

## Performance-Hinweise

- Standard ist das **CPU-Backend** — läuft überall, braucht keinen speziellen
  Treiber. Whisper Small ist damit auf modernen CPUs flott; Large v3 Turbo
  will einen kräftigen Rechner.
- Für NVIDIA-GPUs kann in `Shout.csproj` das Paket
  `Whisper.net.Runtime.Cuda` bzw. `LLamaSharp.Backend.Cuda12` ergänzt werden,
  für breite GPU-Unterstützung `Whisper.net.Runtime.Vulkan` — die Erkennung
  wird damit um ein Vielfaches schneller.

## Sprache

Sprachbefehle („Komma", „Punkt", „neue Zeile") gibt es auf **beiden Sprachen** —
auf Englisch als „comma", „period"/„full stop", „new line", „new paragraph". Welche
Tabelle greift, entscheidet die Diktier-Sprache; bei „Automatisch" gelten beide.

Die Oberfläche gibt es auf **Deutsch und Englisch**. Standardmäßig folgt sie der
Windows-Anzeigesprache; umschaltbar unter **Aufnahme & Text → Sprache & Ton →
Oberfläche** (der Wechsel wirkt sofort, ohne Neustart). Die Diktier-Sprache wird
beim ersten Start ebenfalls aus der Systemsprache belegt und ist davon unabhängig
einstellbar.

Übersetzt wird über `Core/Localization.cs`: Schlüssel ist der deutsche Text, ein
fehlender Eintrag fällt auf Deutsch zurück statt einen Platzhalter zu zeigen.
Für weitere Sprachen genügt eine zusätzliche Tabelle.

## Gestaltung

Die Oberfläche folgt derselben Gestaltung wie die Mac-App: Graphit-Seitenleiste
mit Wortmarke, flache Karten-Panels, warmes Vermillion als Signalfarbe. WinForms
bringt davon nichts mit, daher liegt in `UI/` ein eigenes, komplett
eigengezeichnetes Design-System (`Theme.cs` = Farben/Schriften/Geometrie,
`Icons.cs` = die SF-Symbols als GDI+-Vektoren, `Controls.cs` + `Widgets.cs` =
Karten, Schalter, Segment-Umschalter, Dropdowns, Chips, Listen).

## Systemvoraussetzungen

- **Windows 10 (1809) oder neuer**, x64 oder ARM64. Auf ARM64 läuft das Setup die
  x64-Fassung unter Emulation — funktioniert, ist aber langsamer; ein eigener
  ARM64-Build ist möglich (`RuntimeIdentifiers` stehen in der csproj), aber
  ungetestet.
- **.NET 8 Desktop Runtime** (installiert das Setup bei Bedarf mit).
- Für **Datei-Transkription und Meeting-Mitschnitt** braucht es die Media
  Foundation. In den **N-/KN-Ausgaben** von Windows fehlt sie; dort hilft das
  „Media Feature Pack" aus den optionalen Features. Diktat und Aufbereitung
  funktionieren auch ohne.

## Status / bekannte Grenzen

- ✅ **Auf echtem Windows getestet** (Win 11 x64): Build/Publish, Modell-Download,
  Whisper-Transkription, Sprachbefehle, Diktat per Mikrofon inklusive Einfügen,
  Installation über das Setup und die Aktualisierungs-Prüfung. Ebenfalls geprüft:
  Erststart-Assistent (alle fünf Schritte, deutsch und englisch), Halten- und
  Umschalt-Modus, automatische Ausweich-Kombination, „Dein Sprachprofil" und die
  Hugging-Face-Live-Liste.
- **Externe Anbieter sind auf echter Hardware noch ungetestet** — geprüft sind
  die Zerlegung, die Adress-Regeln, die Fehler-Zuordnung und die Kostenrechnung
  über Unit-Tests, nicht ein echter Aufruf gegen einen echten Endpunkt.
- **Datei-Transkription und Meeting-Mitschnitt sind auf echter Hardware noch
  ungetestet.** Beide sind seit dem letzten Gerätetest dazugekommen und bisher nur
  gegen den Compiler und die Tests geprüft.
- Das Setup ist **nicht signiert** — Windows SmartScreen zeigt daher beim ersten
  Start eine Warnung („Weitere Informationen" → „Trotzdem ausführen"). Ein
  Code-Signing-Zertifikat würde das beheben; `release.ps1` unterstützt dafür
  `vpk`-Signierparameter.
- Kein winget-Paket (geplant).
- Gegenüber der Mac-App fehlt noch der **Kontakte-Import** im Wörterbuch —
  Windows hat für Desktop-Apps keine vergleichbare lokale Schnittstelle; der
  Import aus CSV/TXT gibt es hier stattdessen. Die Hugging-Face-Live-Liste zeigt
  nur Qwen-Modelle als Einzeldatei-GGUF — llama.cpp lädt eine Datei, und das
  Chat-Template des Formatters ist auf Qwen abgestimmt.
- Einfügen per Strg+V funktioniert nicht in Konsolen ohne Paste-Support und
  erhöht-privilegierten Fenstern (Windows-Sicherheitsgrenze).

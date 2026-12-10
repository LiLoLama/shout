using System.Globalization;

namespace Shout.Core;

/// <summary>
/// Oberflächensprache. Standard ist die Sprache des Systems: Deutsch auf einem
/// deutschsprachigen Windows, sonst Englisch. In den Einstellungen umschaltbar.
///
/// Als Schlüssel dient der deutsche Text selbst. Das hält die Aufrufe lesbar
/// (<c>Loc.T("Diktieren")</c>) und ein fehlender Eintrag fällt harmlos auf
/// Deutsch zurück, statt einen kryptischen Platzhalter anzuzeigen.
/// </summary>
public static class Loc
{
    /// <summary>Aktive Sprache: "de" oder "en".</summary>
    public static string Language { get; private set; } = "de";

    public static bool IsGerman => Language == "de";

    /// <summary>
    /// Legt die Sprache aus den Einstellungen fest. "system" folgt der
    /// Windows-Anzeigesprache; alles außer Deutsch bekommt Englisch, weil es
    /// nur diese zwei Übersetzungen gibt.
    /// </summary>
    public static void Initialize()
    {
        Language = Settings.Shared.UiLanguage switch
        {
            "de" => "de",
            "en" => "en",
            _ => CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "de" ? "de" : "en",
        };
    }

    /// <summary>Übersetzt den Text (deutscher Text ist der Schlüssel).</summary>
    public static string T(string german)
        => IsGerman ? german : English.GetValueOrDefault(german, german);

    /// <summary>Übersetzt und setzt Platzhalter ein ({0}, {1} …).</summary>
    public static string F(string german, params object?[] args)
        => string.Format(CultureInfo.CurrentCulture, T(german), args);

    /// <summary>Anzeigenamen der Sprachauswahl selbst — immer in der jeweiligen Sprache.</summary>
    public static (string Key, string Label)[] LanguageOptions => new[]
    {
        ("system", T("Wie das System")),
        ("de", "Deutsch"),
        ("en", "English"),
    };

    private static readonly Dictionary<string, string> English = new(StringComparer.Ordinal)
    {
        // MARK: Tray-Menü und Zustände
        ["Diktieren"] = "Dictate",
        ["Aufnahme stoppen"] = "Stop recording",
        ["Einstellungen …"] = "Settings…",
        ["Beenden"] = "Quit",
        ["Modell wird geladen …"] = "Loading model…",
        ["Sprachmodell wird geladen …"] = "Loading speech model…",
        ["Sprachmodell wird geladen … {0} %"] = "Loading speech model… {0}%",
        ["Modell-Fehler — Internet prüfen, dann erneut „Diktieren“ wählen"] =
            "Model error — check your connection, then choose “Dictate” again",
        ["Modell-Fehler"] = "Model error",
        ["Bereit — {0}"] = "Ready — {0}",
        ["Bereit · {0}"] = "Ready · {0}",
        ["{0} drücken"] = "press {0}",
        ["{0} halten"] = "hold {0}",
        ["Ich höre zu …"] = "Listening…",
        ["Verarbeite …"] = "Processing…",
        ["shout. — lokale Diktier-App"] = "shout. — local dictation app",
        ["Der Hotkey ist bereits belegt — bitte in den Einstellungen ändern."] =
            "That hotkey is already taken — please pick another one in the settings.",
        ["{0} ist von einem anderen Programm belegt — shout. hört jetzt auf {1}. Ändern kannst du das unter „Aufnahme & Text“."] =
            "{0} is taken by another program — shout. now listens for {1}. You can change that under “Recording & text”.",
        ["Aufnahme konnte nicht gestartet werden: {0}"] = "Could not start recording: {0}",

        // MARK: Seitenleiste
        ["Aufnahme & Text"] = "Recording & text",
        ["Wörterbuch"] = "Dictionary",
        ["Verlauf"] = "History",
        ["Statistiken"] = "Statistics",
        ["Modelle"] = "Models",
        ["Sync & Geräte"] = "Sync & devices",
        ["Unterstützen"] = "Support",

        // MARK: Aufnahme & Text
        ["Aufnahme"] = "Recording",
        ["Aufnahme-Art"] = "Recording style",
        ["Halten"] = "Hold",
        ["Umschalten"] = "Toggle",
        ["Tastenkombination gedrückt halten, beim Loslassen wird eingefügt."] =
            "Hold the key combination; the text is inserted when you let go.",
        ["Einmal drücken zum Starten, nochmal zum Stoppen."] =
            "Press once to start, again to stop.",
        ["Stoppt automatisch nach kurzer Sprechpause (im Umschalt-Modus)."] =
            "Stops automatically after a short pause (in toggle mode).",
        ["So startest du"] = "How to start",
        ["Drück die Tastenkombination, mit der du diktieren willst."] =
            "Press the key combination you want to dictate with.",
        ["Ändern"] = "Change",
        ["Taste drücken …"] = "Press a key…",
        ["Von selbst aufhören"] = "Stop by itself",
        ["Pause bis Stopp"] = "Pause before stopping",
        ["Pille immer anzeigen"] = "Always show the pill",
        ["Zeigt die Aufnahme-Pille dauerhaft am Bildschirmrand — per Klick starten, mit ✕/✓ abbrechen oder einfügen."] =
            "Keeps the recording pill at the edge of the screen — click to start, ✕ to cancel, ✓ to insert.",
        ["Position der Pille"] = "Pill position",
        ["Pille fixieren"] = "Lock the pill",
        ["Verhindert das Verschieben mit der Maus. Praktisch, wenn sie einmal richtig sitzt — ein Klick daneben rückt sie dann nicht mehr weg."] = "Prevents moving it with the mouse. Handy once it sits where you want it — a stray click no longer nudges it away.",
        ["Wähle eine Ecke — oder zieh die Pille einfach mit der Maus an eine beliebige Stelle."] =
            "Pick a corner — or simply drag the pill anywhere with the mouse.",
        ["Unten Mitte"] = "Bottom center",
        ["Unten links"] = "Bottom left",
        ["Unten rechts"] = "Bottom right",
        ["Oben Mitte"] = "Top center",
        ["Oben links"] = "Top left",
        ["Oben rechts"] = "Top right",
        ["Frei verschoben"] = "Moved freely",

        ["Text"] = "Text",
        ["Text automatisch aufräumen"] = "Clean up text automatically",
        ["Füllwörter raus, Satzzeichen und Aufzählungen setzen. Lädt ein zweites Modell."] =
            "Removes filler words, adds punctuation and lists. Loads a second model.",
        ["Sprachbefehle"] = "Spoken commands",
        ["‚Komma', ‚Punkt', ‚Fragezeichen', ‚neue Zeile', ‚neuer Absatz' werden zu echten Satzzeichen/Umbrüchen."] =
            "“comma”, “period”, “question mark”, “new line”, “new paragraph” become real punctuation and breaks.",
        ["In der Zwischenablage behalten"] = "Keep in the clipboard",
        ["Das Diktat bleibt zusätzlich in der Zwischenablage — sonst wird der vorherige Inhalt wiederhergestellt."] =
            "The dictation also stays in the clipboard — otherwise the previous content is restored.",

        ["Sprache & Ton"] = "Language & sound",
        ["Diktier-Sprache"] = "Dictation language",
        ["Sprache der Transkription. „Automatisch“ erkennt sie pro Aufnahme selbst."] =
            "Language of the transcription. “Automatic” detects it per recording.",
        ["Deutsch"] = "German",
        ["English"] = "English",
        ["Automatisch"] = "Automatic",
        ["Oberfläche"] = "Interface",
        ["Sprache der Bedienoberfläche. „Wie das System“ folgt der Windows-Anzeigesprache."] =
            "Language of the user interface. “Match the system” follows the Windows display language.",
        ["Wie das System"] = "Match the system",
        ["Klang-Signale"] = "Sound cues",
        ["Dezente Töne beim Start der Aufnahme und wenn der Text eingefügt ist."] =
            "Subtle tones when recording starts and when the text is inserted.",

        ["Mikrofon"] = "Microphone",
        ["Eingang"] = "Input",
        ["Systemstandard"] = "System default",

        // MARK: Erststart-Assistent
        ["Zurück"] = "Back",
        ["Weiter"] = "Continue",
        ["Los geht’s"] = "Let’s go",
        ["Willkommen bei shout."] = "Welcome to shout.",
        ["Diktieren in jede App — komplett lokal auf deinem PC. Keine Cloud, keine Konten. In vier kurzen Schritten ist alles startklar."] =
            "Dictate into any app — entirely local on your PC. No cloud, no accounts. Four short steps and you’re set.",
        ["shout. braucht dein Mikrofon, um Sprache lokal in Text zu verwandeln. Mach kurz die Probe — sprich, und der Balken schlägt aus."] =
            "shout. needs your microphone to turn speech into text locally. Give it a quick try — speak, and the bar moves.",
        ["Mikrofon prüfen"] = "Test microphone",
        ["Läuft …"] = "Running…",
        ["Sprich einfach los — der Balken zeigt, was ankommt."] =
            "Just start talking — the bar shows what comes in.",
        ["Perfekt — shout. hört dein Mikrofon."] = "Perfect — shout. can hear your microphone.",
        ["Es kam kein Ton an. Prüf, ob oben das richtige Mikrofon steht — und ob Windows Desktop-Apps den Zugriff erlaubt."] =
            "No sound came in. Check whether the right microphone is selected above — and whether Windows lets desktop apps use it.",
        ["Windows meldet kein Aufnahmegerät. Schließ ein Mikrofon oder Headset an und probier es erneut."] =
            "Windows reports no recording device. Connect a microphone or headset and try again.",
        ["Mikrofon-Einstellungen öffnen"] = "Open microphone settings",
        ["Tastenkombination"] = "Key combination",
        ["Mit {0} startest du das Diktat — in jeder App. Ist die Kombination von einem anderen Programm belegt, sucht shout. sich selbst eine freie und sagt es dir."] =
            "{0} starts a dictation — in any app. If another program already uses that combination, shout. picks a free one and tells you.",
        ["Sprachmodell"] = "Speech model",
        ["Das Sprachmodell ist geladen und liegt lokal auf deinem PC."] =
            "The speech model is loaded and stored locally on your PC.",
        ["Das Sprachmodell konnte nicht geladen werden — meist fehlt beim ersten Start die Internet-Verbindung. Prüfe die Verbindung und versuch es erneut."] =
            "The speech model could not be loaded — usually the internet connection is missing on first start. Check the connection and try again.",
        ["Das Sprachmodell wird geladen … {0} %. Das passiert nur dieses eine Mal, danach läuft alles offline."] =
            "Loading the speech model… {0}%. This happens only once; everything runs offline afterwards.",
        ["Beim ersten Start lädt shout. das Sprachmodell einmalig herunter (danach läuft alles offline). Das kann je nach Verbindung ein paar Minuten dauern."] =
            "On first start shout. downloads the speech model once (everything runs offline afterwards). Depending on your connection this can take a few minutes.",
        ["Erneut versuchen"] = "Try again",
        ["Probier es aus"] = "Give it a try",
        ["Klick ins Feld, {0} und sprich einen Satz. Dein Text erscheint direkt hier."] =
            "Click into the field, {0} and say a sentence. Your text appears right here.",
        ["Tipp: Aufnahme-Art und Taste kannst du später unter „Aufnahme & Text“ ändern."] =
            "Tip: you can change the recording style and key later under “Recording & text”.",

        // MARK: Wörterbuch
        ["Wörter, die shout. richtig schreiben soll"] = "Words shout. should spell correctly",
        ["Neuer Begriff (z. B. inthezone)"] = "New term (e.g. inthezone)",
        ["Hinzufügen"] = "Add",
        ["Aus Datei (CSV/TXT) …"] = "From file (CSV/TXT)…",
        ["Begriffe importieren"] = "Import terms",
        ["Noch keine Begriffe."] = "No terms yet.",
        ["{0} neue Begriffe."] = "{0} new terms.",
        ["Import fehlgeschlagen: {0}"] = "Import failed: {0}",
        ["Automatisch verbessert"] = "Corrected automatically",
        ["falsch"] = "wrong",
        ["richtig"] = "right",
        ["Noch keine Korrekturen — trag eine falsche und die richtige Schreibweise ein."] =
            "No corrections yet — enter a wrong and the correct spelling.",

        // MARK: Verlauf
        ["Alle löschen"] = "Delete all",
        ["Gesamten Verlauf löschen?"] = "Delete the entire history?",
        ["Noch keine Diktate"] = "No dictations yet",
        ["Was du diktierst, erscheint hier — zum Nachlesen und erneut Kopieren."] =
            "Whatever you dictate shows up here — to read again and copy.",
        ["Heute"] = "Today",
        ["Gestern"] = "Yesterday",

        // MARK: Statistiken
        ["Wörter gesamt"] = "Words total",
        ["Ø Wörter/Minute"] = "Ø words/minute",
        ["Diktate"] = "Dictations",
        ["Korrekturen gelernt"] = "Corrections learned",
        ["Streak"] = "Streak",
        ["Tage aktuell"] = "days current",
        ["längster"] = "longest",
        ["Meistgenutztes Wort"] = "Most used word",
        ["Dein Sprachprofil"] = "Your speech profile",
        ["Wird nach {0} weiteren Diktaten freigeschaltet."] = "Unlocks after {0} more dictations.",
        ["shout. kann aus deinen Diktaten ein kurzes Profil deines Sprachstils erstellen — vollständig lokal."] =
            "shout. can build a short profile of your speaking style from your dictations — entirely local.",
        ["Profil erstellen"] = "Create profile",
        ["Erstelle …"] = "Creating…",
        ["Aktualisieren"] = "Refresh",
        ["Dafür muss „Text automatisch aufräumen“ eingeschaltet sein — das lädt das KI-Textmodell."] =
            "This needs “Clean up text automatically” switched on, which loads the AI text model.",
        ["Profil konnte nicht erstellt werden."] = "The profile could not be created.",
        ["Aktivste Zeit"] = "Most active time",
        ["Vormittags"] = "Mornings",
        ["Mittags"] = "Midday",
        ["Nachmittags"] = "Afternoons",
        ["Abends"] = "Evenings",
        ["Nachts"] = "Nights",

        // MARK: Modelle
        ["{0} GB Arbeitsspeicher · {1} Kerne"] = "{0} GB memory · {1} cores",
        ["Empfohlen für diesen Rechner: {0} zum Transkribieren, {1} zum Aufbereiten."] =
            "Recommended for this machine: {0} for transcribing, {1} for cleanup.",
        ["Transkription (Sprache → Text)"] = "Transcription (speech → text)",
        ["Aufbereitung & Formatierung (KI-Textmodell)"] = "Cleanup & formatting (AI text model)",
        ["Empfohlen"] = "Recommended",
        ["Viel RAM nötig"] = "Needs lots of RAM",
        ["lädt …"] = "loading…",
        ["Während einer Aufnahme lässt sich das Modell nicht wechseln."] =
            "The model cannot be switched while recording.",
        ["Download fehlgeschlagen: {0}"] = "Download failed: {0}",
        // Live-Liste von Hugging Face
        ["AKTUELLE MODELLE · HUGGING FACE"] = "CURRENT MODELS · HUGGING FACE",
        ["Suche aktuelle Modelle …"] = "Looking for current models…",
        ["Keine Modelle gefunden."] = "No models found.",
        ["Keine Verbindung zu Hugging Face. {0}"] = "No connection to Hugging Face. {0}",
        ["Live von Hugging Face · {0}× geladen"] = "Live from Hugging Face · {0} downloads",
        ["Live von Hugging Face, ausschließlich Qwen-Modelle — das Chat-Template der Aufbereitung ist darauf abgestimmt, ein fremdes Modell würde still Unsinn liefern."] =
            "Live from Hugging Face, Qwen models only — the cleanup model’s chat template is built for them, a foreign model would quietly produce nonsense.",

        ["Modelle werden beim ersten Auswählen einmalig von Hugging Face geladen und danach lokal gespeichert. Alles läuft anschließend komplett offline auf deinem Rechner."] =
            "Models are downloaded from Hugging Face once when first selected and then stored locally. Everything runs completely offline on your machine afterwards.",
        // Modell-Beschreibungen
        ["Sehr schnell, mäßige Genauigkeit — für schwache Rechner."] =
            "Very fast, moderate accuracy — for slower machines.",
        ["Guter Kompromiss aus Tempo und Genauigkeit."] = "A good balance of speed and accuracy.",
        ["Beste Genauigkeit, braucht einen flotten Rechner."] =
            "Best accuracy, needs a fast machine.",
        ["Schnell, für die Textbereinigung völlig ausreichend."] =
            "Fast, entirely sufficient for cleaning up text.",
        ["Gründlicher, spürbar langsamer — für starke Rechner."] =
            "More thorough, noticeably slower — for powerful machines.",

        // MARK: Sync & Geräte
        ["Daten übertragen"] = "Transfer data",
        ["shout. speichert alles lokal — keine Cloud. Für ein zweites Gerät exportierst du eine Datei, kopierst sie hinüber (USB-Stick, Netzwerk …) und importierst sie dort. Die Datei passt auch zur Mac- und iPhone-App."] =
            "shout. keeps everything local — no cloud. For a second device you export a file, copy it over (USB stick, network…) and import it there. The file also works with the Mac and iPhone app.",
        ["Exportieren …"] = "Export…",
        ["Importieren …"] = "Import…",
        ["Exportiert nach {0}."] = "Exported to {0}.",
        ["Export fehlgeschlagen: {0}"] = "Export failed: {0}",
        ["Import ERSETZT Wörterbuch, Verlauf und Statistiken auf diesem Gerät. Fortfahren?"] =
            "Importing REPLACES the dictionary, history and statistics on this device. Continue?",
        ["Ungültige Backup-Datei."] = "Invalid backup file.",
        ["Importiert: {0} Begriffe, {1} Diktate."] = "Imported: {0} terms, {1} dictations.",
        ["In der Datei enthalten"] = "Contained in the file",
        ["Begriffe & gelernte Korrekturen"] = "Terms & learned corrections",
        ["Deine bisherigen Diktate"] = "Your previous dictations",
        ["Wörter, Streak, aktive Tage"] = "Words, streak, active days",
        ["Einstellungen"] = "Settings",
        ["Auto-Stopp, Stille-Dauer, Formatierung"] = "Auto-stop, silence duration, formatting",
        ["Beim Import werden die aktuellen Daten auf diesem Gerät ersetzt. Die Datei enthält deinen Verlauf im Klartext — behandle sie vertraulich."] =
            "Importing replaces the current data on this device. The file contains your history in plain text — treat it as confidential.",

        // MARK: Unterstützen und Aktualisierung
        ["Aktualisierung"] = "Update",
        ["shout. {0} für Windows"] = "shout. {0} for Windows",
        ["Nach Aktualisierungen suchen"] = "Check for updates",
        ["Nach Aktualisierungen suchen …"] = "Check for updates…",
        ["Jetzt laden"] = "Download now",
        ["Neu starten und übernehmen"] = "Restart and apply",
        ["Releases auf GitHub öffnen"] = "Open releases on GitHub",
        ["Noch nicht nach Aktualisierungen gesucht."] = "Haven’t checked for updates yet.",
        ["Suche nach Aktualisierungen …"] = "Checking for updates…",
        ["shout. ist aktuell."] = "shout. is up to date.",
        ["shout. {0} ist aktuell."] = "shout. {0} is up to date.",
        ["Version {0} ist verfügbar."] = "Version {0} is available.",
        ["Wird geladen … {0} %"] = "Downloading… {0}%",
        ["Version {0} ist bereit — beim Neustart wird sie übernommen."] =
            "Version {0} is ready — it will be applied on restart.",
        ["Version {0} laden"] = "Download version {0}",
        ["Neu starten für Version {0}"] = "Restart for version {0}",
        ["Version {0} ist bereit. Über das Tray-Menü neu starten, um sie zu übernehmen."] =
            "Version {0} is ready. Restart from the tray menu to apply it.",
        ["Aktualisierung fehlgeschlagen: {0}"] = "Update failed: {0}",
        ["Automatische Aktualisierung steht nur in der installierten Version zur Verfügung (Setup.exe von der Releases-Seite). Diese Kopie läuft aus einem Programmordner."] =
            "Automatic updates are only available in the installed version (Setup.exe from the releases page). This copy runs from a program folder.",

        ["shout. ist Open Source"] = "shout. is open source",
        ["Kostenlos, quelloffen und komplett lokal."] = "Free, open source and entirely local.",
        ["shout. entsteht in meiner freien Zeit. Wenn dir die App hilft und du die Weiterentwicklung unterstützen möchtest, freue ich mich riesig — freiwillig, ohne Verpflichtung."] =
            "shout. is built in my spare time. If the app helps you and you’d like to support its development, I’d be delighted — entirely voluntary, no obligation.",
        ["Quellcode auf GitHub"] = "Source code on GitHub",
        ["Was shout. ausmacht"] = "What makes shout. shout.",
        ["Frei & quelloffen"] = "Free & open source",
        ["Der komplette Quellcode ist öffentlich — nutzen, anpassen, weitergeben."] =
            "The complete source code is public — use it, adapt it, pass it on.",
        ["Lokal & privat"] = "Local & private",
        ["Keine Cloud, keine Konten, keine Datenweitergabe. Alles bleibt auf deinem Rechner."] =
            "No cloud, no accounts, no data sharing. Everything stays on your machine.",
        ["Aktiv gepflegt"] = "Actively maintained",
        ["Ich bemühe mich, shout. aktuell zu halten, zu verbessern und zu erweitern."] =
            "I do my best to keep shout. current, improved and extended.",
        ["Fehler gefunden oder eine Idee? Auf GitHub freue ich mich über Issues und Pull Requests."] =
            "Found a bug or have an idea? Issues and pull requests are welcome on GitHub.",

        // MARK: Tastennamen (Hotkey-Anzeige)
        ["Strg"] = "Ctrl",
        ["Umschalt"] = "Shift",
        ["Leertaste"] = "Space",
        ["Eingabe"] = "Enter",

        // MARK: Dateiauswahl
        ["Text/CSV (*.csv;*.txt)|*.csv;*.txt|Alle Dateien (*.*)|*.*"] =
            "Text/CSV (*.csv;*.txt)|*.csv;*.txt|All files (*.*)|*.*",
        ["shout-Backup (*.json)|*.json"] = "shout backup (*.json)|*.json",

        // MARK: Dateien
        ["Dateien"] = "Files",
        ["Audio- oder Videodateien hierher ziehen"] = "Drag audio or video files here",
        ["MP3, M4A, WAV, MP4, MOV und alles, was Windows abspielen kann"] =
            "MP3, M4A, WAV, MP4, MOV and anything Windows can play",
        ["Auswählen …"] = "Choose…",
        ["Verarbeitung"] = "Processing",
        ["Protokoll erstellen"] = "Create minutes",
        ["Meeting"] = "Meeting",
        ["Mitschnitte"] = "Recordings",
        ["Aufnehmen"] = "Record",
        ["Pause"] = "Pause",
        ["Fortsetzen"] = "Resume",
        ["Stoppen"] = "Stop",
        ["Nimmt auf …"] = "Recording…",
        ["Pausiert"] = "Paused",
        ["Systemton"] = "System audio",
        ["Beides"] = "Both",
        ["Noch nicht verarbeitet"] = "Not processed yet",
        ["Verarbeiten"] = "Process",
        ["Sichern"] = "Save",
        ["Später"] = "Later",
        ["Kurz vorweg"] = "One thing first",
        ["Wie soll die Aufnahme heißen?"] = "What should the recording be called?",
        ["Es läuft bereits eine Aufnahme."] = "A recording is already running.",
        ["Nimmt über das Mikrofon auf — für Besprechungen im Raum."] = "Records through the microphone — for meetings in the room.",
        ["Nimmt den Ton anderer Programme auf — für Online-Meetings. Deine eigene Stimme ist dann NICHT dabei."] = "Records the audio of other apps — for online meetings. Your own voice is NOT included.",
        ["Mikrofon und Ton anderer Programme zusammen — für Online-Meetings, bei denen du mitsprichst."] = "Microphone and the audio of other apps together — for online meetings where you speak too.",
        ["Es kommt kein Ton an. Prüfe, ob die gewählte Quelle wirklich etwas ausgibt."] = "No audio is arriving. Check that the chosen source is actually producing sound.",
        ["Diktieren geht weiter — Mitschnitt und Diktat stören sich nicht."] = "Dictation still works — recording and dictation do not interfere.",
        ["Der Mitschnitt bleibt auf diesem Rechner und wird hier transkribiert. Ein Gespräch ohne Einverständnis der anderen mitzuschneiden ist in Deutschland und Österreich strafbar."] = "The recording stays on this computer and is transcribed here. Recording a conversation without the consent of the others is a criminal offence in Germany and Austria.",
        ["Ein Gespräch mitzuschneiden ist ohne Einverständnis der anderen Beteiligten in Deutschland und Österreich strafbar. Frag kurz, bevor du aufnimmst."] = "In Germany and Austria, recording a conversation without the consent of everyone involved is a criminal offence. Ask before you hit record.",
        ["Zusätzlich zum Rohtext ein Protokoll: Zusammenfassung, Kernpunkte und der gegliederte Text. Dauert bei langen Dateien deutlich länger."] =
            "In addition to the raw text, a set of minutes: summary, key points and the structured text. Takes considerably longer for long files.",
        ["Das Modell zum Aufbereiten ist noch nicht geladen. Sobald es bereit ist, lässt sich der Schalter umlegen — bis dahin kommt das Rohtranskript."] =
            "The clean-up model is not loaded yet. Once it is ready you can flip the switch — until then you get the raw transcript.",
        ["Sprachbefehle anwenden"] = "Apply spoken commands",
        ["Standardmäßig aus: In einer Aufzeichnung ist „Punkt“ meist ein normales Wort und kein Satzzeichen."] =
            "Off by default: in a recording, “period” is usually just a word, not punctuation.",
        ["Aufträge"] = "Jobs",
        ["Alle abbrechen"] = "Cancel all",
        ["Öffnen"] = "Open",
        ["Wartet"] = "Waiting",
        ["Wird transkribiert …"] = "Transcribing…",
        ["Protokoll wird erstellt …"] = "Creating minutes…",
        ["Fertig · {0} Wörter"] = "Done · {0} words",
        ["Fehlgeschlagen"] = "Failed",
        ["Abgebrochen"] = "Cancelled",
        ["Diese Datei enthält keine Tonspur."] = "This file has no audio track.",
        ["Zum Transkribieren wird das Sprachmodell gebraucht. Lade es unter „Modelle“ herunter — danach geht es hier weiter."] =
            "Transcribing needs the speech model. Download it under “Models” — then come back here.",
        ["Die Datei wird auf diesem Gerät gelesen — nichts wird hochgeladen. Ergebnisse werden nicht automatisch gespeichert und tauchen weder im Verlauf noch in den Statistiken auf."] =
            "The file is read on this device — nothing is uploaded. Results are not saved automatically and appear neither in the history nor in the statistics.",

        // MARK: Ergebnisfenster
        ["Protokoll"] = "Minutes",
        ["Rohtext"] = "Raw text",
        ["Zusammenfassung"] = "Summary",
        ["Kernpunkte"] = "Key points",
        ["Vergleichen"] = "Compare",
        ["Vergleich ausblenden"] = "Hide comparison",
        ["Kopieren"] = "Copy",
        ["Als Text sichern …"] = "Save as text…",
        ["Untertitel sichern …"] = "Save subtitles…",
        ["Untertitel folgen immer dem ursprünglichen Transkript — Änderungen in diesem Fenster wirken sich nicht auf die Zeitmarken aus."] =
            "Subtitles always follow the original transcript — edits in this window do not affect the timestamps.",
        ["{0} in die Zwischenablage kopiert."] = "{0} copied to the clipboard.",
        ["Die Zwischenablage ist gerade belegt."] = "The clipboard is busy right now.",
        ["Gesichert: {0}"] = "Saved: {0}",
        ["Sichern fehlgeschlagen: {0}"] = "Saving failed: {0}",
        ["{0} · {1} · {2} Wörter"] = "{0} · {1} · {2} words",
        ["{0} · {1} Wörter"] = "{0} · {1} words",
        ["Audio & Video|*.mp3;*.m4a;*.wav;*.aiff;*.aac;*.flac;*.wma;*.mp4;*.m4v;*.mov;*.avi;*.wmv;*.mkv|Alle Dateien|*.*"] =
            "Audio & video|*.mp3;*.m4a;*.wav;*.aiff;*.aac;*.flac;*.wma;*.mp4;*.m4v;*.mov;*.avi;*.wmv;*.mkv|All files|*.*",
        ["Textdatei (*.txt)|*.txt"] = "Text file (*.txt)|*.txt",
        ["Untertitel (*.srt)|*.srt"] = "Subtitles (*.srt)|*.srt",

        // MARK: Meeting, Aufnahme-Arten, Tastenwahl
        ["Meeting aufnehmen"] = "Record a meeting",
        ["Doppeltipp"] = "Double tap",
        ["Zweimal kurz tippen startet, einmal tippen stoppt."] =
            "Tap twice quickly to start, once to stop.",
        ["Drück die Tastenkombination, mit der du diktieren willst. Eine Funktionstaste geht auch allein, ebenso eine einzelne Modifier-Taste (drücken und loslassen)."] =
            "Press the shortcut you want to dictate with. A function key works on its own, and so does a single modifier key (press and release it).",
        ["Alt links"] = "Left Alt",
        ["Alt rechts"] = "Right Alt",
        ["{0} links"] = "Left {0}",
        ["{0} rechts"] = "Right {0}",
        ["‚Komma', ‚Punkt', ‚Fragezeichen', ‚neue Zeile', ‚neuer Absatz' werden zu echten Satzzeichen/Umbrüchen. Auf Englisch ebenso (‚comma', ‚period', ‚new line')."] =
            "‚comma', ‚period', ‚question mark', ‚new line', ‚new paragraph' become real punctuation and line breaks. German markers work as well.",

        // MARK: Tray-Menü, letztes Diktat
        ["Text aufbereiten"] = "Clean up text",
        ["Zuletzt Gesprochenes einfügen"] = "Insert last dictation",
        ["Letztes Diktat korrigieren …"] = "Correct last dictation…",
        ["Letztes Diktat korrigieren"] = "Correct last dictation",
        ["Bessere falsch erkannte Wörter aus. shout. lernt die Korrekturen fürs nächste Mal — in jedem Programm."] =
            "Fix any misrecognised words. shout. learns the corrections for next time — in every app.",
        ["Übernehmen"] = "Apply",
        ["Abbrechen"] = "Cancel",
        ["Es läuft noch eine Datei-Verarbeitung. Beim Beenden geht sie verloren. Trotzdem beenden?"] =
            "A file is still being processed. Quitting discards it. Quit anyway?",

        // MARK: System, Mikrofon, Aktualisierung
        ["System"] = "System",
        ["Mit Windows starten"] = "Start with Windows",
        ["shout. läuft nach der Anmeldung von selbst im Infobereich."] =
            "shout. starts in the notification area after you sign in.",
        ["Automatisch nach Aktualisierungen suchen"] = "Check for updates automatically",
        ["Beim Start still prüfen und im Hintergrund laden. Melden tut sich shout. erst, wenn eine Version bereitliegt."] =
            "Checks quietly at launch and downloads in the background. shout. only speaks up once a version is ready.",
        ["Der Autostart ließ sich nicht eintragen — auf verwalteten Rechnern ist das gesperrt."] =
            "The autostart entry could not be written — managed machines block it.",
        ["Gilt fürs Diktat und für den Meeting-Mitschnitt."] =
            "Applies to dictation and to meeting recordings.",
        ["Version kopieren"] = "Copy version",
        ["Version in die Zwischenablage kopiert."] = "Version copied to the clipboard.",
        ["Fehler melden"] = "Report a bug",
        ["Lizenz"] = "License",

        ["Original anzeigen"] = "Show original",
        ["Original ausblenden"] = "Hide original",

        // MARK: Modelle, Protokoll, Backup
        ["Während einer Aufnahme oder Datei-Verarbeitung lässt sich das Modell nicht wechseln."] =
            "You cannot switch models while a recording or a file job is running.",
        ["Es läuft schon ein Download. Warte kurz, bis er fertig ist."] =
            "A download is already running. Give it a moment to finish.",
        ["Dafür wird das Modell zum Aufbereiten gebraucht — schalte „Text automatisch aufräumen“ ein."] =
            "That needs the clean-up model — switch on “Clean up text automatically”.",
        ["Dieses Backup stammt aus einer neueren Version von shout. (Fassung {0}). Bitte zuerst shout. aktualisieren."] =
            "This backup comes from a newer version of shout. (format {0}). Please update shout. first.",

        // MARK: Externe Anbieter — Bedienung
        ["Auf diesem Gerät"] = "On this device",
        ["Anbieter"] = "Provider",
        ["Wo transkribiert wird"] = "Where transcription happens",
        ["Wo aufbereitet wird"] = "Where clean-up happens",
        ["Nur Anbieter, die transkribieren können, stehen hier."] =
            "Only providers that can transcribe are listed here.",
        ["Adresse"] = "Address",
        ["Modell"] = "Model",
        ["Vorschläge …"] = "Suggestions…",
        ["Hinweis"] = "Note",
        ["Fehler"] = "Error",
        ["Auf diesem Gerät bleibt alles lokal. Beim Anbieter geht der Text übers Netz — dafür braucht es keinen Modell-Download."] =
            "On this device everything stays local. With a provider your text goes over the network — but no model download is needed.",
        ["Die Basis-Adresse. „/chat/completions“ wird selbst angehängt."] =
            "The base address. “/chat/completions” is appended automatically.",
        ["Schlüssel"] = "Key",
        ["Bekommst du bei: {0}"] = "Get one at: {0}",
        ["Ersetzen"] = "Replace",
        ["Entfernen"] = "Remove",
        ["Speichern"] = "Save",
        ["Kennung frei eintragbar."] = "Enter any model id.",
        ["Verbindung"] = "Connection",
        ["Modelle laden"] = "Load models",
        ["Verbindung testen"] = "Test connection",
        ["Verbindung steht · {0} s"] = "Connected · {0} s",
        ["Verbindung steht, aber „{0}“ steht nicht in der Modell-Liste des Anbieters."] =
            "Connected, but “{0}” is not in the provider's model list.",
        ["Verbindung steht · {0} s. Der Anbieter liefert keine Modell-Liste — ob das Modell stimmt, zeigt erst der erste Versuch."] =
            "Connected · {0} s. The provider offers no model list — whether the model is right shows on the first run.",
        ["Kosten"] = "Cost",
        ["Preise aktualisieren"] = "Update prices",
        ["ca. {0} je Diktat"] = "about {0} per dictation",
        ["ca. {0} je Minute Audio"] = "about {0} per minute of audio",
        ["Preis dieses Modells unbekannt."] = "Price of this model is unknown.",
        ["Diesen Monat: {0}"] = "This month: {0}",
        ["(ohne die Modelle mit unbekanntem Preis)"] = "(excluding models with unknown prices)",
        ["Näherung — abgerechnet wird beim Anbieter. Preise: Stand {0}"] =
            "Approximation — the provider does the billing. Prices as of {0}",
        ["Der Schlüssel konnte nicht gespeichert werden."] = "The key could not be saved.",
        ["Der Schlüssel liegt verschlüsselt auf diesem Rechner (DPAPI, an dein Benutzerkonto gebunden) und wandert nie ins Backup."] =
            "The key is stored encrypted on this machine (DPAPI, bound to your user account) and never travels in a backup.",
        ["Anbieter · dieser Monat"] = "Providers · this month",
        ["Kein Download nötig: Unter „Modelle“ lässt sich stattdessen ein Anbieter im Netz wählen — dann verlässt der Text allerdings diesen Rechner."] =
            "No download needed: under “Models” you can pick a provider on the network instead — your text then leaves this machine, though.",
        ["Noch nichts bei einem Anbieter verbraucht."] = "Nothing used at a provider yet.",
        ["{0} Token · {1}"] = "{0} tokens · {1}",
        ["{0} Audio · {1}"] = "{0} of audio · {1}",
        ["Sobald du einen Anbieter benutzt, verlässt der Text diesen Rechner. Alles andere bleibt, wie es ist."] =
            "As soon as you use a provider, your text leaves this machine. Everything else stays as it is.",

        // MARK: Externe Anbieter — Fehler
        ["Unbekannter Fehler."] = "Unknown error.",
        ["Es ist kein Schlüssel hinterlegt."] = "No key has been stored.",
        ["Die Adresse ist unbrauchbar. Sie muss mit http:// oder https:// beginnen."] =
            "The address is unusable. It has to start with http:// or https://.",
        ["Der Schlüssel wurde abgelehnt."] = "The key was rejected.",
        ["Beim Anbieter ist kein Guthaben vorhanden."] = "There is no credit left at the provider.",
        ["Das Modell „{0}“ kennt der Anbieter nicht."] = "The provider does not know the model “{0}”.",
        ["Zu viele Anfragen. Später erneut versuchen."] = "Too many requests. Try again later.",
        ["Zu viele Anfragen. Erneut möglich in etwa {0} Sekunden."] =
            "Too many requests. Possible again in about {0} seconds.",
        ["Der Anbieter antwortete mit Fehler {0}."] = "The provider answered with error {0}.",
        ["Die Antwort des Anbieters war nicht verwertbar."] = "The provider's answer was unusable.",
        ["Der Anbieter hat nicht rechtzeitig geantwortet."] = "The provider did not answer in time.",
        ["Keine Verbindung. Stimmt die Adresse — und läuft der Server?"] =
            "No connection. Is the address right — and is the server running?",

        // MARK: Externe Anbieter — Vorlagentexte (Daten aus dem Katalog)
        ["Der Referenz-Endpunkt. Kann Text und Transkription."] =
            "The reference endpoint. Does text and transcription.",
        ["Ein Schlüssel für hunderte Modelle, auch für die Transkription. Dort liefert er womöglich keine Zeitmarken; Untertitel können dann unbrauchbar werden."] =
            "One key for hundreds of models, transcription included. It may not return timestamps there, which can make subtitles unusable.",
        ["Verarbeitung ausschließlich in der EU, ein Schlüssel für über 100 Modelle. Keine Transkription."] =
            "Processing exclusively in the EU, one key for over 100 models. No transcription.",
        ["Sehr schnell — die interessanteste Wahl fürs Live-Diktat."] =
            "Very fast — the most interesting choice for live dictation.",
        ["Nur Transkription, dafür sehr günstig (rund $0,10 je Stunde) und mit Zeitmarken. Für EU-Verarbeitung „api“ in der Adresse durch „eu-api“ ersetzen."] =
            "Transcription only, but very cheap (around $0.10 per hour) and with timestamps. For EU processing replace “api” in the address with “eu-api”.",
        ["Europäischer Anbieter, kann Text und Transkription."] =
            "European provider, does text and transcription.",
        ["Günstig. Keine Transkription."] = "Cheap. No transcription.",
        ["Über die OpenAI-Kompatibilitätsschicht, die Anthropic selbst als Testweg und nicht als Dauerlösung bezeichnet. Keine Transkription."] =
            "Through the OpenAI compatibility layer, which Anthropic itself calls a way to try things out rather than a permanent solution. No transcription.",
        ["Über die OpenAI-Kompatibilitätsschicht. Keine Transkription."] =
            "Through the OpenAI compatibility layer. No transcription.",
        ["Schlüssel aus der xAI-Konsole. Ein SuperGrok-Abo gilt hier NICHT — Abos enthalten keinen API-Zugang."] =
            "Key from the xAI console. A SuperGrok subscription does NOT count here — subscriptions include no API access.",
        ["Läuft auf deinem eigenen Rechner — auch auf einem anderen im eigenen Netz. Dann verlässt nichts dein Netzwerk."] =
            "Runs on your own machine — or another one on your network. Then nothing leaves your network.",
        ["Wie Ollama: dein eigener Rechner, dein eigenes Netz."] =
            "Like Ollama: your machine, your network.",
        ["Alles selbst eintragen — für whisper.cpp-Server, vLLM, Pauschal-Abos mit eigenem Endpunkt und alles andere OpenAI-kompatible."] =
            "Enter everything yourself — for whisper.cpp servers, vLLM, flat-rate plans with their own endpoint and anything else OpenAI-compatible.",

        // MARK: Einstellungen neu geordnet — Seitenleiste, Pille, Allgemein (wortgleich zur Mac-Tabelle)
        ["Pille"] = "Pill",
        ["Allgemein"] = "General",
        ["App"] = "App",
        ["Automatisch aktualisieren"] = "Update automatically",
        ["Jetzt prüfen"] = "Check now",
        ["Sicherung"] = "Backup",
        ["Daten als Datei"] = "Data as a file",
        ["Für ein zweites Gerät, auch Mac und iPhone."] = "For a second device, including Mac and iPhone.",
        ["Wörterbuch, Verlauf, Statistiken und Einstellungen. Beim Import werden die Daten auf diesem Gerät ersetzt."] =
            "Dictionary, history, statistics and settings. Importing replaces the data on this device.",
        ["Die Datei enthält deinen Verlauf im Klartext."] = "The file contains your history in plain text.",
        ["Halten und sprechen, loslassen fügt ein."] = "Hold and speak, release to insert.",
        ["Drücken startet, nochmal drücken fügt ein."] = "Press to start, press again to insert.",
        ["Zweimal tippen startet, einmal tippen fügt ein."] = "Double-tap to start, tap once to insert.",
        ["Füllwörter raus, Satzzeichen rein"] = "Filler words out, punctuation in",
        ["„Komma“, „neue Zeile“ …"] = "“comma”, “new line” …",
        ["Nach einer Sprechpause"] = "After a pause in speech",
        ["Position"] = "Position",
        ["Verhalten"] = "Behavior",
        ["Immer zeigen"] = "Always show",
        ["Fixieren"] = "Lock",
        ["Oder die Pille mit der Maus ziehen."] = "Or drag the pill with the mouse.",

        // MARK: Neuigkeiten
        ["Neuigkeiten"] = "What’s New",
        ["Keine Neuigkeiten gefunden."] = "No news found.",
        ["Neu in shout. {0}"] = "New in shout. {0}",
        ["Überspringen"] = "Skip",
        ["Fertig"] = "Done",
    };
}

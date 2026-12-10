# shout. für Windows — Neuigkeiten

Eine Version je Abschnitt, die neueste oben. Die Versionen sind die der
Windows-App (Tags `windows-v1.x`), nicht die der Mac-App. Format:
`## <Version> — <JJJJ-MM-TT>`, dann `zeigen: ja|nein` (ja = erscheint einmal nach
dem Update im Fenster „Neu in shout.“), optional `video: <name>` (wird unter
Windows ignoriert), dann `### Deutsch` und `### English`.
Innerhalb der Sprachblöcke keine `###`-Überschriften — **fett** statt dessen.
Die Seite **Neuigkeiten** zeigt nur Einträge bis zur laufenden Version.

## 1.4.0 — 2026-12-10
zeigen: ja

### Deutsch
**Einstellungen neu geordnet.** Die Seitenleiste ist jetzt in Gruppen gegliedert, wie in der Mac-App. Alles zur Aufnahme-Pille steht auf der neuen Seite **Pille**. Sprache, Autostart, Aktualisierung, Sicherung und Unterstützen findest du unter **Allgemein**. Die Texte unter den Einstellungen sind kurz, die ausführliche Erklärung erscheint, wenn du mit der Maus auf den Titel zeigst.

**Weniger Arbeitsspeicher.** Ist **Text automatisch aufräumen** aus, lädt shout. das Modell zum Aufbereiten nur noch, wenn du es brauchst, etwa für ein Protokoll. Nach 10 Minuten ohne Nutzung gibt shout. es wieder frei.

**Neu: Neuigkeiten.** Die neue Seite **Neuigkeiten** in der Seitenleiste zeigt, was sich in jeder Version geändert hat. Nach einem Update stellt shout. die wichtigsten Neuerungen einmal kurz vor.

**Behoben:** Die Spracherkennung hängte an Diktate manchmal ein „Vielen Dank.“ an, das nie gesagt wurde. Whisper erfindet solche Untertitel-Floskeln gern in der kurzen Stille am Ende einer Aufnahme. shout. streicht sie jetzt, wenn in diesem Moment keine Sprache zu hören war. Ein „Vielen Dank“, das du wirklich sagst, bleibt stehen.

### English
**Settings reorganised.** The sidebar is now arranged in groups, like in the Mac app. Everything about the recording pill is on the new **Pill** page. Language, start at login, updates, backup and support are under **General**. The texts below the settings are short; the full explanation appears when you point at the title.

**Less memory.** When **Clean up text automatically** is off, shout. only loads the cleanup model when you need it, for example for minutes. After 10 minutes without use, shout. releases it again.

**New: What’s New.** The new **What’s New** page in the sidebar shows what changed in each version. After an update, shout. briefly introduces the most important changes once.

**Fixed:** Speech recognition sometimes added a “Thank you.” to the end of a dictation that was never said. Whisper tends to invent such subtitle phrases in the short silence at the end of a recording. shout. now removes them when no speech could be heard at that moment. A “thank you” you actually say stays in.

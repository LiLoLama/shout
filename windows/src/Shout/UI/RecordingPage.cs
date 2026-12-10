using Shout.App;
using Shout.Core;

namespace Shout.UI;

/// <summary>
/// „Aufnahme & Text" — Aufbau und Texte wie SettingsView.swift der Mac-App,
/// einschließlich der Aufnahme-Art (halten/umschalten): den Halten-Modus trägt
/// unter Windows ein Tastatur-Hook, siehe <see cref="HotkeyManager"/>. Die Pille
/// steht auf <see cref="PillPage"/>, Sprache der Oberfläche, Autostart und
/// Aktualisierung auf <see cref="GeneralPage"/>.
/// </summary>
internal sealed class RecordingPage : PageBase
{
    protected override int MaxContentWidth => 520;

    private readonly TrayContext app;
    private readonly DashboardForm form;
    private readonly Keycap hotkeyCap;
    private readonly Keycap silenceValue;
    private readonly ConsoleButton changeHotkey;
    private readonly ConsolePanel recording;

    public RecordingPage(TrayContext app, DashboardForm form)
    {
        this.app = app;
        this.form = form;
        var s = Settings.Shared;

        // MARK: Aufnahme

        hotkeyCap = new Keycap(HotkeyManager.Describe(s.HotkeyModifiers, s.HotkeyKey));
        changeHotkey = new ConsoleButton(Loc.T("Ändern"));
        changeHotkey.Click2 += BeginHotkeyCapture;

        // Die Karte steht schon hier, weil der Umschalter unten auf sie zugreift.
        recording = new ConsolePanel { Title = Loc.T("Aufnahme") };
        var card = recording;

        var mode = new ConsoleSegmented(new[]
        {
            ("hold", Loc.T("Halten")),
            ("toggle", Loc.T("Umschalten")),
            ("doubleTap", Loc.T("Doppeltipp")),
        }, s.HotkeyMode is "hold" or "doubleTap" ? s.HotkeyMode : "toggle");
        mode.Changed += key =>
        {
            s.HotkeyMode = key;
            s.Save();
            // Die Aufnahme-Art entscheidet, WIE der Hotkey registriert wird
            // (RegisterHotKey oder Tastatur-Hook) — also neu registrieren.
            app.RegisterHotkeyFromSettings();
            // Der Hilfetext der Zeile hängt am Modus — Höhe neu rechnen.
            card.Relayout();
            form.PageHeightChanged();
        };

        var autoStop = new ConsoleToggle(s.AutoStopEnabled);
        autoStop.Changed += value =>
        {
            s.AutoStopEnabled = value;
            s.Save();
            // „Pause bis Stopp" erscheint/verschwindet — Höhe neu berechnen.
            form.PageHeightChanged();
        };

        silenceValue = new Keycap($"{s.SilenceSeconds:0.0} s");
        var silenceSlider = new ConsoleSlider(0.5, 3.0, 0.1, s.SilenceSeconds, 130);
        silenceSlider.Changed += value =>
        {
            s.SilenceSeconds = value;
            s.Save();
            silenceValue.SetText($"{value:0.0} s");
        };

        // Der NAME ist die Auswahl, nicht der Index: Der verschiebt sich beim
        // An- und Abstecken anderer Geräte, und shout. nähme dann ein anderes
        // Mikrofon, ohne es zu sagen.
        var mic = new ConsoleDropdown(220);
        var devices = new List<(string, string)> { ("", Loc.T("Systemstandard")) };
        devices.AddRange(AudioRecorder.InputDevices().Select(d => (d.Name, d.Name)));
        mic.SetItems(devices, s.InputDeviceName);
        mic.Changed += key =>
        {
            s.InputDeviceName = key;
            s.InputDeviceIndex = -1;
            s.Save();
        };

        recording.Add(new PanelRow
        {
            Title = Loc.T("Aufnahme-Art"),
            HelpFor = () => Settings.Shared.HotkeyMode switch
            {
                "hold" => Loc.T("Halten und sprechen, loslassen fügt ein."),
                "doubleTap" => Loc.T("Zweimal tippen startet, einmal tippen fügt ein."),
                _ => Loc.T("Drücken startet, nochmal drücken fügt ein."),
            },
            Trailing = mode,
        });
        recording.Add(Loc.T("So startest du"), null,
                      new Cluster(new Control[] { hotkeyCap, changeHotkey }),
                      Loc.T("Drück die Tastenkombination, mit der du diktieren willst. Eine Funktionstaste geht auch allein, ebenso eine einzelne Modifier-Taste (drücken und loslassen)."));
        recording.Add(Loc.T("Von selbst aufhören"), Loc.T("Nach einer Sprechpause"), autoStop,
                      Loc.T("Stoppt automatisch nach kurzer Sprechpause (im Umschalt-Modus)."));
        recording.Add(new PanelRow
        {
            Title = Loc.T("Pause bis Stopp"),
            Trailing = new Cluster(new Control[] { silenceSlider, silenceValue }, 12),
            VisibleWhen = () => Settings.Shared.AutoStopEnabled,
        });
        recording.Add(Loc.T("Mikrofon"), null, mic, Loc.T("Gilt fürs Diktat und für den Meeting-Mitschnitt."));
        Push(recording, 0);

        // MARK: Text

        var formatting = new ConsoleToggle(s.FormattingEnabled);
        formatting.Changed += value =>
        {
            s.FormattingEnabled = value;
            s.Save();
            app.FormattingSwitched();   // an: laden und geladen halten; aus: Leerlauf-Timer
        };

        var speechCommands = new ConsoleToggle(s.SpeechCommandsEnabled);
        speechCommands.Changed += value => { s.SpeechCommandsEnabled = value; s.Save(); };

        var clipboard = new ConsoleToggle(s.KeepInClipboard);
        clipboard.Changed += value => { s.KeepInClipboard = value; s.Save(); };

        var text = new ConsolePanel { Title = Loc.T("Text") };
        text.Add(Loc.T("Text automatisch aufräumen"), Loc.T("Füllwörter raus, Satzzeichen rein"), formatting,
                 Loc.T("Füllwörter raus, Satzzeichen und Aufzählungen setzen. Lädt ein zweites Modell."));
        text.Add(Loc.T("Sprachbefehle"), Loc.T("„Komma“, „neue Zeile“ …"), speechCommands,
                 Loc.T("‚Komma', ‚Punkt', ‚Fragezeichen', ‚neue Zeile', ‚neuer Absatz' werden zu echten Satzzeichen/Umbrüchen. Auf Englisch ebenso (‚comma', ‚period', ‚new line')."));
        text.Add(Loc.T("In der Zwischenablage behalten"), null, clipboard,
                 Loc.T("Das Diktat bleibt zusätzlich in der Zwischenablage — sonst wird der vorherige Inhalt wiederhergestellt."));
        Push(text);

        // MARK: Sprache & Ton

        var language = new ConsoleDropdown(170);
        language.SetItems(new[]
        {
            ("de", Loc.T("Deutsch")),
            ("en", Loc.T("English")),
            ("auto", Loc.T("Automatisch")),
        }, s.Language);
        language.Changed += key => { s.Language = key; s.Save(); };

        var soundCues = new ConsoleToggle(s.SoundCuesEnabled);
        soundCues.Changed += value => { s.SoundCuesEnabled = value; s.Save(); };

        var sound = new ConsolePanel { Title = Loc.T("Sprache & Ton") };
        sound.Add(Loc.T("Diktier-Sprache"), null, language,
                  Loc.T("Sprache der Transkription. „Automatisch“ erkennt sie pro Aufnahme selbst."));
        sound.Add(Loc.T("Klang-Signale"), null, soundCues,
                  Loc.T("Dezente Töne beim Start der Aufnahme und wenn der Text eingefügt ist."));
        Push(sound);
    }

    // MARK: Hotkey aufnehmen

    private void BeginHotkeyCapture()
    {
        if (form.IsCapturingHotkey) return;
        hotkeyCap.SetText(Loc.T("Taste drücken …"));
        changeHotkey.SetEnabled(false);
        // Solange abmelden: ein registrierter Hotkey (bzw. der Tastatur-Hook des
        // Halten-Modus) erreicht dieses Fenster nie — die aktuelle Kombination
        // ließe sich sonst nicht erneut auswählen.
        app.PauseHotkey();
        form.CaptureHotkey((mods, key, modifierOnly) =>
        {
            var s = Settings.Shared;
            s.HotkeyModifiers = mods;
            s.HotkeyKey = key;
            s.HotkeyModifierOnly = modifierOnly;
            s.Save();
            hotkeyCap.SetText(HotkeyManager.Describe(mods, key));
            changeHotkey.SetEnabled(true);
            app.RegisterHotkeyFromSettings();
            form.PageHeightChanged();
        });
    }

    /// <summary>Zeigt die aktuell gültige Kombination — nach Abbruch der Aufnahme
    /// (Escape) und wenn die App auf eine Ausweich-Kombination gewechselt ist.</summary>
    public void ShowCurrentHotkey()
    {
        var s = Settings.Shared;
        hotkeyCap.SetText(HotkeyManager.Describe(s.HotkeyModifiers, s.HotkeyKey));
        changeHotkey.SetEnabled(true);
        form.PageHeightChanged();
    }
}

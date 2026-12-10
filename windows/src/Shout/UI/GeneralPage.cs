using Shout.App;
using Shout.Core;

namespace Shout.UI;

/// <summary>
/// „Allgemein" — Oberflächensprache, Start mit Windows und Aktualisierung, Sicherung
/// als Datei (bewusst ohne Cloud) und Unterstützen (Mac: GeneralView.swift). Ersetzt
/// die früheren Seiten „Sync &amp; Geräte" und „Unterstützen".
/// </summary>
internal sealed class GeneralPage : PageBase
{
    protected override int MaxContentWidth => 520;

    private const string DonateUrl = "https://ko-fi.com/lilolama";
    private const string GithubUrl = "https://github.com/LiLoLama/shout";

    private readonly TrayContext app;
    private readonly PersonalDictionary dictionary;
    private readonly DictationHistory history;
    private readonly StatsStore stats;
    private readonly Updater updates;

    private readonly ConsolePanel appPanel = new() { Title = Loc.T("App") };
    private readonly ConsolePanel backupPanel = new() { Title = Loc.T("Sicherung") };
    private readonly ConsoleButton updateButton;
    /// <summary>Kurzzeitige Meldung in der Versionszeile („kopiert" …); leer = keine.</summary>
    private string versionNote = "";
    /// <summary>Ergebnis des letzten Exports/Imports; leer = Standardtext.</summary>
    private string backupStatus = "";

    public GeneralPage(TrayContext app, PersonalDictionary dictionary,
                       DictationHistory history, StatsStore stats)
    {
        this.app = app;
        this.dictionary = dictionary;
        this.history = history;
        this.stats = stats;
        updates = app.Updates;
        var s = Settings.Shared;

        Push(new SectionHeader(Loc.T("Allgemein")), 0);

        // MARK: App

        // Oberflächensprache. Die Texte stecken schon in den fertig gebauten
        // Controls, daher lässt das Fenster sich nach dem Wechsel neu aufbauen.
        var uiLanguage = new ConsoleDropdown(170);
        uiLanguage.SetItems(Loc.LanguageOptions, s.UiLanguage);
        uiLanguage.Changed += key =>
        {
            s.UiLanguage = key;
            s.Save();
            Loc.Initialize();
            app.ApplyLanguageChange();
        };

        var startAtLogin = new ConsoleToggle(Autostart.IsEnabled);
        var startHint = TextBlock.Warning(
            Loc.T("Der Autostart ließ sich nicht eintragen — auf verwalteten Rechnern ist das gesperrt."));
        startHint.Visible = false;
        startAtLogin.Changed += value =>
        {
            var ok = Autostart.Apply(value);
            s.StartAtLogin = ok && value;
            s.Save();
            startHint.Visible = !ok;
            NotifyHeightChanged();
        };

        var autoUpdate = new ConsoleToggle(s.AutoUpdateCheck);
        autoUpdate.Changed += value => { s.AutoUpdateCheck = value; s.Save(); };

        updateButton = new ConsoleButton(Loc.T("Jetzt prüfen"));
        updateButton.Click2 += UpdateButtonClicked;

        // Version zum Kopieren: In einem Fehlerbericht ist sie die erste Frage,
        // und aus einem Bildschirmfoto tippt sie niemand gern ab.
        var copyVersion = new ConsoleButton(Loc.T("Version kopieren"));
        copyVersion.Click2 += () =>
        {
            try
            {
                Clipboard.SetText($"shout. {updates.CurrentVersion} ({Environment.OSVersion.Version})");
                versionNote = Loc.T("Version in die Zwischenablage kopiert.");
            }
            catch
            {
                versionNote = Loc.T("Die Zwischenablage ist gerade belegt.");
            }
            appPanel.Relayout();
            NotifyHeightChanged();
        };

        appPanel.Add(Loc.T("Oberfläche"), null, uiLanguage,
                     Loc.T("Sprache der Bedienoberfläche. „Wie das System“ folgt der Windows-Anzeigesprache."));
        appPanel.Add(Loc.T("Mit Windows starten"), null, startAtLogin,
                     Loc.T("shout. läuft nach der Anmeldung von selbst im Infobereich."));
        appPanel.Add(new PanelRow
        {
            Title = Loc.T("Automatisch aktualisieren"),
            // Einzeiler mit dem Stand („ist aktuell", „Version … bereit" …).
            HelpFor = () => updates.StatusText,
            Trailing = new Cluster(new Control[] { updateButton, autoUpdate }),
            Tip = Loc.T("Beim Start still prüfen und im Hintergrund laden. Melden tut sich shout. erst, wenn eine Version bereitliegt."),
        });
        appPanel.Add(new PanelRow
        {
            Title = Loc.F("shout. {0} für Windows", updates.CurrentVersion),
            HelpFor = () => versionNote,
            Trailing = copyVersion,
        });
        Push(appPanel);
        Push(startHint, 4);

        // MARK: Sicherung

        var export = new ConsoleButton(Loc.T("Exportieren …"));
        export.Click2 += Export;
        var import = new ConsoleButton(Loc.T("Importieren …"));
        import.Click2 += Import;

        backupPanel.Add(new PanelRow
        {
            Title = Loc.T("Daten als Datei"),
            HelpFor = () => backupStatus.Length > 0
                ? backupStatus
                : Loc.T("Für ein zweites Gerät, auch Mac und iPhone."),
            Trailing = new Cluster(new Control[] { export, import }, 8),
            Tip = Loc.T("Wörterbuch, Verlauf, Statistiken und Einstellungen. Beim Import werden die Daten auf diesem Gerät ersetzt."),
        });
        Push(backupPanel);
        Push(TextBlock.Footnote(Loc.T("Die Datei enthält deinen Verlauf im Klartext.")), 6);

        // MARK: Unterstützen

        var github = new ConsoleButton("GitHub", icon: Icons.Kind.Code);
        github.Click2 += () => OpenUrl(GithubUrl);
        var donate = new ConsoleButton(Loc.T("Unterstützen"), primary: true, icon: Icons.Kind.Coffee);
        donate.Click2 += () => OpenUrl(DonateUrl);

        var support = new ConsoleBox { ContentHeaderHeight = 52 };
        support.PaintContent = (g, inner) =>
        {
            Icons.Draw(g, Icons.Kind.Heart, new RectangleF(inner.X, inner.Y, 36, 36), Theme.Live, 30f);
            TextRenderer.DrawText(g, Loc.T("shout. ist Open Source"), Theme.PageTitle,
                                  new Rectangle(inner.X + 48, inner.Y + 2, inner.Width - 48, 24),
                                  Theme.Gray(0.95), TextFormatFlags.NoPrefix);
            TextRenderer.DrawText(g, Loc.T("Kostenlos, quelloffen und komplett lokal."), Theme.Small,
                                  new Rectangle(inner.X + 48, inner.Y + 26, inner.Width - 48, 20),
                                  Theme.Gray(0.58), TextFormatFlags.NoPrefix);
        };
        support.Add(new Cluster(new Control[] { github, donate }), 0);
        Push(support);

        RefreshUpdateState();
    }

    // MARK: Aktualisierung

    /// <summary>Je nach Zustand suchen, laden oder neu starten.</summary>
    private void UpdateButtonClicked()
    {
        switch (updates.Status)
        {
            case Updater.State.Available:
                _ = Task.Run(updates.DownloadAsync);
                break;
            case Updater.State.ReadyToRestart:
                updates.ApplyAndRestart();
                break;
            case Updater.State.Unsupported:
                OpenUrl(GithubUrl + "/releases/latest");
                break;
            default:
                _ = Task.Run(async () =>
                {
                    await updates.CheckAsync();
                    if (updates.Status == Updater.State.Available) await updates.DownloadAsync();
                });
                break;
        }
    }

    /// <summary>Statuszeile und Knopfbeschriftung nachziehen (vom TrayContext gerufen).</summary>
    public void RefreshUpdateState()
    {
        updateButton.Text = updates.Status switch
        {
            Updater.State.Available => Loc.T("Jetzt laden"),
            Updater.State.ReadyToRestart => Loc.T("Neu starten und übernehmen"),
            Updater.State.Unsupported => Loc.T("Releases auf GitHub öffnen"),
            _ => Loc.T("Jetzt prüfen"),
        };
        updateButton.SetEnabled(updates.Status is not (Updater.State.Checking or Updater.State.Downloading));
        appPanel.Relayout();
        NotifyHeightChanged();
    }

    // MARK: Sicherung

    private void Export()
    {
        using var dialog = new SaveFileDialog
        {
            FileName = "shout-backup.json",
            Filter = Loc.T("shout-Backup (*.json)|*.json"),
        };
        if (dialog.ShowDialog() != DialogResult.OK) return;
        try
        {
            BackupBundle.ExportToFile(dialog.FileName, dictionary, history, stats);
            ShowBackupStatus(Loc.F("Exportiert nach {0}.", Path.GetFileName(dialog.FileName)));
        }
        catch (Exception ex)
        {
            ShowBackupStatus(Loc.F("Export fehlgeschlagen: {0}", ex.Message));
        }
    }

    private void Import()
    {
        using var dialog = new OpenFileDialog { Filter = Loc.T("shout-Backup (*.json)|*.json") };
        if (dialog.ShowDialog() != DialogResult.OK) return;
        if (MessageBox.Show(
                Loc.T("Import ERSETZT Wörterbuch, Verlauf und Statistiken auf diesem Gerät. Fortfahren?"),
                "shout.", MessageBoxButtons.YesNo, MessageBoxIcon.Warning) != DialogResult.Yes) return;

        ShowBackupStatus(BackupBundle.ImportFromFile(dialog.FileName, dictionary, history, stats));
        // Der Import kann den Schalter der Aufbereitung umgelegt haben (Mac: formattingSwitched).
        app.FormattingSwitched();
    }

    private void ShowBackupStatus(string message)
    {
        backupStatus = message;
        backupPanel.Relayout();
        NotifyHeightChanged();
    }

    private static void OpenUrl(string url)
    {
        try
        {
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(url)
            {
                UseShellExecute = true,
            });
        }
        catch
        {
            // Kein Standardbrowser gesetzt — dann passiert schlicht nichts.
        }
    }
}

using Shout.App;
using Shout.Core;

namespace Shout.UI;

/// <summary>
/// „Pille" — alles zur Aufnahme-Pille an einem Ort (Mac: PillSettingsView.swift).
/// Unter Windows gibt es Position, „Immer zeigen" und „Fixieren"; Stil,
/// Ausrichtung und Live-Vorschau des Mac fehlen hier noch.
/// </summary>
internal sealed class PillPage : PageBase
{
    protected override int MaxContentWidth => 520;

    public PillPage(TrayContext app)
    {
        var s = Settings.Shared;

        // MARK: Position

        var pillPosition = new ConsoleDropdown(170);
        pillPosition.SetItems(PillPositionItems(), s.PillCustom ? "custom" : s.PillAnchor);
        pillPosition.Changed += key =>
        {
            if (key == "custom") return;
            s.PillAnchor = key;
            s.PillCustom = false;
            s.Save();
            pillPosition.SetItems(PillPositionItems(), key);
            app.RepositionPill();
        };

        var position = new ConsolePanel { Title = Loc.T("Position") };
        position.Add(new PanelRow
        {
            Title = Loc.T("Position"),
            HelpFor = () => Settings.Shared.PillCustom
                ? Loc.T("Frei verschoben")
                : Loc.T("Oder die Pille mit der Maus ziehen."),
            Trailing = pillPosition,
            Tip = Loc.T("Wähle eine Ecke — oder zieh die Pille einfach mit der Maus an eine beliebige Stelle."),
        });
        Push(position, 0);

        // MARK: Verhalten

        var persistentPill = new ConsoleToggle(s.PersistentPill);
        persistentPill.Changed += value =>
        {
            s.PersistentPill = value;
            s.Save();
            app.ApplyPersistentPill();
        };

        var pillLocked = new ConsoleToggle(s.PillLocked);
        pillLocked.Changed += value => { s.PillLocked = value; s.Save(); };

        var behavior = new ConsolePanel { Title = Loc.T("Verhalten") };
        behavior.Add(Loc.T("Immer zeigen"), null, persistentPill,
                     Loc.T("Zeigt die Aufnahme-Pille dauerhaft am Bildschirmrand — per Klick starten, mit ✕/✓ abbrechen oder einfügen."));
        behavior.Add(Loc.T("Fixieren"), null, pillLocked,
                     Loc.T("Verhindert das Verschieben mit der Maus. Praktisch, wenn sie einmal richtig sitzt — ein Klick daneben rückt sie dann nicht mehr weg."));
        Push(behavior);
    }

    private static (string Key, string Label)[] PillPositionItems()
    {
        var items = new List<(string, string)>
        {
            ("bottomCenter", Loc.T("Unten Mitte")),
            ("bottomLeft", Loc.T("Unten links")),
            ("bottomRight", Loc.T("Unten rechts")),
            ("topCenter", Loc.T("Oben Mitte")),
            ("topLeft", Loc.T("Oben links")),
            ("topRight", Loc.T("Oben rechts")),
        };
        if (Settings.Shared.PillCustom) items.Add(("custom", Loc.T("Frei verschoben")));
        return items.ToArray();
    }
}

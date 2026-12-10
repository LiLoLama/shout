namespace Shout.Core;

/// <summary>
/// Versionsnummer wie „1.4.0“ — verglichen Stelle für Stelle als Zahl; fehlende
/// Stellen gelten als 0 (1.4 == 1.4.0). Mac: AppVersion in Changelog.swift.
/// </summary>
public sealed class AppVersion : IComparable<AppVersion>, IEquatable<AppVersion>
{
    public IReadOnlyList<int> Parts { get; }

    private AppVersion(List<int> parts) => Parts = parts;

    /// <summary>null, wenn der Text keine Versionsnummer ist (höchstens vier Stellen,
    /// nur Ziffern).</summary>
    public static AppVersion? Parse(string? text)
    {
        if (text == null) return null;
        var teile = text.Trim().Split('.');
        if (teile.Length == 0 || teile.Length > 4) return null;
        var zahlen = new List<int>(teile.Length);
        foreach (var teil in teile)
        {
            if (teil.Length == 0 || !teil.All(c => c is >= '0' and <= '9')) return null;
            if (!int.TryParse(teil, out var zahl)) return null;
            zahlen.Add(zahl);
        }
        return new AppVersion(zahlen);
    }

    private List<int> Normalized
    {
        get
        {
            var p = Parts.ToList();
            while (p.Count > 1 && p[^1] == 0) p.RemoveAt(p.Count - 1);
            return p;
        }
    }

    public int CompareTo(AppVersion? other)
    {
        if (other is null) return 1;
        var n = Math.Max(Parts.Count, other.Parts.Count);
        for (var i = 0; i < n; i++)
        {
            var a = i < Parts.Count ? Parts[i] : 0;
            var b = i < other.Parts.Count ? other.Parts[i] : 0;
            if (a != b) return a.CompareTo(b);
        }
        return 0;
    }

    public bool Equals(AppVersion? other) => other is not null && CompareTo(other) == 0;
    public override bool Equals(object? obj) => obj is AppVersion v && Equals(v);
    public override int GetHashCode() => string.Join(".", Normalized).GetHashCode();
    public override string ToString() => string.Join(".", Parts);

    public static bool operator <(AppVersion a, AppVersion b) => a.CompareTo(b) < 0;
    public static bool operator >(AppVersion a, AppVersion b) => a.CompareTo(b) > 0;
    public static bool operator <=(AppVersion a, AppVersion b) => a.CompareTo(b) <= 0;
    public static bool operator >=(AppVersion a, AppVersion b) => a.CompareTo(b) >= 0;
}

/// <summary>Eine Version aus <c>windows/CHANGELOG.md</c>.</summary>
public sealed record ChangelogEntry(
    AppVersion Version,
    string Date,
    bool Highlight,     // „zeigen: ja“ — erscheint einmal im Fenster „Neu in shout.“
    string? Video,      // Name einer Animation (Mac); unter Windows gelesen, nicht gezeigt
    string German,
    string English)
{
    public string Text(bool german) => german ? German : English;
}

/// <summary>
/// Liest das Update-Log. Ein fehlerhafter Abschnitt wird übersprungen (und
/// protokolliert) — der Rest bleibt lesbar, die App stürzt nie an der Datei ab
/// (Mac: ChangelogParser in Changelog.swift).
///
/// <para>Format: <c>## &lt;Version&gt; — &lt;JJJJ-MM-TT&gt;</c>, dann
/// <c>zeigen: ja|nein</c>, optional <c>video: &lt;name&gt;</c>, dann
/// <c>### Deutsch</c> und <c>### English</c>.</para>
/// </summary>
public static class ChangelogParser
{
    /// <summary>Name der eingebetteten Ressource (siehe Shout.csproj).</summary>
    public const string ResourceName = "CHANGELOG.md";

    /// <summary>Wird für jeden übersprungenen Abschnitt gerufen (Kopfzeile).</summary>
    public static Action<string>? OnSkipped { get; set; }

    public static List<ChangelogEntry> Parse(string text)
    {
        var zeilen = text.Replace("\r\n", "\n").Split('\n');
        var abschnitte = new List<List<string>>();
        foreach (var zeile in zeilen)
        {
            if (zeile.StartsWith("## ", StringComparison.Ordinal))
                abschnitte.Add(new List<string> { zeile });
            else if (abschnitte.Count > 0)
                abschnitte[^1].Add(zeile);
        }

        var ergebnis = new List<ChangelogEntry>();
        var gesehen = new HashSet<AppVersion>();
        foreach (var abschnitt in abschnitte)
        {
            ChangelogEntry? eintrag;
            try
            {
                eintrag = Entry(abschnitt);
            }
            catch
            {
                eintrag = null;
            }
            if (eintrag == null)
            {
                OnSkipped?.Invoke(abschnitt[0]);
                continue;
            }
            // Doppelte Version: Der erste (obere) Abschnitt gilt.
            if (!gesehen.Add(eintrag.Version)) continue;
            ergebnis.Add(eintrag);
        }
        return ergebnis.OrderByDescending(e => e.Version).ToList();
    }

    /// <summary>Die mitgelieferte Datei. Leere Liste, wenn sie fehlt oder nicht lesbar ist.</summary>
    public static List<ChangelogEntry> LoadBundled()
    {
        try
        {
            using var stream = typeof(ChangelogParser).Assembly.GetManifestResourceStream(ResourceName);
            if (stream == null) return new List<ChangelogEntry>();
            using var reader = new StreamReader(stream, System.Text.Encoding.UTF8);
            return Parse(reader.ReadToEnd());
        }
        catch
        {
            return new List<ChangelogEntry>();
        }
    }

    private static ChangelogEntry? Entry(List<string> zeilen)
    {
        var kopf = zeilen[0][3..].Trim();
        var teile = kopf.Split(" — ");
        if (teile.Length != 2) teile = kopf.Split(" - ");
        if (teile.Length != 2) return null;
        var version = AppVersion.Parse(teile[0]);
        var datum = teile[1].Trim();
        if (version == null || !IsDate(datum)) return null;

        bool? highlight = null;
        string? video = null;
        var videoUngueltig = false;
        var bloecke = new Dictionary<string, List<string>>(StringComparer.Ordinal);
        string? aktuell = null;
        foreach (var zeile in zeilen.Skip(1))
        {
            if (zeile.StartsWith("### ", StringComparison.Ordinal))
            {
                aktuell = zeile[4..].Trim();
                bloecke[aktuell] = new List<string>();
                continue;
            }
            if (aktuell != null)
            {
                bloecke[aktuell].Add(zeile);
                continue;
            }
            var t = zeile.Trim();
            if (t.StartsWith("zeigen:", StringComparison.Ordinal))
            {
                highlight = t[7..].Trim().ToLowerInvariant() switch
                {
                    "ja" => true,
                    "nein" => false,
                    _ => null,
                };
            }
            else if (t.StartsWith("video:", StringComparison.Ordinal))
            {
                var name = t[6..].Trim();
                if (name.Length == 0) video = null;
                else if (name.All(c => c < 128 && (char.IsLetterOrDigit(c) || c == '-'))) video = name;
                else videoUngueltig = true;
            }
        }

        if (highlight is not { } zeigen || videoUngueltig) return null;
        var deutsch = Block(bloecke.GetValueOrDefault("Deutsch"));
        var englisch = Block(bloecke.GetValueOrDefault("English"));
        if (deutsch == null || englisch == null) return null;
        return new ChangelogEntry(version, datum, zeigen, video, deutsch, englisch);
    }

    private static string? Block(List<string>? zeilen)
    {
        if (zeilen == null) return null;
        var text = string.Join("\n", zeilen).Trim();
        return text.Length == 0 ? null : text;
    }

    /// <summary>„JJJJ-MM-TT“.</summary>
    private static bool IsDate(string s)
    {
        if (s.Length != 10 || s[4] != '-' || s[7] != '-') return false;
        for (var i = 0; i < s.Length; i++)
            if (i != 4 && i != 7 && s[i] is < '0' or > '9') return false;
        return true;
    }
}

/// <summary>
/// Was das Fenster „Neu in shout.“ zeigt und welche Einträge die Seite
/// „Neuigkeiten“ listet (Mac: WhatsNewDecider in WhatsNew.swift).
/// </summary>
public static class WhatsNewDecider
{
    /// <summary>Die letzte Windows-Version ohne dieses Fenster. Wer von dort (oder
    /// früher) aktualisiert, hat sich noch nichts gemerkt — für ihn gilt diese.</summary>
    public static readonly AppVersion Baseline = AppVersion.Parse("1.3.0")!;

    /// <summary>
    /// Einträge mit <c>zeigen: ja</c>, die neuer sind als die zuletzt gesehene
    /// Version und nicht neuer als die laufende — neueste zuerst.
    /// <paramref name="freshInstall"/>: allererster Start, da zeigt das Fenster nichts.
    /// </summary>
    public static List<ChangelogEntry> EntriesToShow(IEnumerable<ChangelogEntry> all, AppVersion? lastSeen,
                                                     AppVersion current, bool freshInstall)
    {
        if (freshInstall) return new List<ChangelogEntry>();
        var ab = lastSeen ?? Baseline;
        return all.Where(e => e.Highlight && e.Version > ab && e.Version <= current)
                  .OrderByDescending(e => e.Version)
                  .ToList();
    }

    /// <summary>Für die Seite „Neuigkeiten“: alles bis zur laufenden Version.</summary>
    public static List<ChangelogEntry> Released(IEnumerable<ChangelogEntry> all, AppVersion? current)
        => all.Where(e => current == null || e.Version <= current)
              .OrderByDescending(e => e.Version)
              .ToList();

    /// <summary>Was als „zuletzt gesehen“ gespeichert wird: nur nach oben. Nach einem
    /// Downgrade bleibt die höhere Version stehen.</summary>
    public static AppVersion MarkSeen(AppVersion? stored, AppVersion current)
        => stored != null && stored >= current ? stored : current;
}

/// <summary>
/// Zerlegt den Markdown eines Eintrags für die Anzeige: Absätze, <c>- </c>-Listen
/// und fette Stellen (<c>**…**</c>). Mehr Auszeichnung kennt das Log nicht
/// (Mac: ChangelogText.blocks in NewsView.swift).
/// </summary>
public static class ChangelogMarkup
{
    public sealed record Block(bool IsList, IReadOnlyList<string> Lines);

    /// <summary>Ein Stück Text, fett oder nicht.</summary>
    public readonly record struct Run(string Text, bool Bold);

    /// <summary>Teilt an Leerzeilen in Absätze; zusammenhängende <c>- </c>-Zeilen
    /// werden eine Liste, eingerückte Zeilen setzen den Listenpunkt fort.</summary>
    public static List<Block> Blocks(string markdown)
    {
        var ergebnis = new List<Block>();
        var absatz = new List<string>();
        var liste = new List<string>();

        void AbsatzAbschliessen()
        {
            if (absatz.Count > 0) { ergebnis.Add(new Block(false, new[] { string.Join(" ", absatz) })); absatz = new List<string>(); }
        }
        void ListeAbschliessen()
        {
            if (liste.Count > 0) { ergebnis.Add(new Block(true, liste.ToArray())); liste = new List<string>(); }
        }

        foreach (var zeile in markdown.Replace("\r\n", "\n").Split('\n'))
        {
            var t = zeile.Trim();
            if (t.Length == 0)
            {
                AbsatzAbschliessen();
                ListeAbschliessen();
            }
            else if (t.StartsWith("- ", StringComparison.Ordinal))
            {
                AbsatzAbschliessen();
                liste.Add(t[2..].Trim());
            }
            else if (liste.Count > 0 && zeile.Length > 0 && char.IsWhiteSpace(zeile[0]))
            {
                liste[^1] += " " + t;
            }
            else
            {
                ListeAbschliessen();
                absatz.Add(t);
            }
        }
        AbsatzAbschliessen();
        ListeAbschliessen();
        return ergebnis;
    }

    /// <summary>Zerlegt eine Zeile an <c>**</c>. Ein nicht geschlossenes <c>**</c>
    /// bleibt als Text stehen, statt den Rest fett zu machen.</summary>
    public static List<Run> Inline(string line)
    {
        var runs = new List<Run>();
        var rest = line;
        while (rest.Length > 0)
        {
            var open = rest.IndexOf("**", StringComparison.Ordinal);
            var close = open >= 0 ? rest.IndexOf("**", open + 2, StringComparison.Ordinal) : -1;
            if (open < 0 || close < 0)
            {
                runs.Add(new Run(rest, false));
                break;
            }
            if (open > 0) runs.Add(new Run(rest[..open], false));
            if (close > open + 2) runs.Add(new Run(rest[(open + 2)..close], true));
            rest = rest[(close + 2)..];
        }
        return runs;
    }

    /// <summary>Klartext ohne Auszeichnung (z. B. für Screenreader).</summary>
    public static string Plain(string markdown)
        => string.Join("\n\n", Blocks(markdown).Select(b => string.Join("\n",
               b.Lines.Select(l => (b.IsList ? "• " : "") + string.Concat(Inline(l).Select(r => r.Text))))));
}

using Shout.Core;
using Xunit;

namespace Shout.Tests;

public class AppVersionTests
{
    [Theory]
    [InlineData("1.4.0", "1.4", 0)]
    [InlineData("1.4.1", "1.4", 1)]
    [InlineData("1.10.0", "1.9.9", 1)]
    [InlineData("2", "1.99.99", 1)]
    [InlineData("1.3.0", "1.4.0", -1)]
    public void VergleichtStelleFuerStelle(string a, string b, int expected)
        => Assert.Equal(expected, Math.Sign(AppVersion.Parse(a)!.CompareTo(AppVersion.Parse(b))));

    [Theory]
    [InlineData("")]
    [InlineData("1..0")]
    [InlineData("1.4.0-beta")]
    [InlineData("v1.4")]
    [InlineData("1.2.3.4.5")]
    [InlineData("1.٣")]   // keine ASCII-Ziffer
    public void LehntUngueltigesAb(string text) => Assert.Null(AppVersion.Parse(text));

    [Fact]
    public void GleichheitIgnoriertNullenAmEnde()
    {
        Assert.Equal(AppVersion.Parse("1.4"), AppVersion.Parse("1.4.0"));
        Assert.Equal(AppVersion.Parse("1.4")!.GetHashCode(), AppVersion.Parse("1.4.0.0")!.GetHashCode());
    }
}

public class ChangelogParserTests
{
    private const string Sample = """
        # shout. für Windows — Neuigkeiten

        Kopftext, der ignoriert wird.

        ## 1.4.0 — 2026-12-10
        zeigen: ja

        ### Deutsch
        **Neu:** Einstellungen neu geordnet.

        - Pille
        - Allgemein

        ### English
        **New:** Settings reorganised.

        ## 1.3.1 - 2026-11-02
        zeigen: nein
        video: pille-2

        ### Deutsch
        Behoben.

        ### English
        Fixed.
        """;

    [Fact]
    public void LiestEintraegeNeuesteZuerst()
    {
        var entries = ChangelogParser.Parse(Sample);
        Assert.Equal(2, entries.Count);
        Assert.Equal("1.4.0", entries[0].Version.ToString());
        Assert.Equal("2026-12-10", entries[0].Date);
        Assert.True(entries[0].Highlight);
        Assert.StartsWith("**Neu:**", entries[0].German);
        Assert.Contains("- Allgemein", entries[0].German);
        Assert.Equal("**New:** Settings reorganised.", entries[0].English);
        Assert.Equal("**New:** Settings reorganised.", entries[0].Text(german: false));
    }

    [Fact]
    public void BindestrichAlsTrennerUndVideoWerdenGelesen()
    {
        var entry = ChangelogParser.Parse(Sample)[1];
        Assert.Equal("1.3.1", entry.Version.ToString());
        Assert.False(entry.Highlight);
        Assert.Equal("pille-2", entry.Video);
    }

    [Fact]
    public void WindowsZeilenumbruecheStoerenNicht()
    {
        // Erst vereinheitlichen: Auf einem Windows-Checkout (autocrlf) hat die
        // Quelldatei schon CRLF, ein blindes Ersetzen ergäbe sonst \r\r\n.
        var entries = ChangelogParser.Parse(Sample.Replace("\r\n", "\n").Replace("\n", "\r\n"));
        Assert.Equal(2, entries.Count);
        Assert.DoesNotContain('\r', entries[0].German);
    }

    [Theory]
    [InlineData("## 1.5.0\nzeigen: ja\n### Deutsch\nA\n### English\nB")]                       // ohne Datum
    [InlineData("## 1.5.0 — 10.12.2026\nzeigen: ja\n### Deutsch\nA\n### English\nB")]          // falsches Datumsformat
    [InlineData("## eins — 2026-12-10\nzeigen: ja\n### Deutsch\nA\n### English\nB")]           // keine Version
    [InlineData("## 1.5.0 — 2026-12-10\n### Deutsch\nA\n### English\nB")]                      // ohne zeigen
    [InlineData("## 1.5.0 — 2026-12-10\nzeigen: vielleicht\n### Deutsch\nA\n### English\nB")]  // zeigen ungültig
    [InlineData("## 1.5.0 — 2026-12-10\nzeigen: ja\n### Deutsch\nA")]                          // English fehlt
    [InlineData("## 1.5.0 — 2026-12-10\nzeigen: ja\n### Deutsch\n\n### English\nB")]           // Deutsch leer
    [InlineData("## 1.5.0 — 2026-12-10\nzeigen: ja\nvideo: ../x\n### Deutsch\nA\n### English\nB")] // Video ungültig
    [InlineData("## \nzeigen: ja")]                                                              // leerer Kopf
    [InlineData("##")]                                                                           // kein Abschnitt
    public void KaputterAbschnittWirdUebersprungenDerRestBleibt(string broken)
    {
        var text = broken + "\n\n" + Sample;
        var skipped = new List<string>();
        ChangelogParser.OnSkipped = skipped.Add;
        try
        {
            var entries = ChangelogParser.Parse(text);
            Assert.Equal(new[] { "1.4.0", "1.3.1" }, entries.Select(e => e.Version.ToString()));
        }
        finally
        {
            ChangelogParser.OnSkipped = null;
        }
    }

    [Fact]
    public void DoppelteVersionZaehltNurEinmalDerObereGilt()
    {
        var text = "## 1.4.0 — 2026-12-11\nzeigen: nein\n### Deutsch\nOben\n### English\nTop\n\n" + Sample;
        var entries = ChangelogParser.Parse(text);
        Assert.Equal(2, entries.Count);
        Assert.Equal("Oben", entries[0].German);
    }

    [Fact]
    public void LeereOderFremdeDateiLiefertNichts()
    {
        Assert.Empty(ChangelogParser.Parse(""));
        Assert.Empty(ChangelogParser.Parse("Nur Text\nohne Abschnitte"));
    }

    [Fact]
    public void MitgelieferteWindowsDateiIstGueltig()
    {
        // Dieselbe Datei, die die App einbettet — ein Tippfehler darin fiele sonst
        // erst auf, wenn die Seite „Neuigkeiten“ leer bleibt.
        var dir = AppContext.BaseDirectory;
        string? path = null;
        for (var d = new DirectoryInfo(dir); d != null; d = d.Parent)
        {
            var candidate = Path.Combine(d.FullName, "windows", "CHANGELOG.md");
            if (File.Exists(candidate)) { path = candidate; break; }
            candidate = Path.Combine(d.FullName, "CHANGELOG.md");
            if (File.Exists(candidate) && File.Exists(Path.Combine(d.FullName, "Shout.sln"))) { path = candidate; break; }
        }
        Assert.NotNull(path);

        var text = File.ReadAllText(path!);
        var headers = text.Split('\n').Count(l => l.StartsWith("## ", StringComparison.Ordinal));
        var entries = ChangelogParser.Parse(text);
        Assert.Equal(headers, entries.Count);
        Assert.Contains(entries, e => e.Version.Equals(AppVersion.Parse("1.4.0")) && e.Highlight);
    }
}

public class WhatsNewDeciderTests
{
    private static ChangelogEntry E(string version, bool highlight)
        => new(AppVersion.Parse(version)!, "2026-12-10", highlight, null, "de " + version, "en " + version);

    private static readonly ChangelogEntry[] All =
    {
        E("1.6.0", true), E("1.5.1", false), E("1.5.0", true), E("1.4.0", true), E("1.3.0", true),
    };

    private static AppVersion V(string s) => AppVersion.Parse(s)!;

    [Fact]
    public void ZeigtHervorgehobeneSeitDerZuletztGesehenen()
    {
        var shown = WhatsNewDecider.EntriesToShow(All, V("1.4.0"), V("1.5.1"), freshInstall: false);
        Assert.Equal(new[] { "1.5.0" }, shown.Select(e => e.Version.ToString()));
    }

    [Fact]
    public void NichtsNeueresAlsDieLaufendeVersion()
    {
        var shown = WhatsNewDecider.EntriesToShow(All, V("1.3.0"), V("1.4.0"), freshInstall: false);
        Assert.Equal(new[] { "1.4.0" }, shown.Select(e => e.Version.ToString()));
    }

    [Fact]
    public void AllerersterStartZeigtNichts()
        => Assert.Empty(WhatsNewDecider.EntriesToShow(All, null, V("1.6.0"), freshInstall: true));

    [Fact]
    public void UpdateOhneGemerkteVersionGiltAbBaseline()
    {
        // Wer von 1.3.0 (vor diesem Fenster) aktualisiert, hat sich noch nichts gemerkt.
        var shown = WhatsNewDecider.EntriesToShow(All, null, V("1.4.0"), freshInstall: false);
        Assert.Equal(new[] { "1.4.0" }, shown.Select(e => e.Version.ToString()));
    }

    [Fact]
    public void MehrereNeuesteZuerst()
    {
        var shown = WhatsNewDecider.EntriesToShow(All, V("1.3.0"), V("1.6.0"), freshInstall: false);
        Assert.Equal(new[] { "1.6.0", "1.5.0", "1.4.0" }, shown.Select(e => e.Version.ToString()));
    }

    [Fact]
    public void SchonGesehenZeigtNichts()
        => Assert.Empty(WhatsNewDecider.EntriesToShow(All, V("1.6.0"), V("1.6.0"), freshInstall: false));

    [Fact]
    public void GemerktWirdNurNachOben()
    {
        Assert.Equal(V("1.5.0"), WhatsNewDecider.MarkSeen(V("1.4.0"), V("1.5.0")));
        Assert.Equal(V("1.6.0"), WhatsNewDecider.MarkSeen(V("1.6.0"), V("1.5.0")));
        Assert.Equal(V("1.5.0"), WhatsNewDecider.MarkSeen(null, V("1.5.0")));
    }

    [Fact]
    public void SeiteZeigtNurVeroeffentlichteVersionen()
    {
        var page = WhatsNewDecider.Released(All, V("1.5.0"));
        Assert.Equal(new[] { "1.5.0", "1.4.0", "1.3.0" }, page.Select(e => e.Version.ToString()));
    }
}

public class ChangelogMarkupTests
{
    [Fact]
    public void AbsaetzeUndListen()
    {
        var blocks = ChangelogMarkup.Blocks("Erster\nAbsatz.\n\n- Eins\n- Zwei\n  geht weiter\nDanach.");
        Assert.Equal(3, blocks.Count);
        Assert.False(blocks[0].IsList);
        Assert.Equal("Erster Absatz.", blocks[0].Lines[0]);
        Assert.True(blocks[1].IsList);
        Assert.Equal(new[] { "Eins", "Zwei geht weiter" }, blocks[1].Lines);
        Assert.Equal("Danach.", blocks[2].Lines[0]);
    }

    [Fact]
    public void FettWirdErkannt()
    {
        var runs = ChangelogMarkup.Inline("**Neu:** Seite **Pille** da.");
        Assert.Equal(new[]
        {
            new ChangelogMarkup.Run("Neu:", true),
            new ChangelogMarkup.Run(" Seite ", false),
            new ChangelogMarkup.Run("Pille", true),
            new ChangelogMarkup.Run(" da.", false),
        }, runs);
    }

    [Fact]
    public void OffenesFettBleibtText()
        => Assert.Equal(new[] { new ChangelogMarkup.Run("Ein ** allein", false) },
                        ChangelogMarkup.Inline("Ein ** allein"));

    [Fact]
    public void KlartextOhneSternchen()
        => Assert.Equal("Neu: da.\n\n• Eins", ChangelogMarkup.Plain("**Neu:** da.\n\n- Eins"));
}

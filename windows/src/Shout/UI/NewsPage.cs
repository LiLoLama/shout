using System.Text.RegularExpressions;
using Shout.App;
using Shout.Core;

namespace Shout.UI;

/// <summary>
/// Dashboard-Seite „Neuigkeiten": alle Einträge aus <c>windows/CHANGELOG.md</c> bis
/// zur laufenden Version, neueste zuerst, Text in der Oberflächensprache
/// (Mac: NewsView.swift). <c>video:</c> wird unter Windows nicht gezeigt.
/// </summary>
internal sealed class NewsPage : PageBase
{
    protected override int MaxContentWidth => 640;

    public NewsPage(TrayContext app)
    {
        Push(new SectionHeader(Loc.T("Neuigkeiten")), 0);

        var entries = WhatsNewDecider.Released(app.Changelog, AppVersion.Parse(app.Updates.CurrentVersion));
        if (entries.Count == 0)
        {
            var empty = new ConsoleBox();
            empty.Add(TextBlock.Body(Loc.T("Keine Neuigkeiten gefunden.")), 0);
            Push(empty);
            return;
        }

        for (var i = 0; i < entries.Count; i++)
            Push(EntryBox(entries[i], newest: i == 0));
    }

    private static ConsoleBox EntryBox(ChangelogEntry entry, bool newest)
    {
        var box = new ConsoleBox { Inset = 18, ContentHeaderHeight = 30 };
        box.PaintContent = (g, inner) => PaintHeader(g, inner, entry, newest);
        box.AccessibleName = $"{entry.Version} · {entry.Date}";
        box.Add(new ChangelogView(entry.Text(Loc.IsGerman)), 0);
        return box;
    }

    /// <summary>Kopf eines Eintrags: Versionskappe, Datum, beim neuesten ein Signalpunkt.</summary>
    private static void PaintHeader(Graphics g, Rectangle inner, ChangelogEntry entry, bool newest)
    {
        var version = entry.Version.ToString();
        var size = TextRenderer.MeasureText(g, version, Theme.Keycap);
        var cap = new RectangleF(inner.X, inner.Y, size.Width + 14, 24);
        using (var fill = new SolidBrush(Theme.Track))
        using (var path = Theme.Rounded(cap, 6f))
        using (var pen = new Pen(Theme.White(0.06)))
        {
            g.FillPath(fill, path);
            g.DrawPath(pen, path);
        }
        TextRenderer.DrawText(g, version, Theme.Keycap, Rectangle.Round(cap), Theme.Ink,
                              TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix);
        TextRenderer.DrawText(g, entry.Date, Theme.Small,
                              new Rectangle((int)cap.Right + 10, inner.Y, inner.Width / 2, 24),
                              Theme.InkFaint, TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix);
        if (newest)
        {
            using var dot = new SolidBrush(Theme.Live);
            g.FillEllipse(dot, inner.Right - 8, inner.Y + 9, 6, 6);
        }
    }
}

/// <summary>
/// Zeigt den Markdown eines Update-Log-Eintrags: Absätze, <c>- </c>-Listen mit
/// Punkt in der Signalfarbe und **fette** Stellen (Mac: ChangelogText). Bricht
/// wortweise um und meldet seine Höhe ans Stapel-Layout.
/// </summary>
internal sealed class ChangelogView : ThemedControl, IAutoHeight
{
    private static readonly Regex Tokens = new(@"\s+|[^\s]+", RegexOptions.Compiled);

    private readonly List<ChangelogMarkup.Block> blocks;
    private readonly Font regular;
    private readonly Font bold;
    private readonly Color color;
    private readonly Dictionary<(string, bool), int> widths = new();
    private int lineHeight;
    private int spaceRegular;
    private int spaceBold;

    private const TextFormatFlags Flags =
        TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine;

    public ChangelogView(string markdown, Font? font = null, Color? color = null)
    {
        blocks = ChangelogMarkup.Blocks(markdown);
        regular = font ?? Theme.Body;
        bold = new Font(regular, FontStyle.Bold);
        this.color = color ?? Theme.Gray(0.82);
        AccessibleRole = AccessibleRole.StaticText;
        AccessibleName = ChangelogMarkup.Plain(markdown);
    }

    private int ParagraphGap => Scaled(10);
    private int ItemGap => Scaled(4);
    private int ListIndent => Scaled(16);

    private void EnsureMetrics()
    {
        if (lineHeight > 0) return;
        lineHeight = MeasureText("Ag", regular, int.MaxValue, Flags).Height + Scaled(3);
        spaceRegular = Math.Max(1, Word("x x", false) - Word("xx", false));
        spaceBold = Math.Max(1, Word("x x", true) - Word("xx", true));
    }

    private int Word(string text, bool isBold)
    {
        if (widths.TryGetValue((text, isBold), out var w)) return w;
        w = MeasureText(text, isBold ? bold : regular, int.MaxValue, Flags).Width;
        widths[(text, isBold)] = w;
        return w;
    }

    protected override void OnDpiChangedAfterParent(EventArgs e)
    {
        base.OnDpiChangedAfterParent(e);
        widths.Clear();
        lineHeight = 0;
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        // Ab jetzt misst MeasureText im Gerätekontext dieses Fensters — neu messen.
        widths.Clear();
        lineHeight = 0;
    }

    public int PreferredHeightFor(int width) => Flow(Math.Max(Scaled(80), width), null);

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        Theme.Smooth(g);
        using (var bg = new SolidBrush(BackColor)) g.FillRectangle(bg, ClientRectangle);
        Flow(Width, g);
    }

    /// <summary>Setzt den Text (mit <paramref name="g"/>) oder misst nur die Höhe.</summary>
    private int Flow(int width, Graphics? g)
    {
        EnsureMetrics();
        var y = 0;
        for (var b = 0; b < blocks.Count; b++)
        {
            if (b > 0) y += ParagraphGap;
            var block = blocks[b];
            for (var l = 0; l < block.Lines.Count; l++)
            {
                if (l > 0) y += ItemGap;
                var indent = block.IsList ? ListIndent : 0;
                if (block.IsList && g != null)
                {
                    using var dot = new SolidBrush(Theme.LiveAlpha(0.85));
                    var d = Scaled(4f);
                    g.FillEllipse(dot, Scaled(4f), y + (lineHeight - Scaled(3)) / 2f - d / 2f, d, d);
                }
                y = FlowLine(block.Lines[l], indent, width, y, g);
            }
        }
        return y;
    }

    private int FlowLine(string line, int indent, int width, int y, Graphics? g)
    {
        var x = indent;
        var pendingSpace = false;
        foreach (var run in ChangelogMarkup.Inline(line))
        {
            foreach (Match token in Tokens.Matches(run.Text))
            {
                var text = token.Value;
                if (char.IsWhiteSpace(text[0]))
                {
                    pendingSpace = true;
                    continue;
                }
                var w = Word(text, run.Bold);
                var space = pendingSpace && x > indent ? (run.Bold ? spaceBold : spaceRegular) : 0;
                if (x + space + w > width && x > indent)
                {
                    y += lineHeight;
                    x = indent;
                    space = 0;
                }
                x += space;
                if (g != null)
                    TextRenderer.DrawText(g, text, run.Bold ? bold : regular, new Point(x, y),
                                          run.Bold ? Theme.Ink : color, Flags);
                x += w;
                pendingSpace = false;
            }
        }
        return y + lineHeight;
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) bold.Dispose();
        base.Dispose(disposing);
    }
}

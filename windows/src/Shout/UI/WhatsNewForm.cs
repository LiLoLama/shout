using Shout.Core;

namespace Shout.UI;

/// <summary>
/// Das Fenster „Neu in shout.“: je Eintrag eine Seite (neueste zuerst), oben ein
/// Kopf mit Version und Datum, darunter der Text auf einer Karte, unten
/// „Überspringen" und „Weiter"/„Fertig" (Mac: WhatsNewView.swift). Animationen
/// (<c>video:</c>) gibt es unter Windows nicht; der Text steht deshalb nicht nackt
/// im Fenster, sondern gegliedert auf einer Karte im Stil der App.
/// </summary>
internal sealed class WhatsNewForm : Form
{
    private readonly IReadOnlyList<ChangelogEntry> entries;
    private readonly Header header = new();
    private readonly ScrollHost host = new();
    private readonly ConsoleButton skip;
    private readonly ConsoleButton next;
    private readonly WheelForwarder wheel;
    private ConsoleBox? card;
    private int page;

    /// <summary>Erst nach einer Sekunde gilt Enter als „Weiter": Ein Enter, das noch
    /// dem Tippen vor dem Erscheinen gehört, soll das Fenster nicht gleich schließen.</summary>
    private bool enterArmed;
    private readonly System.Windows.Forms.Timer armTimer = new() { Interval = 1000 };

    private const int Pad = 28;

    public WhatsNewForm(IReadOnlyList<ChangelogEntry> entries)
    {
        this.entries = entries;

        Text = "shout.";
        Icon = AppIcons.Window;
        BackColor = Theme.Window;
        ForeColor = Theme.Ink;
        Font = Theme.Body;
        ClientSize = new Size(640, 560);
        MinimumSize = new Size(520, 440);
        StartPosition = FormStartPosition.CenterScreen;
        KeyPreview = true;

        skip = new ConsoleButton(Loc.T("Überspringen"));
        skip.Click2 += Close;
        next = new ConsoleButton(Loc.T("Weiter"), primary: true);
        next.Click2 += Advance;

        Controls.Add(header);
        Controls.Add(host);
        Controls.Add(skip);
        Controls.Add(next);

        wheel = new WheelForwarder(host);
        Application.AddMessageFilter(wheel);

        armTimer.Tick += (_, _) =>
        {
            armTimer.Stop();
            enterArmed = true;
        };
        armTimer.Start();

        ShowPage(0);
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        DarkTitleBar.Apply(Handle);
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        Application.RemoveMessageFilter(wheel);
        armTimer.Dispose();
        base.OnFormClosed(e);
    }

    private bool IsLast => page >= entries.Count - 1;

    private void Advance()
    {
        if (IsLast) Close();
        else ShowPage(page + 1);
    }

    private void ShowPage(int index)
    {
        page = Math.Clamp(index, 0, entries.Count - 1);
        var entry = entries[page];

        header.Title = Loc.F("Neu in shout. {0}", entry.Version);
        header.Date = entry.Date;
        header.Page = page;
        header.Pages = entries.Count;
        header.Invalidate();

        next.Text = IsLast ? Loc.T("Fertig") : Loc.T("Weiter");

        if (card != null)
        {
            host.Content.Controls.Remove(card);
            card.Dispose();
        }
        card = new ConsoleBox { Inset = 22 };
        card.Add(new ChangelogView(entry.Text(Loc.IsGerman), Theme.StepBody), 0);
        host.Content.Controls.Add(card);
        host.ScrollToTop();
        PerformLayout();
    }

    protected override void OnLayout(LayoutEventArgs e)
    {
        base.OnLayout(e);
        if (header == null || host == null || skip == null || next == null) return;

        var pad = Pad * DeviceDpi / 96;
        var width = ClientSize.Width - pad * 2;
        header.SetBounds(pad, pad, width, header.PreferredHeight);

        var footerY = ClientSize.Height - pad + 8 * DeviceDpi / 96 - next.Height;
        skip.Location = new Point(pad, footerY + (next.Height - skip.Height) / 2);
        next.Location = new Point(ClientSize.Width - pad - next.Width, footerY);

        var top = header.Bottom + 16 * DeviceDpi / 96;
        host.SetBounds(pad, top, width + 12 * DeviceDpi / 96, Math.Max(40, footerY - 16 * DeviceDpi / 96 - top));

        if (card != null)
        {
            card.Location = new Point(0, 0);
            card.Width = host.Content.Width;
            card.Height = card.PreferredHeightFor(card.Width);
            host.Content.Height = card.Height;
            card.PerformLayout();
        }
        host.PerformLayout();
        host.Invalidate();
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.KeyCode == Keys.Escape)
        {
            e.Handled = true;
            Close();
            return;
        }
        if (e.KeyCode == Keys.Enter && enterArmed && !skip.Focused)
        {
            e.Handled = true;
            Advance();
            return;
        }
        base.OnKeyDown(e);
    }

    /// <summary>Kopf: Funkeln in der Signalfarbe, Titel, Datum, bei mehreren Seiten
    /// die Seitenpunkte.</summary>
    private sealed class Header : ThemedControl
    {
        public string Title = "";
        public string Date = "";
        public int Page;
        public int Pages = 1;

        public int PreferredHeight => Scaled(56);

        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics;
            Theme.Smooth(g);
            using (var bg = new SolidBrush(Theme.Window)) g.FillRectangle(bg, ClientRectangle);

            var badge = Scaled(44);
            var circle = new RectangleF(0, (Height - badge) / 2f, badge, badge);
            using (var fill = new SolidBrush(Theme.LiveAlpha(0.16)))
                g.FillEllipse(fill, circle);
            Icons.Draw(g, Icons.Kind.Sparkle, circle, Theme.Live, Scaled(22f));

            var left = badge + Scaled(16);
            var dotsWidth = Pages > 1 ? Pages * Scaled(14) : 0;
            var textWidth = Math.Max(Scaled(60), Width - left - dotsWidth - Scaled(8));
            DrawText(g, Title, Theme.StepTitle, Theme.Gray(0.96),
                     new Rectangle(left, Scaled(4), textWidth, Scaled(30)),
                     TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
            DrawText(g, Date, Theme.Small, Theme.InkFaint,
                     new Rectangle(left, Scaled(34), textWidth, Scaled(20)),
                     TextFormatFlags.NoPrefix);

            if (Pages <= 1) return;
            for (var i = 0; i < Pages; i++)
            {
                var d = Scaled(7f);
                var x = Width - dotsWidth + i * Scaled(14) + Scaled(3);
                using var dot = new SolidBrush(i == Page ? Theme.Live : Theme.White(0.18));
                g.FillEllipse(dot, x, (Height - d) / 2f, d, d);
            }
        }
    }

    /// <summary>Mausrad scrollt den Text, egal über welchem Teil des Fensters.</summary>
    private sealed class WheelForwarder : IMessageFilter
    {
        private const int WmMouseWheel = 0x020A;
        private readonly ScrollHost host;

        public WheelForwarder(ScrollHost host) => this.host = host;

        public bool PreFilterMessage(ref Message m)
        {
            if (m.Msg != WmMouseWheel || host.IsDisposed || !host.Visible) return false;
            var form = host.FindForm();
            if (form == null || !form.ContainsFocus) return false;
            var delta = (short)((long)m.WParam >> 16);
            host.ScrollBy(-delta * 5 / 6);
            return true;
        }
    }
}

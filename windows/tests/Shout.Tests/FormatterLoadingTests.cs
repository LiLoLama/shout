using Shout.Core;
using Xunit;

namespace Shout.Tests;

/// <summary>
/// Laden bei Bedarf, Entladen im Leerlauf (Mac: Formatter.swift). Mit einer
/// Attrappe statt eines echten Modells: Geprüft wird das Verhalten des Routers.
///
/// <para>Wichtigster Fall: Nach dem Entladen muss die nächste Nutzung NACHLADEN. Auf
/// dem iPhone kam an dieser Stelle still der Rohtext zurück, weil nur
/// <c>IsReady</c> geprüft wurde.</para>
/// </summary>
public class FormatterLoadingTests
{
    private static readonly TimeSpan ShortIdle = TimeSpan.FromMilliseconds(80);

    /// <summary>Lang genug für die Aufbereitung (Mindestlänge 40 Zeichen).</summary>
    private const string Dictation = "Das ist ein Diktat, das lang genug ist, damit es aufbereitet wird.";

    private sealed class FakeEngine : ITextEngine
    {
        private volatile bool ready;
        public int Prepares;
        public int Unloads;
        public int Responds;
        /// <summary>Wie lange ein Aufruf „rechnet".</summary>
        public TimeSpan RespondDelay = TimeSpan.Zero;
        /// <summary>Wie lange das Laden dauert.</summary>
        public TimeSpan PrepareDelay = TimeSpan.Zero;
        /// <summary>Lief ein Aufruf, während das Modell entladen war?</summary>
        public bool RespondedWhileUnloaded;

        public bool IsReady => ready;
        public string DisplayName => "Attrappe";
        public int ChunkTargetLength => 1500;
        public int ChunkMinLength => 1000;
        public double CallTimeoutSeconds => 0;

        public async Task PrepareAsync(Action<double>? onProgress = null, CancellationToken cancel = default)
        {
            Interlocked.Increment(ref Prepares);
            if (PrepareDelay > TimeSpan.Zero) await Task.Delay(PrepareDelay, cancel);
            ready = true;
        }

        public Task WarmUpAsync(CancellationToken cancel = default) => Task.CompletedTask;

        public Task UnloadAsync()
        {
            Interlocked.Increment(ref Unloads);
            ready = false;
            return Task.CompletedTask;
        }

        public async Task<string> RespondAsync(string system, string user, float temperature,
                                               int maxTokens, CancellationToken cancel = default)
        {
            Interlocked.Increment(ref Responds);
            if (!ready) RespondedWhileUnloaded = true;
            if (RespondDelay > TimeSpan.Zero) await Task.Delay(RespondDelay, cancel);
            if (!ready) RespondedWhileUnloaded = true;
            // Gibt die Eingabe zurück: übersteht den Kürzungs-Schutz der Aufbereitung.
            return system.StartsWith("Du machst aus einem automatisch erstellten Transkript", StringComparison.Ordinal)
                ? "TITEL: Abschnitt\nPUNKTE:\n- Ein Punkt\nTEXT:\n" + user
                : user;
        }

        public void Dispose() { }
    }

    private static (LlmFormatter Formatter, FakeEngine Engine) Make(TimeSpan? idle = null, Func<bool>? canLoad = null)
    {
        var engine = new FakeEngine();
        return (new LlmFormatter(() => engine, canLoad, idle ?? ShortIdle), engine);
    }

    /// <summary>Wartet, bis die Bedingung gilt — höchstens zwei Sekunden.</summary>
    private static async Task<bool> Eventually(Func<bool> condition)
    {
        for (var i = 0; i < 200; i++)
        {
            if (condition()) return true;
            await Task.Delay(10);
        }
        return condition();
    }

    [Fact]
    public async Task ProtokollLaedtBeiBedarfUndEntlaedtNachLeerlauf()
    {
        var (formatter, engine) = Make();
        Assert.False(formatter.IsReady);

        var minutes = await formatter.MinutesAsync("Ein Satz über das Projekt. Noch ein Satz dazu.", null);

        Assert.NotNull(minutes);
        Assert.Equal(1, engine.Prepares);
        Assert.True(await Eventually(() => engine.Unloads == 1));
        Assert.False(formatter.IsReady);
    }

    [Fact]
    public async Task NachDemEntladenWirdNachgeladenStattRohtext()
    {
        var (formatter, engine) = Make();
        await formatter.LoadAsync();
        Assert.True(await Eventually(() => engine.Unloads == 1));

        // Der iPhone-Fehler: Hier kam still der Rohtext zurück.
        var profile = await formatter.DescribeVoiceAsync("Ich diktiere gern lange Sätze.");
        Assert.NotNull(profile);
        Assert.Equal(2, engine.Prepares);
        Assert.False(engine.RespondedWhileUnloaded);
    }

    [Fact]
    public async Task DiktatLaedtNachDemEntladenNach()
    {
        var (formatter, engine) = Make();
        await formatter.LoadAsync();
        Assert.True(await Eventually(() => engine.Unloads == 1));
        var respondsBefore = engine.Responds;

        var result = await formatter.FormatAsync(Dictation, null);

        Assert.Equal(Dictation, result);
        Assert.Equal(2, engine.Prepares);
        Assert.True(engine.Responds > respondsBefore);   // wirklich durchs Modell, nicht roh
        Assert.False(engine.RespondedWhileUnloaded);
    }

    [Fact]
    public async Task MitAufbereitungBleibtDasModellGeladen()
    {
        var (formatter, engine) = Make();
        formatter.SetKeepLoaded(true);
        await formatter.LoadAsync();
        await formatter.FormatAsync(Dictation, null);

        await Task.Delay(ShortIdle * 4);

        Assert.Equal(0, engine.Unloads);
        Assert.True(formatter.IsReady);
    }

    [Fact]
    public async Task AusschaltenStartetDenLeerlaufSofort()
    {
        var (formatter, engine) = Make();
        formatter.SetKeepLoaded(true);
        await formatter.LoadAsync();
        await Task.Delay(ShortIdle * 2);
        Assert.Equal(0, engine.Unloads);

        // Ohne weitere Nutzung: Das Umlegen allein reicht.
        formatter.SetKeepLoaded(false);

        Assert.True(await Eventually(() => engine.Unloads == 1));
    }

    [Fact]
    public async Task EinschaltenHaeltEinGeplantesEntladenAuf()
    {
        var (formatter, engine) = Make(TimeSpan.FromMilliseconds(250));
        await formatter.LoadAsync();   // Leerlauf läuft

        formatter.SetKeepLoaded(true);
        await Task.Delay(500);

        Assert.Equal(0, engine.Unloads);
        Assert.True(formatter.IsReady);
    }

    [Fact]
    public async Task KeinEntladenWaehrendEinAufrufLaeuft()
    {
        var (formatter, engine) = Make();
        engine.RespondDelay = ShortIdle * 4;

        var minutes = await formatter.MinutesAsync("Ein Satz über das Projekt. Noch ein Satz dazu.", null);

        Assert.NotNull(minutes);
        Assert.False(engine.RespondedWhileUnloaded);
        // Erst nach dem Aufruf darf der Leerlauf greifen.
        Assert.True(await Eventually(() => engine.Unloads == 1));
    }

    [Fact]
    public async Task DiktatWartetNichtAufEinLaufendesLaden()
    {
        var (formatter, engine) = Make();
        engine.PrepareDelay = TimeSpan.FromMilliseconds(400);
        formatter.SetKeepLoaded(true);
        var load = formatter.LoadAsync();
        Assert.True(await Eventually(() => formatter.IsLoading));

        var started = DateTime.UtcNow;
        var result = await formatter.FormatAsync(Dictation, null);

        Assert.Equal(Dictation, result);   // Rohtext, ohne zu warten
        Assert.True(DateTime.UtcNow - started < TimeSpan.FromMilliseconds(300));
        Assert.Equal(0, engine.Responds);
        await load;
    }

    [Fact]
    public async Task GleichzeitigeNutzungenLadenNurEinmal()
    {
        var (formatter, engine) = Make(TimeSpan.FromSeconds(30));
        engine.PrepareDelay = TimeSpan.FromMilliseconds(100);

        await Task.WhenAll(
            formatter.MinutesAsync("Ein Satz über das Projekt. Noch ein Satz dazu.", null),
            formatter.DescribeVoiceAsync("Probe eins."),
            formatter.DescribeVoiceAsync("Probe zwei."));

        Assert.Equal(1, engine.Prepares);
    }

    [Fact]
    public void VerfuegbarHeisstGeladenOderLadbar()
    {
        var loadable = false;
        var (formatter, _) = Make(canLoad: () => loadable);
        Assert.False(formatter.IsAvailable);
        loadable = true;
        Assert.True(formatter.IsAvailable);
    }

    [Fact]
    public async Task VerfuegbarAuchOhneLadbarkeitWennGeladen()
    {
        var (formatter, _) = Make(TimeSpan.FromSeconds(30), canLoad: () => false);
        await formatter.LoadAsync();
        Assert.True(formatter.IsAvailable);
    }

    [Fact]
    public async Task KurzesDiktatLaedtKeinModell()
    {
        var (formatter, engine) = Make();
        var result = await formatter.FormatAsync("  Kurz.  ", null);
        Assert.Equal("Kurz.", result);
        Assert.Equal(0, engine.Prepares);
    }
}

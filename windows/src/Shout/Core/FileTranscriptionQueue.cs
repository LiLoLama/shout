namespace Shout.Core;

/// <summary>
/// Ein Transkriptions-Auftrag: eine Datei, ihr Zustand und ihr Ergebnis
/// (Mac: FileTranscriptionQueue.swift).
///
/// <para>Ergebnisse leben nur zur Laufzeit. Gesichert wird ausschließlich, was der
/// Nutzer über den Sichern-Dialog selbst ablegt — und weder Verlauf noch Statistiken
/// werden angefasst: Die Statistik misst, wie schnell DU diktierst, eine Stunde
/// fremdes Audio würde diesen Wert bedeutungslos machen.</para>
/// </summary>
/// <summary>
/// Was mit EINEM Auftrag geschehen soll. Hängt am Auftrag statt an den
/// Einstellungen, weil die Schalter beim <b>Hinzufügen</b> gelten müssen: Wer
/// mitten in einer Warteschlange umschaltet, änderte sonst rückwirkend, was mit
/// bereits eingereihten Dateien passiert (Mac: FileJobOptions).
/// </summary>
public readonly record struct FileJobOptions(bool SpeechCommands, bool Minutes)
{
    public static FileJobOptions FromSettings()
    {
        var s = Settings.Shared;
        return new FileJobOptions(s.FileSpeechCommandsEnabled, s.FileMinutesEnabled);
    }
}

public sealed class FileTranscriptionJob
{
    public enum Phase
    {
        /// <summary>Liegt bereit, aber niemand hat gesagt, was damit geschehen soll.
        /// Nur zurückgeholte Mitschnitte landen hier — sie ungefragt erneut zu
        /// rechnen wäre bei einer Stunde Meeting teuer.</summary>
        Unprocessed,
        Queued, Transcribing, Minutes, Done, Failed, Cancelled
    }

    public Guid Id { get; } = Guid.NewGuid();
    public string Path { get; }
    public string Name => System.IO.Path.GetFileName(Path);

    public Phase State { get; set; } = Phase.Queued;

    /// <summary>Die beim Hinzufügen gültigen Schalter.</summary>
    public FileJobOptions Options { get; set; } = new(false, true);
    /// <summary>0…1 innerhalb der laufenden Phase.</summary>
    public double Progress { get; set; }
    public double Duration { get; set; }
    public string? FailureReason { get; set; }

    /// <summary>Rohsegmente mit Zeitmarken — Grundlage der .srt-Datei.</summary>
    public List<TranscriptSegment> Segments { get; set; } = new();
    /// <summary>Rohtranskript mit Zeitmarken je Absatz.</summary>
    public string RawText { get; set; } = "";
    /// <summary>Protokoll; leer, wenn keines erstellt wurde.</summary>
    public string MinutesText { get; set; } = "";

    /// <summary>Nachgereichtes Protokoll: Der Text steht schon, es fehlt nur die
    /// Aufbereitung. Die Datei wird dafür NICHT noch einmal transkribiert.</summary>
    public bool MinutesOnly { get; set; }

    public FileTranscriptionJob(string path) => Path = path;

    /// <summary>Ist gerade nichts zu tun? „Noch nicht verarbeitet" gehört dazu — der
    /// Auftrag wartet auf eine Entscheidung, nicht auf Rechenzeit.</summary>
    public bool IsFinished =>
        State is Phase.Unprocessed or Phase.Done or Phase.Failed or Phase.Cancelled;

    /// <summary>Kann noch ein Protokoll nachgereicht werden? Nur wenn der Text fertig
    /// ist und keins existiert.</summary>
    public bool CanAddMinutes => State == Phase.Done && MinutesText.Length == 0 && RawText.Length > 0;

    /// <summary>
    /// Eingang fürs Sprachmodell: <b>ohne</b> Zeitmarken — die kosten dort nur Kontext
    /// und tauchten sonst mitten im Protokoll wieder auf.
    /// </summary>
    public string MinutesInput =>
        Segments.Count > 0 ? TranscriptLayout.RawText(Segments, timestamps: false) : RawText;

    /// <summary>Was angezeigt und als .txt gesichert wird.</summary>
    public string DisplayText => MinutesText.Length > 0 ? MinutesText : RawText;

    public int WordCount => DisplayText.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Length;

    /// <summary>Bricht den Auftrag ab und verwirft das Teilergebnis. Ein halbes
    /// Transkript anzuzeigen wäre eine Falle: Es sieht aus wie ein fertiges.</summary>
    public void MarkCancelled()
    {
        Segments.Clear();
        RawText = "";
        MinutesText = "";
        State = Phase.Cancelled;
    }
}

/// <summary>
/// Arbeitet Datei-Aufträge nacheinander ab.
///
/// <para>Seriell und nicht parallel, weil ohnehin nur ein Whisper-Modell im Speicher
/// liegt: Zwei Aufträge gleichzeitig würden sich am Sperr-Semaphor des
/// <see cref="Transcriber"/> gegenseitig blockieren und nur die Fortschrittsanzeige
/// unehrlich machen.</para>
/// </summary>
public sealed class FileTranscriptionQueue
{
    private readonly Transcriber transcriber;
    private readonly LlmFormatter formatter;
    private readonly PersonalDictionary dictionary;

    private readonly List<FileTranscriptionJob> jobs = new();
    private readonly HashSet<Guid> cancelled = new();
    private readonly object gate = new();
    private Task? runner;

    /// <summary>Feuert bei jeder Zustandsänderung — die Seite zeichnet dann neu.
    /// Wird auf dem Threadpool ausgelöst; die Oberfläche muss selbst auf den
    /// UI-Thread wechseln (siehe FilesPage).</summary>
    public event Action? Changed;

    /// <summary>Lässt sich ein Textmodell nutzen (geladen oder bei Bedarf ladbar)?
    /// Ohne das gibt es kein Protokoll — die Oberfläche muss das WISSEN, sonst zeigt
    /// sie einen Knopf, der nichts tut.</summary>
    public bool FormatterAvailable => formatter.IsAvailable;

    public FileTranscriptionQueue(Transcriber transcriber, LlmFormatter formatter,
                                  PersonalDictionary dictionary)
    {
        this.transcriber = transcriber;
        this.formatter = formatter;
        this.dictionary = dictionary;
    }

    public IReadOnlyList<FileTranscriptionJob> Jobs
    {
        get { lock (gate) return jobs.ToArray(); }
    }

    public bool IsRunning
    {
        get { lock (gate) return runner is { IsCompleted: false }; }
    }

    public bool HasUnfinishedJobs
    {
        get { lock (gate) return jobs.Any(j => !j.IsFinished); }
    }

    /// <summary>Nimmt Dateien auf. <paramref name="start"/> = false legt sie nur ab —
    /// dann entscheidet der Nutzer später, was damit geschehen soll.</summary>
    public void Add(IEnumerable<string> paths, bool start = true)
    {
        // Die Schalter EINMAL hier lesen, nicht später beim Abarbeiten: Sonst
        // entscheidet der Zustand der Oberfläche in einer halben Stunde darüber,
        // was mit einer Datei geschieht, die man jetzt eingeworfen hat.
        var options = FileJobOptions.FromSettings();
        lock (gate)
        {
            foreach (var path in paths)
            {
                var job = new FileTranscriptionJob(path) { Options = options };
                if (!start) job.State = FileTranscriptionJob.Phase.Unprocessed;
                jobs.Add(job);
            }
        }
        Changed?.Invoke();
        if (start) StartIfNeeded();
    }

    /// <summary>
    /// Holt liegengebliebene Mitschnitte zurück in die Liste. Ohne das wäre eine
    /// Aufnahme nach einem Neustart der App unauffindbar.
    ///
    /// <para>Liegt neben der Aufnahme ein gesichertes Transkript, kommt der Auftrag
    /// fertig zurück statt als „noch nicht verarbeitet" — eine Stunde Besprechung
    /// noch einmal durchzurechnen, nur weil die App neu gestartet wurde, ist teuer
    /// und völlig unnötig.</para>
    /// </summary>
    public void Restore(IEnumerable<string> paths)
    {
        List<string> fresh;
        lock (gate)
        {
            var known = jobs.Select(j => j.Path).ToHashSet(StringComparer.OrdinalIgnoreCase);
            fresh = paths.Where(p => !known.Contains(p)).ToList();
        }
        if (fresh.Count == 0) return;

        var options = FileJobOptions.FromSettings();
        lock (gate)
        {
            foreach (var path in fresh)
            {
                var job = new FileTranscriptionJob(path)
                {
                    Options = options,
                    State = FileTranscriptionJob.Phase.Unprocessed,
                };
                if (TranscriptStore.Load(path) is { } stored && stored.RawText.Length > 0)
                {
                    job.RawText = stored.RawText;
                    job.MinutesText = stored.MinutesText;
                    job.Segments = stored.Segments;
                    job.Duration = stored.Duration;
                    job.State = FileTranscriptionJob.Phase.Done;
                }
                jobs.Add(job);
            }
        }
        Changed?.Invoke();
    }

    /// <summary>Startet einen wartenden Auftrag.</summary>
    public void Start(FileTranscriptionJob job)
    {
        if (job.State != FileTranscriptionJob.Phase.Unprocessed) return;
        job.State = FileTranscriptionJob.Phase.Queued;
        Changed?.Invoke();
        StartIfNeeded();
    }

    /// <summary>
    /// Reicht das Protokoll nach — aus dem vorhandenen Text, ohne die Datei noch
    /// einmal zu transkribieren. Wer die Aufbereitung ausgeschaltet hatte, müsste
    /// sonst eine Stunde neu rechnen lassen, obwohl der Text längst dasteht.
    /// </summary>
    public void AddMinutes(FileTranscriptionJob job)
    {
        if (!job.CanAddMinutes || !formatter.IsAvailable) return;
        job.Options = job.Options with { Minutes = true };
        job.MinutesOnly = true;
        job.State = FileTranscriptionJob.Phase.Minutes;
        job.Progress = 0;
        Changed?.Invoke();
        StartIfNeeded();
    }

    public void Cancel(FileTranscriptionJob job)
    {
        lock (gate)
        {
            cancelled.Add(job.Id);
            // Wartende Aufträge sofort abräumen; der laufende merkt es beim nächsten Block.
            if (job.State == FileTranscriptionJob.Phase.Queued) job.MarkCancelled();
        }
        Changed?.Invoke();
    }

    public void CancelAll()
    {
        foreach (var job in Jobs.Where(j => !j.IsFinished)) Cancel(job);
    }

    public void Remove(FileTranscriptionJob job)
    {
        Cancel(job);
        lock (gate) jobs.RemoveAll(j => j.Id == job.Id);
        // Eigene Mitschnitte gehören uns — sie tauchen nach einem Neustart sonst
        // wieder auf. Ausgewählte Dateien liegen beim Nutzer: Finger weg.
        if (MeetingRecorder.IsOwnRecording(job.Path))
        {
            try { File.Delete(job.Path); } catch { }
            TranscriptStore.Remove(job.Path);
        }
        Changed?.Invoke();
    }

    private void StartIfNeeded()
    {
        lock (gate)
        {
            if (runner is { IsCompleted: false }) return;
            runner = Task.Run(RunAsync);
        }
    }

    private async Task RunAsync()
    {
        while (true)
        {
            FileTranscriptionJob? job;
            lock (gate)
                job = jobs.FirstOrDefault(j => j.State == FileTranscriptionJob.Phase.Queued
                                               // Nachgereichtes Protokoll steht schon
                                               // auf „wird erstellt"; die Marke fällt
                                               // beim Abarbeiten, deshalb wird derselbe
                                               // Auftrag nicht zweimal gezogen.
                                               || j.MinutesOnly);
            if (job == null) return;
            await ProcessAsync(job);
        }
    }

    private bool IsCancelled(Guid id)
    {
        lock (gate) return cancelled.Contains(id);
    }

    private async Task ProcessAsync(FileTranscriptionJob job)
    {
        if (job.MinutesOnly) { await AddMinutesOnlyAsync(job); return; }
        if (IsCancelled(job.Id)) { job.MarkCancelled(); Changed?.Invoke(); return; }

        var useCommands = job.Options.SpeechCommands;
        var useMinutes = job.Options.Minutes;

        job.State = FileTranscriptionJob.Phase.Transcribing;
        job.Progress = 0;
        Changed?.Invoke();

        var collected = new List<TranscriptSegment>();
        using var decoder = new MediaDecoder();
        try
        {
            job.Duration = decoder.Open(job.Path);
            Changed?.Invoke();

            while (decoder.Next() is { } block)
            {
                if (IsCancelled(job.Id)) { job.MarkCancelled(); Changed?.Invoke(); return; }

                var raw = await transcriber.TranscribeSegmentsAsync(block.Samples);
                foreach (var segment in raw)
                {
                    var text = segment.Text.Trim();
                    if (text.Length == 0) continue;
                    // Sprachbefehle und Korrekturen PRO SEGMENT — sonst passt der Text
                    // der .srt nicht mehr zu dem, was im Fenster steht.
                    if (useCommands) text = SpeechCommands.Apply(text);
                    text = dictionary.ApplyCorrections(text);
                    if (text.Length == 0) continue;
                    collected.Add(new TranscriptSegment(text,
                                                        segment.Start + block.StartTime,
                                                        segment.End + block.StartTime));
                }

                job.Segments = new List<TranscriptSegment>(collected);
                job.RawText = TranscriptLayout.RawText(collected, timestamps: true);
                var processed = block.StartTime + (double)block.Samples.Length / MediaDecoder.SampleRate;
                job.Progress = job.Duration > 0 ? Math.Min(1, processed / job.Duration) : 0;
                Changed?.Invoke();
            }
        }
        catch (MediaDecoderException ex)
        {
            job.State = FileTranscriptionJob.Phase.Failed;
            job.FailureReason = ex.Message;
            Changed?.Invoke();
            return;
        }
        catch (Exception ex)
        {
            job.State = FileTranscriptionJob.Phase.Failed;
            job.FailureReason = ex.Message;
            Changed?.Invoke();
            return;
        }

        if (IsCancelled(job.Id)) { job.MarkCancelled(); Changed?.Invoke(); return; }

        if (job.RawText.Length == 0)
        {
            job.State = FileTranscriptionJob.Phase.Done;
            Changed?.Invoke();
            return;
        }

        if (useMinutes && formatter.IsAvailable)
        {
            await WriteMinutesAsync(job);
            if (IsCancelled(job.Id)) { job.MarkCancelled(); Changed?.Invoke(); return; }
        }

        job.State = FileTranscriptionJob.Phase.Done;
        SaveSidecar(job);
        Changed?.Invoke();
    }

    /// <summary>Sichert das Ergebnis neben der Aufnahme — nur für eigene Mitschnitte
    /// (die Prüfung steckt in <see cref="TranscriptStore.Save"/>).</summary>
    private static void SaveSidecar(FileTranscriptionJob job)
    {
        if (job.RawText.Length == 0) return;
        TranscriptStore.Save(new StoredTranscript
        {
            RawText = job.RawText,
            MinutesText = job.MinutesText,
            Segments = job.Segments,
            Duration = job.Duration,
        }, job.Path);
    }

    /// <summary>
    /// Der nachgereichte Weg: nur die Aufbereitung, der Text steht ja schon.
    /// </summary>
    private async Task AddMinutesOnlyAsync(FileTranscriptionJob job)
    {
        job.MinutesOnly = false;
        await WriteMinutesAsync(job);
        // Ein Abbruch verwirft hier NICHTS: Anders als beim ersten Durchlauf ist das
        // Transkript fertig und bleibt es — es fehlt dann nur das Protokoll. Die
        // Marke muss trotzdem weg, sonst liefe ein zweiter Anlauf sofort ins Leere.
        lock (gate) cancelled.Remove(job.Id);
        job.State = FileTranscriptionJob.Phase.Done;
        SaveSidecar(job);
        Changed?.Invoke();
    }

    /// <summary>Erstellt das Protokoll aus dem vorhandenen Text und trägt es ein.</summary>
    private async Task WriteMinutesAsync(FileTranscriptionJob job)
    {
        job.State = FileTranscriptionJob.Phase.Minutes;
        job.Progress = 0;
        Changed?.Invoke();

        var document = await formatter.MinutesAsync(job.MinutesInput, dictionary.TermHint, fraction =>
        {
            job.Progress = fraction;
            Changed?.Invoke();
        });
        if (IsCancelled(job.Id)) return;
        // Nur setzen, wenn wirklich ein Protokoll herauskam. Sonst stünden im
        // Fenster zwei identische Fassungen.
        if (document != null) job.MinutesText = document;
    }
}

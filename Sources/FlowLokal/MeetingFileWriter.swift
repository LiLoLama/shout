import AVFoundation
import Foundation

/// Schreibt einen Mitschnitt so, dass er einen Absturz übersteht.
///
/// `AVAudioFile` schreibt das Inhaltsverzeichnis einer m4a (`moov`) erst beim
/// Schließen. Endet der Prozess vorher — Absturz, `kill -9`, Stromausfall —, ist
/// die ganze Datei unlesbar, auch nach 40 Minuten Meeting. Deshalb hier
/// `AVAssetWriter` mit Filmfragmenten: Das Inhaltsverzeichnis steht gleich am
/// Anfang, danach folgt alle paar Sekunden ein in sich geschlossenes Fragment.
/// Bricht das Schreiben ab, lesen `AVAssetReader` (also der `MediaDecoder`) und
/// `AVAudioFile` die Datei bis zum letzten vollständigen Fragment. Beim normalen
/// Beenden fasst AVFoundation alles zu einer gewöhnlichen m4a zusammen.
///
/// Gegen Stromausfall reicht das allein nicht: Was nur im Zwischenspeicher des
/// Systems liegt, ist dann weg. Darum alle paar Sekunden ein `F_FULLFSYNC`.
///
/// Nicht threadsicher: Alle Aufrufe kommen von derselben seriellen Warteschlange.
final class MeetingFileWriter: @unchecked Sendable {

    /// Abstand der Fragmente in Aufnahmezeit — so viel geht bei einem Absturz
    /// höchstens verloren.
    static let fragmentSeconds: Double = 5
    /// Wie oft die Datei auf den Datenträger gezwungen wird.
    static let syncSeconds: Double = 10

    let url: URL
    /// Das Format, das `append` erwartet: Float32 mono in der Abtastrate der Datei.
    let format: AVAudioFormat

    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let formatDescription: CMAudioFormatDescription
    private let sampleRate: Double
    private var framesAppended: Int64 = 0
    private var framesAtLastSync: Int64 = 0

    init(url: URL, sampleRate: Double, bitRate: Int) throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate,
                                         channels: 1, interleaved: false) else {
            throw MeetingFileWriterError.setupFailed("Format")
        }
        var description: CMAudioFormatDescription?
        let status = CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault, asbd: format.streamDescription,
            layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &description)
        guard status == noErr, let description else {
            throw MeetingFileWriterError.setupFailed("Formatbeschreibung (\(status))")
        }

        let writer = try AVAssetWriter(outputURL: url, fileType: .m4a)
        writer.movieFragmentInterval = CMTime(seconds: Self.fragmentSeconds, preferredTimescale: 600)
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: bitRate,
        ])
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { throw MeetingFileWriterError.setupFailed("Tonspur") }
        writer.add(input)
        guard writer.startWriting() else {
            throw MeetingFileWriterError.setupFailed(writer.error?.localizedDescription ?? "Start")
        }
        writer.startSession(atSourceTime: .zero)

        self.url = url
        self.format = format
        self.writer = writer
        self.input = input
        self.formatDescription = description
        self.sampleRate = sampleRate
    }

    /// Hängt Samples an. Die Zeitstempel zählen nur geschriebene Frames — eine
    /// Pause hinterlässt also keine Lücke in der Datei.
    func append(_ buffer: AVAudioPCMBuffer) throws {
        guard buffer.frameLength > 0 else { return }
        guard writer.status == .writing else {
            throw MeetingFileWriterError.writeFailed(writer.error?.localizedDescription ?? "Status \(writer.status.rawValue)")
        }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(sampleRate)),
            presentationTimeStamp: CMTime(value: framesAppended, timescale: CMTimeScale(sampleRate)),
            decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        var status = CMSampleBufferCreate(
            allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false,
            makeDataReadyCallback: nil, refcon: nil, formatDescription: formatDescription,
            sampleCount: CMItemCount(buffer.frameLength), sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil,
            sampleBufferOut: &sample)
        guard status == noErr, let sample else {
            throw MeetingFileWriterError.writeFailed("Puffer (\(status))")
        }
        // Kopiert die Samples — der Puffer des Aufrufers darf danach weg.
        status = CMSampleBufferSetDataBufferFromAudioBufferList(
            sample, blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0,
            bufferList: buffer.audioBufferList)
        guard status == noErr else { throw MeetingFileWriterError.writeFailed("Daten (\(status))") }

        // Der Encoder kommt kurz nicht hinterher? Warten — wir sind auf der eigenen
        // Warteschlange, nicht auf dem Audio-Thread. Nur nicht ewig.
        var waited = 0
        while !input.isReadyForMoreMediaData, writer.status == .writing, waited < 2_000 {
            usleep(1_000)
            waited += 1
        }
        guard input.isReadyForMoreMediaData else {
            throw MeetingFileWriterError.writeFailed("Encoder nimmt nichts an")
        }
        guard input.append(sample) else {
            throw MeetingFileWriterError.writeFailed(writer.error?.localizedDescription ?? "append")
        }
        framesAppended += Int64(buffer.frameLength)

        if Double(framesAppended - framesAtLastSync) >= Self.syncSeconds * sampleRate {
            framesAtLastSync = framesAppended
            syncToDisk()
        }
    }

    /// Schließt die Datei ab. Blockiert, bis AVFoundation fertig ist — höchstens
    /// ein paar Sekunden. Scheitert das, bleibt die fragmentierte Datei lesbar.
    func finish() {
        guard writer.status == .writing else { return }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        if done.wait(timeout: .now() + 10) == .timedOut {
            NSLog("shout: Mitschnitt wurde nicht rechtzeitig abgeschlossen — die Datei bleibt bis zum letzten Fragment lesbar")
        } else if writer.status != .completed {
            NSLog("shout: Mitschnitt konnte nicht abgeschlossen werden: \(writer.error?.localizedDescription ?? "unbekannt")")
        }
        syncToDisk()
    }

    /// Bricht ab, ohne abzuschließen. Die Datei löscht der Aufrufer.
    func cancel() {
        guard writer.status == .writing else { return }
        writer.cancelWriting()
    }

    /// Zwingt das bisher Geschriebene auf den Datenträger. Eigener Dateideskriptor:
    /// `fsync` wirkt auf die Datei, nicht auf den Deskriptor, über den geschrieben wurde.
    private func syncToDisk() {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { return }
        defer { close(fd) }
        // F_FULLFSYNC leert auch den Puffer des Laufwerks; geht das nicht, wenigstens fsync.
        if fcntl(fd, F_FULLFSYNC) != 0 { fsync(fd) }
    }
}

enum MeetingFileWriterError: LocalizedError {
    case setupFailed(String)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .setupFailed(let detail): return "Die Aufnahmedatei konnte nicht angelegt werden: \(detail)"
        case .writeFailed(let detail): return "Die Aufnahme konnte nicht geschrieben werden: \(detail)"
        }
    }
}

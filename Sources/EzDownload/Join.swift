import AVFoundation

/// Runs media work on a thread of its own. Reading samples blocks while AVFoundation waits for one of Swift's
/// shared threads, so several joins on those threads could wait for each other forever.
@globalActor actor MediaWork {
    static let shared = MediaWork()
    private let queue = DispatchSerialQueue(label: "EzDownload.media", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
}

/// Puts one video track and one sound track into a single MP4, or the sound alone into an M4A, without re-encoding.
/// AVAssetExportSession is simpler but fails on YouTube's fragmented files.
@MediaWork func join(video: URL?, sound: URL, to output: URL) async throws {
    do {
        let writer = try AVAssetWriter(outputURL: output, fileType: video == nil ? .m4a : .mp4)
        var tracks = [try await openTrack(in: sound, type: .audio, for: writer)]
        if let video { tracks.insert(try await openTrack(in: video, type: .video, for: writer), at: 0) }
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        // One loop for both tracks: if the writer fails (full disk), neither track can wait on the other forever.
        while !tracks.isEmpty {
            try Task.checkCancellation()
            guard writer.status == .writing else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            var moved = false
            for (index, track) in tracks.enumerated().reversed() where track.input.isReadyForMoreMediaData {
                moved = true
                if let sample = track.source.copyNextSampleBuffer() {
                    if sample.numSamples > 0 { track.input.append(sample) }
                } else {
                    guard track.reader.status == .completed else { throw track.reader.error ?? CocoaError(.fileReadUnknown) }
                    track.input.markAsFinished()
                    tracks.remove(at: index)
                }
            }
            if !moved { try await Task.sleep(for: .milliseconds(2)) }
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    } catch {
        try? FileManager.default.removeItem(at: output)
        throw error
    }
}

private struct OpenTrack {
    let reader: AVAssetReader, source: AVAssetReaderTrackOutput, input: AVAssetWriterInput
}

@MediaWork private func openTrack(in file: URL, type: AVMediaType, for writer: AVAssetWriter) async throws -> OpenTrack {
    let asset = AVURLAsset(url: file)
    guard let track = try await asset.loadTracks(withMediaType: type).first else { throw CocoaError(.fileReadCorruptFile) }
    let format = try await track.load(.formatDescriptions).first
    let reader = try AVAssetReader(asset: asset)
    let source = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    source.alwaysCopiesSampleData = false
    reader.add(source)
    let input = AVAssetWriterInput(mediaType: type, outputSettings: nil, sourceFormatHint: format)
    writer.add(input)
    guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
    return OpenTrack(reader: reader, source: source, input: input)
}

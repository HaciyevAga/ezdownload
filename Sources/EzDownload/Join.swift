import AVFoundation
import VideoToolbox

/// Runs media work on a thread of its own. Reading samples blocks while AVFoundation waits for one of Swift's
/// shared threads, so several joins on those threads could wait for each other forever.
@globalActor actor MediaWork {
    static let shared = MediaWork()
    private let queue = DispatchSerialQueue(label: "EzDownload.media", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
}

/// Puts one video track and one sound track into a single MP4, or either alone into an MP4 or M4A, without re-encoding.
/// AVAssetExportSession is simpler but fails on YouTube's fragmented files.
@MediaWork func join(video: URL?, sound: URL?, to output: URL) async throws {
    do {
        let writer = try AVAssetWriter(outputURL: output, fileType: video == nil ? .m4a : .mp4)
        var tracks: [OpenTrack] = []
        if let video { tracks.append(try await openTrack(in: video, type: .video, for: writer)) }
        if let sound { tracks.append(try await openTrack(in: sound, type: .audio, for: writer)) }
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

/// Some sites only offer a stream. yt-dlp saves one as a transport stream named .mp4, which macOS can't open.
/// Under its real name macOS can, and the tracks move into a real MP4. Other files are returned as they are.
func unpackStream(_ file: URL) async throws -> URL {
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    // A transport stream is made of 188-byte packets that each start with the same byte.
    guard let start = try handle.read(upToCount: 189), start.count == 189, start.first == 0x47, start.last == 0x47 else { return file }
    let name = file.deletingPathExtension(), stream = name.appendingPathExtension("ts"), output = name.appendingPathExtension("mp4")
    if stream != file { try FileManager.default.moveItem(at: file, to: stream) }
    defer { try? FileManager.default.removeItem(at: stream) }
    let isSilent = try await AVURLAsset(url: stream).loadTracks(withMediaType: .audio).isEmpty
    try await join(video: stream, sound: isSilent ? nil : stream, to: output)
    return output
}

/// Facebook's HD files are sometimes VP9. macOS can decode that, but only in apps that ask for it, so Finder and
/// QuickTime refuse the file. Such a video is encoded again as H.264. Other files are returned as they are.
func makePlayable(_ file: URL) async throws -> URL {
    // The codec is checked, not isPlayable: that turns true for VP9 in this app once the decoder is on.
    let asset = AVURLAsset(url: file), track = try? await asset.loadTracks(withMediaType: .video).first
    guard let codec = try? await track?.load(.formatDescriptions).first?.mediaSubType, codec.rawValue == kCMVideoCodecType_VP9 else { return file }
    VTRegisterSupplementalVideoDecoderIfAvailable(kCMVideoCodecType_VP9)
    let output = file.deletingPathExtension().appendingPathExtension("h264.mp4")
    guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { throw CocoaError(.fileReadUnknown) }
    try await export.export(to: output, as: .mp4)
    return output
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
    guard writer.canAdd(input) else { throw CocoaError(.fileReadUnknown) }  // adding it anyway would crash the app
    writer.add(input)
    guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
    return OpenTrack(reader: reader, source: source, input: input)
}

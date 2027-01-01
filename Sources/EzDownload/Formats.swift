import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// What a download is saved as. MP4 and MP3 are always offered; the rest can be turned on in Settings.
enum Format: String, CaseIterable, Sendable {
    case mp4, mp3, m4a, wav, gif

    static let extras: [Format] = [.m4a, .wav, .gif]

    var name: String { rawValue.uppercased() }
    var isSound: Bool { self == .mp3 || self == .m4a || self == .wav }

    /// Shown in Settings.
    var detail: String {
        switch self {
        case .mp4: "MP4: video"
        case .mp3: "MP3: sound"
        case .m4a: "M4A: sound, original quality"
        case .wav: "WAV: sound for editing, large files"
        case .gif: "GIF: first 15 seconds, no sound"
        }
    }

    /// `added` is how Settings remembers the extra formats: "gif,m4a".
    static func shown(added: String) -> [Format] {
        let names = added.split(separator: ",")
        return allCases.filter { !extras.contains($0) || names.contains($0.rawValue[...]) }
    }

    static func setting(_ format: Format, on: Bool, in added: String) -> String {
        extras.filter { $0 == format ? on : shown(added: added).contains($0) }.map(\.rawValue).joined(separator: ",")
    }
}

/// Makes the chosen format from a finished download, next to it. The note says what the user should know about the result.
func convert(_ file: URL, to format: Format, lame: URL, gifSeconds: Double = 15) async throws -> (url: URL, note: String?) {
    func output(_ format: Format) -> URL { file.deletingPathExtension().appendingPathExtension("new.\(format.rawValue)") }

    var file = try await unpackStream(file)
    if !format.isSound { file = try await makePlayable(file) }
    if format == .mp4 || format == .mp3 && file.pathExtension == "mp3" { return (file, nil) }
    if format == .gif {
        let isCut = try await makeGIF(from: file, to: output(.gif), seconds: gifSeconds)
        return (output(.gif), isCut ? "GIF of the first \(Int(gifSeconds)) seconds." : nil)
    }

    guard try await !AVURLAsset(url: file).loadTracks(withMediaType: .audio).isEmpty else { throw DownloadError.noSound }
    // Only the sound of an MP4 or M4A fits into an M4A as it is. Sound sites also give MP3, which has to be encoded again.
    var source = file
    if ["mp4", "m4a", "mov"].contains(file.pathExtension) {
        source = output(.m4a)
        try await join(video: nil, sound: file, to: source)
    } else if format == .m4a {
        try await runOrThrow(URL(filePath: "/usr/bin/afconvert"), ["-f", "m4af", "-d", "aac", file.path, output(.m4a).path])
    }
    if format == .m4a { return (output(.m4a), nil) }

    // macOS can read MP3 but not write it, so LAME does that, and LAME needs a WAV.
    // ponytail: the WAV takes 10 MB a minute until the MP3 is done; pipe the sound into LAME if that ever matters.
    try await runOrThrow(URL(filePath: "/usr/bin/afconvert"), ["-f", "WAVE", "-d", "LEI16", source.path, output(.wav).path])
    if format == .wav { return (output(.wav), nil) }
    try await runOrThrow(lame, ["--quiet", "-V", "2", output(.wav).path, output(.mp3).path])
    return (output(.mp3), nil)
}

private func runOrThrow(_ program: URL, _ arguments: [String]) async throws {
    guard try await run(program, arguments).status == 0 else { throw CocoaError(.fileWriteUnknown) }
}

/// Returns true when the video was longer than the GIF.
/// ponytail: always the start of the video, because GIFs grow by about half a megabyte a second. Another part needs trimming.
@MediaWork private func makeGIF(from video: URL, to output: URL, seconds: Double) async throws -> Bool {
    let asset = AVURLAsset(url: video), length = try await asset.load(.duration).seconds
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 480, height: 480)
    generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 25)
    generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 25)

    let step = 0.08  // GIF counts time in hundredths of a second
    let times = stride(from: 0, to: min(length, seconds), by: step).map { CMTime(seconds: $0, preferredTimescale: 600) }
    // YouTube's files claim twice their real length, so one more picture is asked for: only a longer video has it.
    let end = CMTime(seconds: seconds, preferredTimescale: 600)
    var frames: [CGImage] = [], isCut = false
    for await frame in generator.images(for: times + [end]) {
        try Task.checkCancellation()
        guard let image = try? frame.image else { continue }
        if frame.requestedTime == end { isCut = true } else { frames.append(image) }
    }
    guard !frames.isEmpty, let gif = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString, frames.count, nil)
    else { throw CocoaError(.fileReadCorruptFile) }
    CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    for frame in frames {
        CGImageDestinationAddImage(gif, frame, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: step]] as CFDictionary)
    }
    guard CGImageDestinationFinalize(gif) else { throw CocoaError(.fileWriteUnknown) }
    return isCut
}

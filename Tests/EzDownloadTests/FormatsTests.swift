import AVFoundation
import Foundation
import ImageIO
import Testing
@testable import EzDownload

/// Made by scripts/build-app.sh. The MP3 tests are skipped until it has run once.
let lame = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../build/lame").standardizedFileURL
let hasLame = FileManager.default.isExecutableFile(atPath: lame.path)

/// A file with picture and sound, like the ones TikTok, Instagram and Twitter give.
func wholeVideo(in folder: URL) async throws -> URL {
    let file = folder.appending(path: "1.mp4")
    try await join(video: fixtures.appending(path: "video.mp4"), sound: fixtures.appending(path: "sound.m4a"), to: file)
    return file
}

@Suite struct FormatListTests {
    @Test(arguments: [
        ("", [Format.mp4, .mp3]),
        ("gif", [.mp4, .mp3, .gif]),
        ("gif,m4a", [.mp4, .mp3, .m4a, .gif]),
        ("nonsense", [.mp4, .mp3]),
    ])
    func mp4AndMp3AreAlwaysShownAndTheRestWhenTurnedOn(added: String, expected: [Format]) {
        #expect(Format.shown(added: added) == expected)
    }

    @Test func turningAFormatOnAndOff() {
        let on = Format.setting(.gif, on: true, in: "wav")
        #expect(Format.shown(added: on) == [.mp4, .mp3, .wav, .gif])
        #expect(Format.setting(.gif, on: true, in: on) == on)
        #expect(Format.shown(added: Format.setting(.wav, on: false, in: on)) == [.mp4, .mp3, .gif])
    }
}

@Suite struct ConvertTests {
    private func sound(_ file: URL) async throws -> (format: AudioFormatID, seconds: Double) {
        let asset = AVURLAsset(url: file)
        #expect(try await asset.loadTracks(withMediaType: .video).isEmpty)
        let track = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        let format = try #require(try await track.load(.formatDescriptions).first?.audioStreamBasicDescription?.mFormatID)
        return (format, try await asset.load(.duration).seconds)
    }

    @Test(arguments: [(Format.m4a, kAudioFormatMPEG4AAC), (.wav, kAudioFormatLinearPCM)])
    func takesTheSoundOutOfAVideo(format: Format, kind: AudioFormatID) async throws {
        let result = try await convert(try await wholeVideo(in: try temporaryFolder()), to: format, lame: lame)
        #expect(result.url.pathExtension == format.rawValue)
        let sound = try await sound(result.url)
        #expect(sound.format == kind)
        #expect((0.9...1.2).contains(sound.seconds))
    }

    @Test(.enabled(if: hasLame)) func makesARealMP3() async throws {
        let result = try await convert(try await wholeVideo(in: try temporaryFolder()), to: .mp3, lame: lame)
        #expect(result.url.pathExtension == "mp3")
        let sound = try await sound(result.url)
        #expect(sound.format == kAudioFormatMPEGLayer3)
        #expect((0.9...1.2).contains(sound.seconds))
    }

    /// YouTube gives a sound-only .m4a, so the input and output have the same extension.
    @Test func aSoundFileCanStayM4A() async throws {
        let file = try temporaryFolder().appending(path: "1.m4a")
        try FileManager.default.copyItem(at: fixtures.appending(path: "sound.m4a"), to: file)
        #expect(try await sound(try await convert(file, to: .m4a, lame: lame).url).format == kAudioFormatMPEG4AAC)
    }

    @Test(arguments: [Format.mp3, .m4a, .wav]) func aSilentVideoHasNoSoundToSave(format: Format) async throws {
        await #expect(throws: DownloadError.noSound) {
            try await convert(fixtures.appending(path: "video.mp4"), to: format, lame: lame)
        }
    }

    @Test(.enabled(if: hasLame)) func aFailingEncoderIsAnError() async throws {
        let file = try await wholeVideo(in: try temporaryFolder())
        await #expect(throws: (any Error).self) { try await convert(file, to: .mp3, lame: URL(filePath: "/usr/bin/false")) }
    }

    private func silentVideo() throws -> URL {
        let file = try temporaryFolder().appending(path: "1.mp4")
        try FileManager.default.copyItem(at: fixtures.appending(path: "video.mp4"), to: file)
        return file
    }

    @Test func gifMovesAndRepeats() async throws {
        let result = try await convert(try silentVideo(), to: .gif, lame: lame)
        #expect(result.url.pathExtension == "gif")
        #expect(result.note == nil)
        let gif = try #require(CGImageSourceCreateWithURL(result.url as CFURL, nil))
        #expect(CGImageSourceGetCount(gif) == 15)  // 1.13 seconds, 0.08 each
        let frame = try #require(CGImageSourceCopyPropertiesAtIndex(gif, 0, nil) as? [CFString: Any])
        #expect((frame[kCGImagePropertyGIFDictionary] as? [CFString: Any])?[kCGImagePropertyGIFDelayTime] as? Double == 0.08)
        let whole = try #require(CGImageSourceCopyProperties(gif, nil) as? [CFString: Any])
        #expect((whole[kCGImagePropertyGIFDictionary] as? [CFString: Any])?[kCGImagePropertyGIFLoopCount] as? Int == 0)
    }

    @Test func aLongVideoIsCutAndTheNoteSaysSo() async throws {
        let result = try await convert(try silentVideo(), to: .gif, lame: lame, gifSeconds: 0.4)
        let gif = try #require(CGImageSourceCreateWithURL(result.url as CFURL, nil))
        #expect(CGImageSourceGetCount(gif) == 5)
        #expect(result.note != nil)
    }
}

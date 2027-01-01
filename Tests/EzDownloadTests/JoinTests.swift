import AVFoundation
import Testing
@testable import EzDownload

let fixtures = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!

func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "ezdownload-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

@Suite struct JoinTests {
    @Test func joinedFileHasBoth() async throws {
        let output = try temporaryFolder().appending(path: "out.mp4")
        try await join(video: fixtures.appending(path: "video.mp4"), sound: fixtures.appending(path: "sound.m4a"), to: output)

        let asset = AVURLAsset(url: output)
        #expect(try await asset.loadTracks(withMediaType: .video).count == 1)
        #expect(try await asset.loadTracks(withMediaType: .audio).count == 1)
        #expect((0.9...1.2).contains(try await asset.load(.duration).seconds))
    }

    @Test func brokenInputThrowsAndLeavesNothing() async throws {
        let folder = try temporaryFolder()
        let broken = folder.appending(path: "broken.mp4"), output = folder.appending(path: "out.mp4")
        try Data("not a video".utf8).write(to: broken)
        await #expect(throws: (any Error).self) {
            try await join(video: broken, sound: fixtures.appending(path: "sound.m4a"), to: output)
        }
        #expect(!FileManager.default.fileExists(atPath: output.path))
    }
}

import AVFoundation
import Foundation
import Synchronization
import Testing
@testable import EzDownload

/// Stands in for yt-dlp: no network, and each test decides what a download does.
private final class FakeEngine: Downloading {
    typealias Work = @Sendable (_ link: VideoLink, _ options: Options, _ folder: URL, _ call: Int) async throws -> [SavedFile]
    private struct Log { var installed: String?, calls: [Options] = [], checks = 0, running = 0, mostRunning = 0, folders: [URL] = [] }
    private let log: Mutex<Log>, newest: String, offline: Bool, work: Work

    init(installed: String? = "2026.01.01", newest: String = "2026.01.01", offline: Bool = false, work: @escaping Work) {
        (self.newest, self.offline, self.work) = (newest, offline, work)
        log = Mutex(Log(installed: installed))
    }

    var installedVersion: String? { log.withLock { $0.installed } }
    var calls: [Options] { log.withLock { $0.calls } }
    var checks: Int { log.withLock { $0.checks } }
    var mostRunning: Int { log.withLock { $0.mostRunning } }
    var folders: [URL] { log.withLock { $0.folders } }

    func latest() async throws -> Release {
        log.withLock { $0.checks += 1 }
        if offline { throw URLError(.notConnectedToInternet) }
        return Release(version: newest, url: URL(filePath: "/"), sha256: "")
    }

    func install(_ release: Release, progress: @escaping @Sendable (Double) -> Void) async throws {
        log.withLock { $0.installed = release.version }
    }

    func download(_ link: VideoLink, options: Options, into folder: URL, onLine: @escaping @Sendable (OutputLine) -> Void) async throws -> [SavedFile] {
        let call = log.withLock { log in
            log.calls.append(options); log.folders.append(folder); log.running += 1
            log.mostRunning = max(log.mostRunning, log.running)
            return log.calls.count
        }
        defer { log.withLock { $0.running -= 1 } }
        return try await work(link, options, folder, call)
    }
}

/// Settings that never reach the disk, so tests leave no preference files behind.
private final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
}

private func copy(_ fixture: String, into folder: URL, hasVideo: Bool = true) throws -> SavedFile {
    let file = folder.appending(path: fixture)
    try FileManager.default.copyItem(at: fixtures.appending(path: fixture), to: file)
    return SavedFile(url: file, title: "Cat", id: "1", hasVideo: hasVideo)
}

private let first = "https://x.com/a/status/1", second = "https://x.com/a/status/2"

@MainActor @Suite(.timeLimit(.minutes(1))) struct DownloadsTests {
    private let defaults = MemoryDefaults()
    private let target: URL

    init() throws { target = try temporaryFolder() }

    private func make(_ engine: FakeEngine) throws -> Downloads {
        Downloads(engine: engine, defaults: defaults, downloadsFolder: target, workFolder: try temporaryFolder(), lame: lame)
    }

    private func settle(_ downloads: Downloads) async throws {
        while downloads.isBusy { try await Task.sleep(for: .milliseconds(5)) }
    }

    private func savedNames() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: target.path).sorted() }

    @Test func runsOneAfterTheOther() async throws {
        let engine = FakeEngine { _, _, folder, _ in
            try await Task.sleep(for: .milliseconds(30))
            return [try copy("video.mp4", into: folder)]
        }
        let downloads = try make(engine)
        #expect(downloads.add(first) == nil)
        #expect(downloads.add(second) == nil)
        try await settle(downloads)
        #expect(engine.mostRunning == 1)
        #expect(try savedNames() == ["Cat 2.mp4", "Cat.mp4"])
        #expect(engine.folders.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func sameLinkTwiceIsOneDownload() async throws {
        let downloads = try make(FakeEngine { _, _, folder, _ in [try copy("video.mp4", into: folder)] })
        #expect(downloads.add(first) == nil)
        #expect(downloads.add(first) != nil)
        #expect(downloads.items.count == 1)
        try await settle(downloads)
    }

    @Test(arguments: ["", "hello", "https://x.com/name"])
    func explainsUnusableText(text: String) throws {
        let downloads = try make(FakeEngine { _, _, _, _ in [] })
        #expect(downloads.add(text) != nil)
        #expect(downloads.items.isEmpty)
    }

    @Test func cancelRemovesTheRowAndItsFilesAndStartsTheNext() async throws {
        let engine = FakeEngine { link, _, folder, _ in
            let file = try copy("video.mp4", into: folder)
            if link.url.absoluteString == first { try await Task.sleep(for: .seconds(30)) }
            return [file]
        }
        let downloads = try make(engine)
        _ = downloads.add(first)
        _ = downloads.add(second)
        while engine.calls.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        downloads.cancel(downloads.items[0].id)
        #expect(downloads.items.count == 1)
        try await settle(downloads)
        #expect(downloads.items.map(\.link.url.absoluteString) == [second])
        #expect(try savedNames() == ["Cat.mp4"])
        #expect(engine.folders.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func videoAndSoundBecomeOneFile() async throws {
        let downloads = try make(FakeEngine { _, _, folder, _ in
            [try copy("video.mp4", into: folder), try copy("sound.m4a", into: folder, hasVideo: false)]
        })
        _ = downloads.add("https://youtu.be/abc")
        try await settle(downloads)
        #expect(try savedNames() == ["Cat.mp4"])
        #expect(try await AVURLAsset(url: target.appending(path: "Cat.mp4")).loadTracks(withMediaType: .audio).count == 1)
    }

    @Test func soundCanComeFromAFileThatAlsoHasPicture() async throws {
        let downloads = try make(FakeEngine { _, _, folder, _ in
            let video = try copy("video.mp4", into: folder), whole = folder.appending(path: "2.mp4")
            try await join(video: video.url, sound: fixtures.appending(path: "sound.m4a"), to: whole)
            return [video, SavedFile(url: whole, title: "Cat", id: "1", hasVideo: true)]
        })
        _ = downloads.add("https://youtu.be/abc")
        try await settle(downloads)
        #expect(try savedNames() == ["Cat.mp4"])
        #expect(try await AVURLAsset(url: target.appending(path: "Cat.mp4")).loadTracks(withMediaType: .audio).count == 1)
    }

    @Test(arguments: [Format.m4a, .wav, .gif]) func savesTheChosenFormatOnly(format: Format) async throws {
        let engine = FakeEngine { _, _, folder, _ in
            [SavedFile(url: try await wholeVideo(in: folder), title: "Cat", id: "1", hasVideo: true)]
        }
        let downloads = try make(engine)
        #expect(downloads.add(first, as: format) == nil)
        try await settle(downloads)
        #expect(engine.calls.map(\.format) == [format])
        #expect(try savedNames() == ["Cat.\(format.rawValue)"])
    }

    @Test func sameLinkInAnotherFormatIsAnotherDownload() async throws {
        let downloads = try make(FakeEngine { _, _, folder, _ in
            [SavedFile(url: try await wholeVideo(in: folder), title: "Cat", id: "1", hasVideo: true)]
        })
        #expect(downloads.add(first) == nil)
        #expect(downloads.add(first, as: .m4a) == nil)
        #expect(downloads.add(first, as: .m4a) != nil)
        try await settle(downloads)
        #expect(try savedNames() == ["Cat.m4a", "Cat.mp4"])
    }

    @Test func silentVideosAreSkippedWhenSavingSound() async throws {
        let downloads = try make(FakeEngine { link, _, folder, _ in
            let silent = try copy("video.mp4", into: folder)
            if link.url.absoluteString == first { return [silent] }
            return [silent, SavedFile(url: try await wholeVideo(in: folder), title: "Cat", id: "2", hasVideo: true)]
        })
        _ = downloads.add(first, as: .m4a)
        _ = downloads.add(second, as: .m4a)
        try await settle(downloads)
        #expect(downloads.items.map(\.state) == [.failed(.noSound), .done([target.appending(path: "Cat.m4a")], note: nil)])
        #expect(try savedNames() == ["Cat.m4a"])
    }

    @Test func twoVideosInOnePostStaySeparate() async throws {
        let downloads = try make(FakeEngine { _, _, folder, _ in
            let video = try copy("video.mp4", into: folder), other = folder.appending(path: "2.mp4")
            try FileManager.default.copyItem(at: video.url, to: other)
            return [video, SavedFile(url: other, title: "Cat", id: "2", hasVideo: true)]
        })
        _ = downloads.add(first)
        try await settle(downloads)
        #expect(try savedNames() == ["Cat 2.mp4", "Cat.mp4"])
    }

    @Test func runningDownloadIsListedFirst() async throws {
        let engine = FakeEngine { _, _, folder, call in
            if call == 3 { try await Task.sleep(for: .seconds(30)) }
            return [try copy("video.mp4", into: folder)]
        }
        let downloads = try make(engine)
        for number in 1...5 { _ = downloads.add("https://x.com/a/status/\(number)") }
        while engine.calls.count < 3 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(downloads.listed.map(\.link.url.lastPathComponent) == ["3", "4", "5", "2", "1"])
        downloads.stopAll()
    }

    private func hasSound(_ name: String) async throws -> Bool {
        try await !AVURLAsset(url: target.appending(path: name)).loadTracks(withMediaType: .audio).isEmpty
    }

    @Test(arguments: ["https://youtu.be/abc", "https://www.reddit.com/r/a/comments/abc/", "https://www.bilibili.com/video/BV1"])
    func pictureAndSoundAreJoined(text: String) async throws {
        let downloads = try make(FakeEngine { _, _, folder, _ in
            [try copy("video.mp4", into: folder), try copy("sound.m4a", into: folder, hasVideo: false)]
        })
        _ = downloads.add(text)
        try await settle(downloads)
        #expect(try savedNames() == ["Cat.mp4"])
        #expect(try await hasSound("Cat.mp4"))
    }

    /// Two silent videos in one Reddit post are two files, not a picture and its sound.
    @Test func twoVideosInOnePostStayApart() async throws {
        let downloads = try make(FakeEngine { _, _, folder, _ in
            let first = try copy("video.mp4", into: folder), other = folder.appending(path: "2.mp4")
            try FileManager.default.copyItem(at: first.url, to: other)
            return [first, SavedFile(url: other, title: "Dog", id: "2", hasVideo: true)]
        })
        _ = downloads.add("https://www.reddit.com/r/a/comments/abc/")
        try await settle(downloads)
        #expect(try savedNames() == ["Cat.mp4", "Dog.mp4"])
    }

    @Test(arguments: [(Format.mp4, Format.mp3), (.gif, .mp3), (.mp3, .mp3), (.m4a, .m4a)])
    func soundSitesNeverSaveVideo(asked: Format, saved: Format) async throws {
        let engine = FakeEngine { _, _, folder, _ in [try copy("sound.mp3", into: folder, hasVideo: false)] }
        let downloads = try make(engine)
        #expect(downloads.add("https://a.bandcamp.com/track/b", as: asked) == nil)
        #expect(downloads.add("https://a.bandcamp.com/track/b", as: saved) != nil)
        try await settle(downloads)
        #expect(engine.calls.map(\.format) == [saved])
        #expect(try savedNames() == ["Cat.\(saved.rawValue)"])
    }

    @Test(arguments: [("https://www.twitch.tv/riotgames", "clip"), ("https://kick.com/xqc", "clip"), ("https://soundcloud.com/ethmusic", "track"), ("https://x.com/name", "video")])
    func saysWhatKindOfLinkIsNeeded(text: String, word: String) throws {
        let message = try #require(try make(FakeEngine { _, _, _, _ in [] }).add(text))
        #expect(message.contains("single \(word)"))
    }

    @Test func silentYouTubeVideoIsSavedAsIs() async throws {
        let downloads = try make(FakeEngine { _, _, folder, _ in [try copy("video.mp4", into: folder)] })
        _ = downloads.add("https://youtu.be/abc")
        try await settle(downloads)
        #expect(downloads.items[0].state == .done([target.appending(path: "Cat.mp4")], note: nil))
    }

    @Test func missingFolderFallsBackToDownloadsAndSaysSo() async throws {
        defaults.set("/Volumes/Unplugged/Videos", forKey: "folder")
        let downloads = try make(FakeEngine { _, _, folder, _ in [try copy("video.mp4", into: folder)] })
        _ = downloads.add(first)
        try await settle(downloads)
        #expect(try savedNames() == ["Cat.mp4"])
        guard case .done(_, let note?) = downloads.items[0].state else { Issue.record("no note"); return }
        #expect(note.contains("Videos"))
    }

    @Test func settingsApplyAndLoginOnlyOnRequest() async throws {
        defaults.set(720, forKey: "quality")
        defaults.set("firefox", forKey: "login")
        let engine = FakeEngine { _, options, folder, _ in
            guard options.login != nil else { throw DownloadError.needsLogin }
            return [try copy("video.mp4", into: folder)]
        }
        let downloads = try make(engine)
        _ = downloads.add(first)
        try await settle(downloads)
        #expect(downloads.items[0].state == .failed(.needsLogin))
        #expect(downloads.news == .failed)
        downloads.retry(downloads.items[0].id, useLogin: true)
        try await settle(downloads)
        #expect(engine.calls == [Options(quality: 720), Options(quality: 720, login: .firefox)])
        #expect(downloads.news == .saved)
        #expect(try savedNames() == ["Cat.mp4"])
    }

    @Test func blockedWithANewerEngineUpdatesAndRetriesOnce() async throws {
        let engine = FakeEngine(newest: "2026.12.12") { _, _, _, _ in throw DownloadError.blocked }
        let downloads = try make(engine)
        _ = downloads.add(first)
        try await settle(downloads)
        #expect(engine.installedVersion == "2026.12.12")
        #expect(engine.calls.count == 2)
        #expect(downloads.items[0].state == .failed(.blocked))
    }

    @Test func aPostWithoutVideoDoesNotCauseARetry() async throws {
        defaults.set(Date.now, forKey: "engineChecked")
        let engine = FakeEngine(newest: "2026.12.12") { _, _, _, _ in throw DownloadError.noVideo }
        let downloads = try make(engine)
        _ = downloads.add(first)
        try await settle(downloads)
        #expect(engine.calls.count == 1)
        #expect(engine.checks == 0)
    }

    @Test func looksForUpdatesAtMostOnceADay() async throws {
        let engine = FakeEngine(newest: "2026.12.12") { _, _, folder, _ in [try copy("video.mp4", into: folder)] }
        let downloads = try make(engine)
        for link in [first, second] {
            _ = downloads.add(link)
            try await settle(downloads)
        }
        #expect(engine.checks == 1)
        #expect(engine.installedVersion == "2026.12.12")
        defaults.set(Date.now.addingTimeInterval(-25 * 3600), forKey: "engineChecked")
        _ = downloads.add("https://x.com/a/status/3")
        try await settle(downloads)
        #expect(engine.checks == 2)
    }

    @Test func linksAddedBeforeTheEngineIsReadyWait() async throws {
        let engine = FakeEngine(installed: nil) { _, _, folder, _ in [try copy("video.mp4", into: folder)] }
        let downloads = try make(engine)
        _ = downloads.add(first)
        #expect(downloads.items[0].state == .waiting)
        await downloads.start()
        #expect(downloads.setup == .ready)
        try await settle(downloads)
        #expect(try savedNames() == ["Cat.mp4"])
    }

    @Test func quittingRemovesPartialFilesAtOnce() async throws {
        let engine = FakeEngine { _, _, folder, _ in
            _ = try copy("video.mp4", into: folder)
            try await Task.sleep(for: .seconds(30))
            return []
        }
        let downloads = try make(engine)
        _ = downloads.add(first)
        while engine.folders.first.map({ !FileManager.default.fileExists(atPath: $0.appending(path: "video.mp4").path) }) ?? true {
            try await Task.sleep(for: .milliseconds(5))
        }
        downloads.stopAll()
        #expect(!FileManager.default.fileExists(atPath: engine.folders[0].path))
    }

    @Test func firstLaunchWithoutInternetSaysSoAndKeepsTheLink() async throws {
        let downloads = try make(FakeEngine(installed: nil, offline: true) { _, _, _, _ in [] })
        _ = downloads.add(first)
        await downloads.start()
        #expect(downloads.setup == .failed(.offline))
        #expect(downloads.items[0].state == .waiting)
    }

    @Test func startClearsLeftoversFromACrash() async throws {
        let work = try temporaryFolder(), leftover = work.appending(path: "old.part")
        try Data("x".utf8).write(to: leftover)
        let downloads = Downloads(engine: FakeEngine { _, _, _, _ in [] }, defaults: defaults, downloadsFolder: target, workFolder: work)
        await downloads.start()
        #expect(!FileManager.default.fileExists(atPath: leftover.path))
    }
}

import CryptoKit
import Foundation
import Testing
@testable import EzDownload

private func link(_ text: String) -> VideoLink {
    guard case .video(let link) = findLink(in: text) else { fatalError("bad test link \(text)") }
    return link
}

private let youtube = link("https://www.youtube.com/watch?v=abc")
private let instagram = link("https://www.instagram.com/reel/abc")
private let reddit = link("https://www.reddit.com/r/a/comments/abc/")
private let pinterest = link("https://www.pinterest.com/pin/1/")
private let bandcamp = link("https://a.bandcamp.com/track/b")

@Suite struct ArgumentTests {
    private func arguments(_ link: VideoLink, _ options: Options = Options()) -> [String] {
        EzDownload.arguments(for: link, options: options, qjs: URL(filePath: "/app/qjs"), folder: URL(filePath: "/tmp/x"))
    }

    @Test func linkComesLastAfterTheSeparator() {
        #expect(arguments(youtube).suffix(2) == ["--", "https://www.youtube.com/watch?v=abc"])
    }

    @Test(arguments: [
        ["--ignore-config"], ["--no-playlist"], ["--playlist-items", "1:20"], ["--match-filters", "!is_live"],
        ["--js-runtimes", "quickjs:/app/qjs"], ["--no-plugin-dirs"], ["--use-extractors", "default,-generic"],
    ])
    func alwaysPasses(flags: [String]) {
        #expect(arguments(instagram).contains(flags))
    }

    /// yt-dlp reports success when nothing matches after the comma, so that part must accept any sound there is.
    @Test func youtubeNeverSkipsTheSound() {
        #expect(arguments(youtube).contains { $0.hasSuffix(",ba[ext=m4a][audio_channels<=?2]/b[ext=mp4]/ba") })
    }

    @Test(arguments: [Format.mp3, .m4a, .wav]) func soundFromYouTubeSkipsThePicture(format: Format) {
        let list = arguments(youtube, Options(format: format))
        #expect(list.contains(["-f", "ba[ext=m4a][audio_channels<=?2]/b[ext=mp4]"]))
        // Progress of sound-only files is normally ignored, and here it is all there is.
        #expect(list.contains { $0.hasPrefix("download:EZP") && $0.hasSuffix(" sound") })
    }

    @Test func gifSkipsTheSoundAndStaysSmall() {
        let list = arguments(youtube, Options(format: .gif))
        #expect(list.contains(["-f", "bv[vcodec^=avc1][ext=mp4]/b[ext=mp4]"]))
        #expect(list.contains(["-S", "res:480"]))
    }

    @Test(arguments: Format.allCases) func otherSitesGiveOneFileWithBoth(format: Format) {
        #expect(arguments(instagram, Options(format: format)).contains(["-f", "b[vcodec^=h264]/b[ext=mp4]/b"]))
    }

    @Test(arguments: ["https://www.reddit.com/r/a/comments/abc/", "https://www.bilibili.com/video/BV1"])
    func splitSitesGivePictureAndSoundLikeYouTube(text: String) {
        for format in Format.allCases {
            let options = Options(format: format), list = arguments(link(text), options)
            #expect(list[list.firstIndex(of: "-f")! + 1] == arguments(youtube, options)[arguments(youtube, options).firstIndex(of: "-f")! + 1])
        }
    }

    /// An MP3 is kept as it is, so it is the first choice when an MP3 was asked for.
    @Test(arguments: [(Format.mp3, "ba[ext=mp3]/ba[ext=m4a]/ba"), (.m4a, "ba[ext=m4a]/ba[ext=mp3]/ba"), (.wav, "ba[ext=m4a]/ba[ext=mp3]/ba")])
    func soundSitesGiveOnlySound(format: Format, choice: String) {
        let list = arguments(bandcamp, Options(format: format))
        #expect(list.contains(["-f", choice]))
        #expect(list.contains { $0.hasPrefix("download:EZP") && $0.hasSuffix(" sound") })
    }

    /// Loom lists a stream without a size that turns out to be empty.
    @Test func loomSkipsItsEmptyStream() {
        #expect(arguments(link("https://www.loom.com/share/a")).contains(["-f", "b[ext=mp4][height>0]/b"]))
    }

    /// A plain file downloads faster than a stream in pieces, and needs no repacking.
    @Test func plainFilesComeBeforeStreams() {
        #expect(arguments(pinterest, Options(quality: 480)).contains(["-S", "proto,res:480"]))
        #expect(arguments(reddit, Options(quality: 720)).contains(["-S", "proto,res:720"]))
    }

    @Test func qualityAppliesExceptOnInstagram() {
        #expect(arguments(youtube, Options(quality: 720)).contains(["-S", "res:720"]))
        #expect(!arguments(instagram, Options(quality: 720)).contains("-S"))
    }

    @Test func loginIsUsedOnlyWhenAskedFor() {
        #expect(!arguments(instagram).contains("--cookies-from-browser"))
        #expect(arguments(instagram, Options(login: .firefox)).contains(["--cookies-from-browser", "firefox"]))
    }
}

@Suite struct OutputTests {
    @Test(arguments: [
        (#"EZT "Me at the zoo""#, OutputLine.title("Me at the zoo")),
        ("EZP 50 100 NA NA NA avc1", .progress(0.5)),
        ("EZP 50 NA 200 2 4 h264", .progress(0.3125)),
        ("EZP NA NA NA NA NA NA", nil),
        ("EZP 50 100 NA NA NA none", nil),
        ("EZP 50 100 NA NA NA sound", .progress(0.5)),
        ("[youtube] abc: Downloading webpage", nil),
        (#"EZF {"filepath": "/t/1.mp4", "title": "caf\u00e9", "id": "a", "vcodec": "avc1", "acodec": "none"}"#,
         .file(SavedFile(url: URL(filePath: "/t/1.mp4"), title: "café", id: "a", hasVideo: true))),
        (#"EZF {"filepath": "/t/2.m4a", "title": null, "id": "a", "vcodec": "none"}"#,
         .file(SavedFile(url: URL(filePath: "/t/2.m4a"), title: nil, id: "a", hasVideo: false))),
        (#"EZF {"filepath": "/t/3.mp4", "id": "a"}"#,
         .file(SavedFile(url: URL(filePath: "/t/3.mp4"), title: nil, id: "a", hasVideo: true))),
    ] as [(String, OutputLine?)])
    func readsLines(line: String, expected: OutputLine?) {
        #expect(parse(line: line) == expected)
    }

    @Test(arguments: [
        ("ERROR: [TikTok] 6748451240264420610: Your IP address is blocked from accessing this post", DownloadError.blocked),
        ("ERROR: unable to download video data: HTTP Error 403: Forbidden", .blocked),
        ("ERROR: [twitter] 1: No video could be found in this tweet", .noVideo),
        ("ERROR: [Instagram] 1: There is no video in this post", .noVideo),
        ("ERROR: [Instagram] CWqAgUZgCku: Instagram sent an empty media response. Check if this post is accessible in your browser without being logged-in. If it is not, then use --cookies-from-browser", .needsLogin),
        ("ERROR: [youtube] 1: Sign in to confirm your age. This video may be inappropriate for some users.", .needsLogin),
        ("ERROR: [twitter] 1: You are not authorized to view this protected tweet. Use --cookies", .needsLogin),
        ("ERROR: [youtube] 1: Unable to download API page: Failed to resolve 'www.youtube.com' ([Errno 8] nodename nor servname provided, or not known)", .offline),
        ("ERROR: [Errno 1] Operation not permitted: '/Users/a/Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies'", .loginUnreadable),
        ("ERROR: could not find firefox cookies database in '/Users/a/Library/Application Support/Firefox/Profiles'", .loginUnreadable),
        ("ERROR: [youtube] 1: This live event will begin in 3 hours.", .live),
        ("WARNING: something\nERROR: [youtube] 1: This video is unavailable\n", .other("This video is unavailable")),
        ("ERROR: first\nERROR: last one", .other("last one")),
        ("ERROR: [Reddit] 6rrwyj: Account authentication is required. Use --cookies-from-browser or --cookies for the authentication.", .needsLogin),
        ("ERROR: [facebook] 1: No video found. Check if this post is accessible in your browser without being logged-in.", .needsLogin),
        ("ERROR: [Pinterest] 1: No video formats found!; please report this issue on  https://github.com/yt-dlp/yt-dlp/issues?q= ,", .noVideo),
        ("ERROR: No suitable extractor found for URL https://example.com/a", .noVideo),
        ("ERROR: [youtube] 1: Requested format is not available. Use --list-formats for a list of available formats", .other("This video isn't offered in a format EzDownload can save.")),
        ("ERROR: [TikTok] 1: Unable to extract data; please report this issue on  https://github.com/yt-dlp/yt-dlp/issues?q= , filling out the appropriate issue template. Confirm you are on the latest version using  yt-dlp -U", .other("Unable to extract data")),
    ])
    func explainsErrors(text: String, expected: DownloadError) {
        #expect(explain(text) == expected)
    }
}

/// macOS 27 blocks browser folders without asking, and yt-dlp reports that as "could not find".
@Suite struct LoginTests {
    private func home(_ browser: Browser, permissions: Int) throws -> URL {
        let home = try temporaryFolder(), folder = browser.folder(home: home)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: folder.path)
        return home
    }

    @Test(arguments: Browser.allCases) func tellsBlockedFromMissing(browser: Browser) throws {
        #expect(browser.access(home: try home(browser, permissions: 0o700)) == .allowed)
        #expect(browser.access(home: try home(browser, permissions: 0)) == .blocked)
        #expect(browser.access(home: try temporaryFolder()) == .missing)
    }

    @Test(arguments: [(0, DownloadError.loginBlocked), (0o700, .loginUnreadable)])
    func aBlockedLoginHasItsOwnError(permissions: Int, expected: DownloadError) async throws {
        let root = try temporaryFolder()
        try makeScript("echo \"ERROR: could not find firefox cookies database in 'x'\" >&2; exit 1", in: root.appending(path: "2026.01.01"))
        let engine = Engine(root: root, qjs: nil, home: try home(.firefox, permissions: permissions))
        await #expect(throws: expected) {
            try await engine.download(instagram, options: Options(login: .firefox), into: try temporaryFolder()) { _ in }
        }
    }

    @Test func messagesSayWhatToDoNext() {
        // The switch is hidden until the arrow is clicked, and Firefox has a row of its own in the same list.
        let steps = Browser.firefox.steps(last: "Press Retry.")
        #expect(steps.contains("2. Find EzDownload in the list, not Firefox. Click the arrow beside it."))
        #expect(steps.contains("3. Turn on Firefox.") && steps.hasSuffix("4. Press Retry."))
        #expect(Browser.safari.steps(last: "Press Retry.").hasSuffix("3. Press Retry."))
        let first = DownloadError.needsLogin.message(login: .firefox), second = DownloadError.needsLogin.message(login: .firefox, usedLogin: true)
        #expect(first != second && second.contains("Firefox"))
    }
}

@Suite struct InstallTests {
    /// A zip shaped like yt-dlp's release, holding a script that prints `prints` as its version.
    private func release(_ version: String, prints: String, sha256: String? = nil) throws -> Release {
        let folder = try temporaryFolder(), content = folder.appending(path: "content")
        try makeScript("echo \(prints)", in: content)
        let zip = folder.appending(path: "engine.zip")
        let ditto = try Process.run(URL(filePath: "/usr/bin/ditto"), arguments: ["-c", "-k", content.path, zip.path])
        ditto.waitUntilExit()
        let digest = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
        return Release(version: version, url: zip, sha256: sha256 ?? digest)
    }

    @Test func installsAndReplacesTheOldVersion() async throws {
        let root = try temporaryFolder(), engine = Engine(root: root, qjs: nil)
        #expect(engine.installedVersion == nil)
        try await engine.install(try release("2026.01.01", prints: "2026.01.01")) { _ in }
        #expect(engine.installedVersion == "2026.01.01")
        try await engine.install(try release("2026.12.12", prints: "2026.12.12")) { _ in }
        #expect(engine.installedVersion == "2026.12.12")
        // The old version may still be running a download, so it goes when the next one starts.
        #expect(FileManager.default.fileExists(atPath: root.appending(path: "2026.01.01").path))
        _ = try? await engine.download(youtube, options: Options(), into: try temporaryFolder()) { _ in }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["2026.12.12"])
    }

    @Test func clearsWhatAnInterruptedInstallLeftBehind() async throws {
        let root = try temporaryFolder(), leftover = root.appending(path: ".new-old")
        try FileManager.default.createDirectory(at: leftover, withIntermediateDirectories: true)
        try await Engine(root: root, qjs: nil).install(try release("2026.01.01", prints: "2026.01.01")) { _ in }
        #expect(!FileManager.default.fileExists(atPath: leftover.path))
    }

    @Test func refusesAWrongChecksum() async throws {
        let engine = Engine(root: try temporaryFolder(), qjs: nil)
        let bad = try release("2026.01.01", prints: "2026.01.01", sha256: String(repeating: "0", count: 64))
        await #expect(throws: (any Error).self) { try await engine.install(bad) { _ in } }
        #expect(engine.installedVersion == nil)
    }

    @Test func keepsTheOldVersionWhenTheNewOneDoesNotRun() async throws {
        let engine = Engine(root: try temporaryFolder(), qjs: nil)
        try await engine.install(try release("2026.01.01", prints: "2026.01.01")) { _ in }
        let broken = try release("2026.12.12", prints: "something else")
        await #expect(throws: (any Error).self) { try await engine.install(broken) { _ in } }
        #expect(engine.installedVersion == "2026.01.01")
    }

    @Test func refusesAVersionThatIsNotAVersion() async throws {
        let engine = Engine(root: try temporaryFolder(), qjs: nil)
        let sneaky = try release("../../evil", prints: "../../evil")
        await #expect(throws: (any Error).self) { try await engine.install(sneaky) { _ in } }
    }
}

@Suite struct RunTests {
    private func engine(script: String) throws -> Engine {
        let root = try temporaryFolder()
        try makeScript(script, in: root.appending(path: "2026.01.01"))
        return Engine(root: root, qjs: nil)
    }

    @Test func returnsSavedFilesAndReportsProgress() async throws {
        let engine = try engine(script: #"""
        echo 'EZT "Cat"'; echo 'EZP 1 2 NA NA NA avc1'; echo 'EZF {"filepath":"/t/1.mp4","title":"Cat","id":"a"}'
        """#)
        let (lines, sink) = AsyncStream<OutputLine>.makeStream()
        let folder = try temporaryFolder()
        let files = try await engine.download(instagram, options: Options(), into: folder) { sink.yield($0) }
        sink.finish()
        var seen: [OutputLine] = []
        for await line in lines { seen.append(line) }
        // Only the file name is believed: a hostile title must not point the app at files elsewhere on the Mac.
        #expect(files == [SavedFile(url: folder.appending(path: "1.mp4"), title: "Cat", id: "a", hasVideo: true)])
        #expect(seen.prefix(2) == [.title("Cat"), .progress(0.5)])
    }

    @Test func soundAloneIsEnoughOnlyWhenSoundWasAskedFor() async throws {
        let engine = try engine(script: #"echo 'EZF {"filepath":"/t/1.m4a","id":"a","vcodec":"none"}'"#)
        let files = try await engine.download(youtube, options: Options(format: .mp3), into: try temporaryFolder()) { _ in }
        #expect(files.map(\.hasVideo) == [false])
        await #expect(throws: DownloadError.noVideo) {
            try await engine.download(youtube, options: Options(), into: try temporaryFolder()) { _ in }
        }
    }

    private static let savesOneThenFails = #"""
    echo 'EZF {"filepath":"/t/1.mp4","id":"a"}'; echo 'ERROR: HTTP Error 403: Forbidden' >&2; exit 1
    """#

    @Test(arguments: [youtube, reddit]) func aVideoWithoutItsSoundIsAnError(link: VideoLink) async throws {
        let engine = try engine(script: Self.savesOneThenFails)
        await #expect(throws: DownloadError.blocked) {
            try await engine.download(link, options: Options(), into: try temporaryFolder()) { _ in }
        }
    }

    @Test func aShareLinkIsFollowedBeforeYtDlpStarts() async throws {
        var engine = try engine(script: #"for last; do :; done; echo "EZF {\"filepath\":\"/t/1.mp4\",\"id\":\"$last\"}""#)
        engine.follow = { _ in URL(string: "https://www.facebook.com/reel/1")! }
        let share = link("https://fb.watch/abc/")
        let files = try await engine.download(share, options: Options(), into: try temporaryFolder()) { _ in }
        #expect(files.map(\.id) == ["https://www.facebook.com/reel/1"])

        engine.follow = { _ in URL(string: "https://evil.com/")! }
        await #expect(throws: DownloadError.badShareLink) {
            try await engine.download(share, options: Options(), into: try temporaryFolder()) { _ in }
        }
    }

    @Test func photosInAMixedPostDoNotHideItsVideos() async throws {
        let engine = try engine(script: Self.savesOneThenFails)
        let files = try await engine.download(instagram, options: Options(), into: try temporaryFolder()) { _ in }
        #expect(files.count == 1)
    }

    @Test(arguments: [
        ("echo '[download] Show does not pass filter (!is_live), skipping ..'", DownloadError.live),
        ("echo nothing", .noVideo),
    ])
    func nothingSavedIsAnError(script: String, expected: DownloadError) async throws {
        let engine = try engine(script: script)
        await #expect(throws: expected) {
            try await engine.download(youtube, options: Options(), into: try temporaryFolder()) { _ in }
        }
    }

    @Test(.timeLimit(.minutes(1))) func cancelEndsTheEngineAndItsHelpers() async throws {
        let folder = try temporaryFolder()
        let engine = try engine(script: "sleep 30 & echo $$ $! > '\(folder.path)/pids'; wait")
        let task = Task { try await engine.download(youtube, options: Options(), into: folder) { _ in } }
        var pids: [Int32] = []
        while pids.count < 2 {
            try await Task.sleep(for: .milliseconds(20))
            let text = (try? String(contentsOf: folder.appending(path: "pids"), encoding: .utf8)) ?? ""
            pids = text.split(whereSeparator: \.isWhitespace).compactMap { Int32($0) }
        }
        let start = ContinuousClock.now
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(ContinuousClock.now - start < .seconds(2))
        try await Task.sleep(for: .milliseconds(200))
        for pid in pids { #expect(kill(pid, 0) == -1) }
    }
}

private func makeScript(_ body: String, in folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: "yt-dlp_macos")
    try Data("#!/bin/sh\n\(body)\n".utf8).write(to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
}

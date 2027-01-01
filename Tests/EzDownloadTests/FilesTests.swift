import Foundation
import Testing
@testable import EzDownload

@Suite struct FilesTests {
    @Test(arguments: [
        ("a/b:c", "a-b-c"), (".hidden", "hidden"), ("two\n\nlines\there", "two lines here"),
        ("  spaces  ", "spaces"), (String(repeating: "x", count: 200), String(repeating: "x", count: 80)),
        (nil, "TikTok 123"), ("", "TikTok 123"), ("///", "TikTok 123"), ("..", "TikTok 123"),
    ] as [(String?, String)])
    func makesSafeNames(title: String?, expected: String) {
        #expect(fileName(title: title, site: .tiktok, id: "123") == expected)
    }

    @Test func longEmojiTitlesFitAndStayWhole() {
        let family = "👨‍👩‍👧‍👦"
        let name = fileName(title: String(repeating: family, count: 80), site: .tiktok, id: "1")
        #expect(name.utf8.count <= 200)
        #expect(!name.isEmpty && name.allSatisfy { String($0) == family })
    }

    @Test func neverOverwrites() throws {
        let folder = try temporaryFolder(), target = try temporaryFolder()
        var names: [String] = []
        for number in 1...3 {
            let file = folder.appending(path: "\(number).mp4")
            try Data("\(number)".utf8).write(to: file)
            names.append(try moveWithoutOverwriting(file, to: target, name: "cat").lastPathComponent)
        }
        #expect(names == ["cat.mp4", "cat 2.mp4", "cat 3.mp4"])
        #expect(try String(contentsOf: target.appending(path: "cat.mp4"), encoding: .utf8) == "1")
    }

    @Test func moveIntoMissingFolderThrows() throws {
        let file = try temporaryFolder().appending(path: "1.mp4")
        try Data("1".utf8).write(to: file)
        #expect(throws: (any Error).self) {
            try moveWithoutOverwriting(file, to: URL(filePath: "/nonexistent-folder"), name: "cat")
        }
    }
}

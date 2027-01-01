import Foundation

/// A file name without extension, made from the post title, or from the site and ID when there is no usable title.
func fileName(title: String?, site: Site, id: String) -> String {
    // Only true control characters go: CharacterSet.controlCharacters also holds the joiner inside family emoji.
    let visible = String(String.UnicodeScalarView((title ?? "").unicodeScalars.map { $0.properties.generalCategory == .control ? " " : $0 }))
    let words = visible.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
    let safe = words.joined(separator: " ").replacing(/[\/:]/, with: "-")
    var name = String(safe.drop { $0 == "." || $0 == " " }.prefix(80))
    while name.utf8.count > 200 { name.removeLast() }  // file systems count bytes (255), and one emoji can take 25
    name = name.trimmingCharacters(in: .whitespaces)
    return name.contains { $0 != "-" && $0 != "." } ? name : "\(site.rawValue) \(id)"
}

/// Moves a file away from the main thread, because a copy to another disk would freeze the window.
@concurrent func move(_ file: URL, to target: URL) async throws {
    try FileManager.default.moveItem(at: file, to: target)
}

/// Moves a file under a free name: "cat.mp4", then "cat 2.mp4", and so on.
func moveWithoutOverwriting(_ file: URL, to folder: URL, name: String) throws -> URL {
    for number in 1... {
        let target = folder.appending(path: number == 1 ? name : "\(name) \(number)").appendingPathExtension(file.pathExtension)
        do {
            try FileManager.default.moveItem(at: file, to: target)
            return target
        } catch CocoaError.fileWriteFileExists {
            continue
        }
    }
    fatalError("unreachable")
}

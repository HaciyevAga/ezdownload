// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "EzDownload",
    platforms: [.macOS("15.4")],
    targets: [
        .executableTarget(name: "EzDownload"),
        .testTarget(name: "EzDownloadTests", dependencies: ["EzDownload"], resources: [.copy("Fixtures")]),
    ]
)

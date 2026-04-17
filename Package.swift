// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BrowserSwitcher",
    platforms: [.macOS(.v12)],
    targets: [
        .executableTarget(
            name: "BrowserSwitcher",
            path: "Sources/BrowserSwitcher"
        )
    ]
)

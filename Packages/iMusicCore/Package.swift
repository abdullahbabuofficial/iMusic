// swift-tools-version: 6.2
import PackageDescription

// Pure logic only. Nothing here may import an Apple-only framework,
// so the whole package also compiles and is tested on Linux.
let package = Package(
    name: "iMusicCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "iMusicCore", targets: ["iMusicCore"]),
    ],
    targets: [
        .target(name: "iMusicCore", swiftSettings: [.treatAllWarnings(as: .error)]),
        .testTarget(name: "iMusicCoreTests", dependencies: ["iMusicCore"]),
    ],
    swiftLanguageModes: [.v6]
)

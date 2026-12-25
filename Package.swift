// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ChhokBoard",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ChhokBoardKit", targets: ["ChhokBoardKit"]),
    ],
    targets: [
        .target(name: "ChhokBoardKit"),
        .executableTarget(
            name: "ChhokBoard",
            dependencies: ["ChhokBoardKit"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "ChhokBoardKitTests", dependencies: ["ChhokBoardKit"]),
        .testTarget(
            name: "ChhokBoardTests",
            dependencies: ["ChhokBoard", "ChhokBoardKit"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ],
    swiftLanguageModes: [.v6]
)

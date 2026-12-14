// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacPick",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MacPickCore", targets: ["MacPickCore"]),
        .executable(name: "MacPick", targets: ["MacPick"]),
        .executable(name: "MacPickPreview", targets: ["MacPickPreview"]),
    ],
    targets: [
        .target(
            name: "CLibArchive",
            path: "Sources/CLibArchive",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedLibrary("archive"),
                .linkedLibrary("z"),
            ]
        ),
        .target(
            name: "MacPickCore",
            dependencies: ["CLibArchive"],
            path: "Sources/MacPickCore"
        ),
        .executableTarget(
            name: "MacPick",
            dependencies: ["MacPickCore"],
            path: "Sources/MacPick",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Quartz"),
                .linkedFramework("UniformTypeIdentifiers"),
            ]
        ),
        .executableTarget(
            name: "MacPickPreview",
            dependencies: ["MacPickCore"],
            path: "Sources/MacPickPreview",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Quartz"),
                .linkedFramework("UniformTypeIdentifiers"),
            ]
        ),
        .executableTarget(
            name: "MacPickSelfTest",
            dependencies: ["MacPickCore"],
            path: "Tests/MacPickSelfTest"
        ),
    ]
)

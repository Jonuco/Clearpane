// swift-tools-version: 6.0
import PackageDescription
import Foundation
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
#if arch(arm64)
let host = "arm64"
#else
let host = "x86_64"
#endif
let arch = ProcessInfo.processInfo.environment["CLEARPANE_ARCH"] ?? ProcessInfo.processInfo.environment["BINOCULARS_ARCH"] ?? host
let deps = "\(root)/.deps/\(arch)"
let package = Package(
    name: "Clearpane",
    platforms: [.macOS("15.0")],
    products: [.executable(name: "Clearpane", targets: ["Clearpane"]),
               .executable(name: "ClearpaneChecks", targets: ["ViewerCoreTests"])],
    targets: [
        .target(name: "CImageDecoder", publicHeadersPath: "include",
                cSettings: [.unsafeFlags(["-I\(deps)/include"])],
                linkerSettings: [.unsafeFlags(["-L\(deps)/lib"]), .linkedLibrary("avif"), .linkedLibrary("aom"), .linkedLibrary("webpdecoder")]),
        .target(name: "ViewerCore", dependencies: ["CImageDecoder"]),
        .executableTarget(name: "Clearpane", dependencies: ["ViewerCore"]),
        .executableTarget(name: "ViewerCoreTests", dependencies: ["ViewerCore"], path: "Tests/ViewerCoreTests", resources: [.copy("Fixtures")])
    ]
)

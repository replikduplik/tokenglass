// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "TokenglassCore",
    platforms: [.macOS(.v15)],
    products: [.library(name: "TokenglassCore", targets: ["TokenglassCore"])],
    dependencies: [.package(url: "https://github.com/groue/GRDB.swift", from: "7.9.0"),
                   .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0")],
    targets: [
        .target(name: "TokenglassCore", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
        .executableTarget(name: "Tokenglass",
                          dependencies: ["TokenglassCore", .product(name: "Sparkle", package: "Sparkle")],
                          // Paketlenmiş uygulamada Sparkle.framework buradan yüklenir.
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .executableTarget(name: "tokenglass-probe", dependencies: ["TokenglassCore"]),
        .testTarget(name: "TokenglassCoreTests",
                    dependencies: ["TokenglassCore", .product(name: "GRDB", package: "GRDB.swift")]),
    ],
    swiftLanguageModes: [.v6]
)

// swift-tools-version: 6.3
import PackageDescription

// Uyarı da hatadır: ajanın bıraktığı uyarı derlemeyi kırar. Bağımlılıklara uygulanmaz.
let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "TokenglassCore",
    platforms: [.macOS(.v15)],
    products: [.library(name: "TokenglassCore", targets: ["TokenglassCore"])],
    dependencies: [.package(url: "https://github.com/groue/GRDB.swift", from: "7.9.0"),
                   .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0")],
    targets: [
        .target(name: "TokenglassCore", dependencies: [.product(name: "GRDB", package: "GRDB.swift")], swiftSettings: strict),
        .executableTarget(name: "Tokenglass",
                          dependencies: ["TokenglassCore", .product(name: "Sparkle", package: "Sparkle")],
                          swiftSettings: strict,
                          // Paketlenmiş uygulamada Sparkle.framework buradan yüklenir.
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .executableTarget(name: "tokenglass-probe", dependencies: ["TokenglassCore"], swiftSettings: strict),
        .testTarget(name: "TokenglassCoreTests",
                    dependencies: ["TokenglassCore", .product(name: "GRDB", package: "GRDB.swift")],
                    swiftSettings: strict),
    ],
    swiftLanguageModes: [.v6]
)

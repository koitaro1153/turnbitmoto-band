// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TurnBitMotoBand",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "TurnBitMotoBand", targets: ["TurnBitMotoBand"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.15.1")
    ],
    targets: [
        .systemLibrary(name: "CSQLite", pkgConfig: "sqlite3", providers: [.apt(["libsqlite3-dev"])]),
        .target(
            name: "TurnBitMotoBand",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux])),
                .target(name: "CSQLite", condition: .when(platforms: [.linux]))
            ],
            exclude: ["BlueBand/LICENSE"]
        ),
        .target(name: "BandProbeCore", dependencies: ["TurnBitMotoBand"], path: "BandProbe/Core"),
        .testTarget(name: "TurnBitMotoBandTests", dependencies: ["TurnBitMotoBand"]),
        .testTarget(
            name: "BandProbeTests",
            dependencies: [
                "BandProbeCore",
                "TurnBitMotoBand",
                .target(name: "CSQLite", condition: .when(platforms: [.linux]))
            ],
            path: "BandProbeTests"
        )
    ]
)

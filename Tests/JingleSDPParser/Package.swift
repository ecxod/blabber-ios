// swift-tools-version:5.6
import PackageDescription

let package = Package(
    name: "SDPParserChecks",
    platforms: [.macOS(.v10_15)],
    dependencies: [.package(url: "https://github.com/tigase/Martin", exact: "3.2.4")],
    targets: [.executableTarget(name: "SDPParserChecks", dependencies: [
        .product(name: "Martin", package: "Martin")
    ], path: "Sources")]
)

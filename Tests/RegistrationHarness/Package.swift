// swift-tools-version:5.6
import PackageDescription
import Foundation

guard let martinSource = ProcessInfo.processInfo.environment["MARTIN_SOURCE"] else {
    fatalError("MARTIN_SOURCE must point to the app's resolved Martin checkout")
}
let package = Package(name: "RegistrationRegression", platforms: [.macOS(.v10_15)], dependencies: [
    .package(path: martinSource)
], targets: [
    .executableTarget(name: "RegistrationRegression", dependencies: [.product(name: "Martin", package: "martin")])
])

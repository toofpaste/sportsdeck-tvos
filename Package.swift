// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "SportsDeck", platforms: [.tvOS(.v18), .macOS(.v14)],
  targets: [.systemLibrary(name: "CZlib"), .target(name: "Deck", dependencies:["CZlib"]),
            .testTarget(name: "DeckTests",dependencies:["Deck"])],swiftLanguageModes:[.v5])

// swift-tools-version: 6.0

import PackageDescription

// xtool auf Linux (WSL) hat keinen funktionierenden actool-Ersatz (siehe
// https://github.com/xtool-org/xtool/issues/310, Stand 2026-11-24 offen, kein
// Fix). Schon das blosse Durchlaufen eines .xcassets-Ordners - auch mit
// .copy() statt .process() - loest den actool-Aufruf aus und bricht den
// Build ab. Einziger bestaetigter Workaround: den Ordner komplett
// ausschliessen. Icons/benannte Image-Sets fehlen dann in lokalen WSL-Dev-
// Builds; fuer echte Release-Builds weiterhin macOS/Xcode nutzen, dort bleibt
// der Asset-Catalog echt kompiliert.
#if os(Linux)
let assetsExclude = ["Assets.xcassets"]
let assetsResources: [Resource] = []
#else
let assetsExclude: [String] = []
let assetsResources: [Resource] = [.process("Assets.xcassets")]
#endif

// Targets als eigene, typisierte Konstanten: in einem einzigen
// Package(...)-Ausdruck schafft der Typechecker die Array-Verknuepfungen
// (assetsExclude + [...]) nicht mehr in vertretbarer Zeit.
let sharedTargets: [Target] = [
    // Shared by app and Share Extension: the Keychain login store
    // (KeychainAccessGroups, SharedKeychain). Foundation only on Linux,
    // so its tests run without an iOS SDK.
    .target(
        name: "MerlinShared"
    ),
    .testTarget(
        name: "MerlinSharedTests",
        dependencies: ["MerlinShared"]
    ),
]

let appExclude: [String] = ["Info.plist", "Merlin.entitlements", "PrivacyInfo.xcprivacy"] + assetsExclude
let appResources: [Resource] = assetsResources + [
    .process("Resources"),
    .copy("no-img.png"),
    .copy("merlin-logo.png"),
    .copy("paper-texture.png"),
]
let shareExclude: [String] = ["Info.plist", "MerlinShare.entitlements", "PrivacyInfo.xcprivacy"] + assetsExclude
let shareResources: [Resource] = assetsResources + [
    .process("Resources"),
    // Logo as a plain file: SwiftPM builds (xtool) don't compile
    // the asset catalog, so UIImage(named:) can't find it there.
    .copy("merlin-logo.png"),
]

// "Read in Merlin" action extension. BundleRoot/ holds the localized
// InfoPlist.strings (menu title), which xtool.yml copies into the bundle root.
let readExclude: [String] = ["Info.plist", "PrivacyInfo.xcprivacy", "BundleRoot"]
let readResources: [Resource] = [.process("Resources")]

// xtool 1.x links an extension with _NSExtensionMain as entry point, so no
// code references its principal class and the linker can leave it out. The
// system then shows an empty white sheet. -ObjC keeps every Objective-C class.
let extensionLinkerSettings: [LinkerSetting] = [.unsafeFlags(["-Xlinker", "-ObjC"])]

let targets: [Target] = sharedTargets + [
    .target(
        name: "Merlin",
        dependencies: ["MerlinShared"],
        exclude: appExclude,
        resources: appResources
    ),
    .target(
        name: "MerlinShare",
        dependencies: ["MerlinShared"],
        exclude: shareExclude,
        resources: shareResources,
        linkerSettings: extensionLinkerSettings
    ),
    .target(
        name: "MerlinRead",
        dependencies: ["MerlinShared"],
        exclude: readExclude,
        resources: readResources,
        linkerSettings: extensionLinkerSettings
    ),
]

let package = Package(
    name: "Merlin",
    // Erforderlich, sobald lokalisierte Resources (en.lproj/de.lproj) im
    // Spiel sind - sonst bricht `swift build` (xtool) mit
    // "manifest property 'defaultLocalization' not set" ab.
    defaultLocalization: "en",
    platforms: [
        .iOS(.v18),
    ],
    products: [
        // Main app
        .library(
            name: "Merlin",
            targets: ["Merlin"]
        ),
        // Share Extension
        .library(
            name: "MerlinShare",
            targets: ["MerlinShare"]
        ),
        // "Read in Merlin" action extension
        .library(
            name: "MerlinRead",
            targets: ["MerlinRead"]
        ),
    ],
    targets: targets
)

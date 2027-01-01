// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AllInOneIME-Core",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AllInOneIMEText", targets: ["AllInOneIMEText"]),
        .library(name: "AllInOneIMECore", targets: ["AllInOneIMECore"]),
        .library(name: "AllInOneIMERime", targets: ["AllInOneIMERime"]),
        .library(name: "AllInOneIMECLI", targets: ["AllInOneIMECLI"]),
        .library(name: "AllInOneIMEWire", targets: ["AllInOneIMEWire"]),
        .library(name: "AllInOneIMEQuickJS", targets: ["AllInOneIMEQuickJS"]),
        .library(name: "AllInOneIMETestSupport", targets: ["AllInOneIMETestSupport"]),
        .plugin(name: "Strings", targets: ["Strings"]),
    ],
    dependencies: [.package(url: "https://github.com/apple/swift-crypto.git", from: "5.0.0")],
    targets: [
        .target(name: "AllInOneIMEText"),

        .target(
            name: "AllInOneIMECore",
            dependencies: [
                "AllInOneIMEText", "AllInOneIMEScriptEngine",
                .target(name: "AllInOneIMEQuickJS", condition: .when(platforms: [.linux, .windows, .android])),
                .product(name: "Crypto", package: "swift-crypto"),
            ],
            resources: [.copy("Resources/RedactionWords.txt"), .copy("Resources/NamedGlyphs.txt"), .copy("Resources/NamedGlyphsOwn.txt")]
        ),

        .target(name: "AllInOneIMEScriptEngine"),

        .target(name: "AllInOneIMEQuickJS", dependencies: ["AllInOneIMEScriptEngine", "CQuickJS"]),

        .target(
            name: "CQuickJS",
            exclude: ["LICENSE", "VENDORED.md", "quickjs.c", "dtoa.c", "libregexp.c", "libunicode.c"],
            publicHeadersPath: ".",
            cSettings: [
                .define("_GNU_SOURCE"),
                .define("NDEBUG", .when(configuration: .release)),
                .define("WIN32_LEAN_AND_MEAN", .when(platforms: [.windows])),
                .define("_WIN32_WINNT", to: "0x0601", .when(platforms: [.windows])),
                .define("_CRT_SECURE_NO_WARNINGS", .when(platforms: [.windows])),
            ],
            linkerSettings: [.linkedLibrary("m", .when(platforms: [.linux, .android]))]
        ),

        .systemLibrary(name: "CRime"),

        .target(name: "AllInOneIMERime", dependencies: ["CRime", "AllInOneIMECore"], swiftSettings: [.swiftLanguageMode(.v5)]),

        .target(name: "AllInOneIMECLI", dependencies: ["AllInOneIMECore"]),

        .target(name: "AllInOneIMEWire", dependencies: ["AllInOneIMECore"]),

        .target(name: "AllInOneIMETestSupport", dependencies: ["AllInOneIMECore", .product(name: "Crypto", package: "swift-crypto")],
                path: "Tests/AllInOneIMETestSupport"),

        .executableTarget(name: "strings-tool", path: "Scripts/strings", swiftSettings: [.swiftLanguageMode(.v5)]),
        .plugin(
            name: "Strings",
            capability: .command(
                intent: .custom(verb: "strings", description: "Keep Resources/Localizable.xcstrings in step with the code"),
                permissions: [.writeToPackageDirectory(reason: "Adds the code's new interface texts to the String Catalog")]
            ),
            dependencies: ["strings-tool"],
            path: "Scripts/StringsPlugin"
        ),

        .testTarget(name: "AllInOneIMECoreTests", dependencies: ["AllInOneIMEQuickJS", "AllInOneIMECore", "AllInOneIMETestSupport"],
                    exclude: ["Acceptance/ICloudSyncAppLevelCases.md", "Acceptance/SettingsV2-API.md",
                              "Acceptance/ExtensionCompletions-API.md"],
                    resources: [.copy("Fixtures")]),
        .testTarget(name: "AllInOneIMEWireTests", dependencies: ["AllInOneIMEWire", "AllInOneIMECore", "AllInOneIMETestSupport"],
                    resources: [.copy("WireGoldens")]),
        .testTarget(name: "AllInOneIMEHostTests", dependencies: ["AllInOneIMECore", "AllInOneIMEWire", "AllInOneIMETestSupport"]),
    ]
)

package.platforms?.append(.iOS(.v17))

#if !os(macOS)
#if !os(Windows)
let rimeOnly: Set = ["CRime", "AllInOneIMERime"]
package.targets.removeAll { rimeOnly.contains($0.name) }
package.products.removeAll { $0.name == "AllInOneIMERime" }
#endif
package.targets += [
    .target(name: "os", path: "Tests/LinuxShims/os"),
    .target(name: "CryptoKit", dependencies: [.product(name: "Crypto", package: "swift-crypto")], path: "Tests/LinuxShims/CryptoKit"),
    .target(name: "CoreGraphics", path: "Tests/LinuxShims/CoreGraphics"),
]
if let tests = package.targets.first(where: { $0.name == "AllInOneIMECoreTests" }) {
    tests.dependencies = ["AllInOneIMECore", "AllInOneIMETestSupport", "AllInOneIMEQuickJS", "os", "CryptoKit", "CoreGraphics"]
    tests.exclude += ["Acceptance/PluginLanguageAcceptanceTests.swift"]
    #if os(Windows)
    tests.exclude += ["ExtensionTests.swift", "ExtensionRobustnessTests.swift", "ExtensionComposerTests.swift",
                      "ClickPickTests.swift", "ExtensionExamplesTests.swift", "Acceptance/QuestionHistoryAcceptanceTests.swift",
                      "Acceptance/ExtensionCompletionsAcceptanceTests.swift", "ExtensionCompletionsReadingTests.swift",
                      "URLSessionRaceTests.swift"]
    #endif
}
#endif

import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct FixAfter078OneAppRowTests {
    static func app(_ name: String, in folder: String, identifier: String) -> SearchResult {
        var result = SearchResult(name: name, path: "/Users/someone/\(folder)/\(name).app")
        result.bundleID = identifier
        return result
    }

    static let settingsID = "com.allinoneime.settings"

    func rows(_ text: String = "settings", instant: [SearchResult], files: [SearchResult]) -> [OneAt.Action] {
        let commands = Command.builtins
        let named = Command.palette(text, in: commands, usage: CommandUsage(), app: nil, limit: .max)
        return OneAt.actions(OneAt.Input(text: text, letters: text, commands: commands, named: named,
                                         mainLanguage: .english, instant: { _ in instant }, files: files))
    }

    func opened(_ rows: [OneAt.Action]) -> [String] {
        rows.compactMap { if case let .open(result) = $0 { result.path } else { nil } }
    }

    @Test func threeCopiesOfOneAppAreOneRow() {
        let installed = Self.app("AllInOneIME Settings", in: "Applications", identifier: Self.settingsID)
        let build1 = Self.app("AllInOneIME Settings", in: "code/AllInOneIME/build/Release", identifier: Self.settingsID)
        let build2 = Self.app("AllInOneIME Settings", in: "workspace/old-checkout/build/Release", identifier: Self.settingsID)
        let all = Set([installed.path, build1.path, build2.path])
        let shown = opened(rows(instant: [installed], files: [build1, build2]))
        #expect(shown.filter(all.contains).count == 1, "rows for the same app: \(shown)")
        let found = opened(rows(instant: [], files: [installed, build1, build2]))
        #expect(found.filter(all.contains).count == 1, "rows for the same app: \(found)")
        let known = opened(rows(instant: [installed, build1, build2], files: []))
        #expect(known.filter(all.contains).count == 1, "rows for the same app: \(known)")
    }

    @Test func otherAppsKeepTheirRows() {
        let settings = Self.app("AllInOneIME Settings", in: "Applications", identifier: Self.settingsID)
        let other = Self.app("AllInOneIME Settings", in: "Downloads/Other", identifier: "com.example.other-settings")
        let copy = Self.app("AllInOneIME Settings", in: "code/build", identifier: Self.settingsID)
        let shown = opened(rows(instant: [settings], files: [other, copy]))
        #expect(shown.contains(other.path), "another app (its own identifier) lost its row: \(shown)")
        #expect(shown.filter { $0 == settings.path || $0 == copy.path }.count == 1, "\(shown)")
    }

    @Test func appsSharingAnIdentifierUnderOtherNamesKeepTheirRows() {
        let xcode = Self.app("Xcode", in: "Applications", identifier: "com.apple.dt.Xcode")
        let beta = Self.app("Xcode-beta", in: "Applications", identifier: "com.apple.dt.Xcode")
        for (instant, files) in [([xcode], [beta]), ([], [xcode, beta]), ([xcode, beta], [])] {
            let shown = opened(rows("xcode", instant: instant, files: files))
            #expect(shown.contains(xcode.path) && shown.contains(beta.path), "\(shown)")
        }
    }
}

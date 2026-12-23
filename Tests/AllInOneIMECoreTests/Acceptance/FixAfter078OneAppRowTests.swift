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

    static let boardID = "com.example.sketch-board"
    static let settingsID = "com.allinoneime.settings"

    func rows(_ text: String, instant: [SearchResult], files: [SearchResult]) -> [OneAt.Action] {
        let commands = Command.builtins
        let named = Command.palette(text, in: commands, usage: CommandUsage(), app: nil, limit: .max)
        return OneAt.actions(OneAt.Input(text: text, letters: text, commands: commands, named: named,
                                         mainLanguage: .english, instant: { _ in instant }, files: files))
    }

    func opened(_ rows: [OneAt.Action]) -> [String] {
        rows.compactMap { if case let .open(result) = $0 { result.path } else { nil } }
    }

    @Test func threeCopiesOfOneAppAreOneRow() {
        let installed = Self.app("Sketch Board", in: "Applications", identifier: Self.boardID)
        let build1 = Self.app("Sketch Board", in: "code/SketchBoard/build/Release", identifier: Self.boardID)
        let build2 = Self.app("Sketch Board", in: "workspace/old-checkout/build/Release", identifier: Self.boardID)
        let all = Set([installed.path, build1.path, build2.path])
        let shown = opened(rows("sketch", instant: [installed], files: [build1, build2]))
        #expect(shown.filter(all.contains).count == 1, "rows for the same app: \(shown)")
        let found = opened(rows("sketch", instant: [], files: [installed, build1, build2]))
        #expect(found.filter(all.contains).count == 1, "rows for the same app: \(found)")
        let known = opened(rows("sketch", instant: [installed, build1, build2], files: []))
        #expect(known.filter(all.contains).count == 1, "rows for the same app: \(known)")
    }

    @Test func otherAppsKeepTheirRows() {
        let board = Self.app("Sketch Board", in: "Applications", identifier: Self.boardID)
        let other = Self.app("Sketch Board", in: "Downloads/Other", identifier: "com.example.other-board")
        let copy = Self.app("Sketch Board", in: "code/build", identifier: Self.boardID)
        let shown = opened(rows("sketch", instant: [board], files: [other, copy]))
        #expect(shown.contains(other.path), "another app (its own identifier) lost its row: \(shown)")
        #expect(shown.filter { $0 == board.path || $0 == copy.path }.count == 1, "\(shown)")
    }

    @Test func copiesOfOurSettingsAppAreNotListedBesideTheCommand() {
        let copies = ["Applications", "code/AllInOneIME/build/Release", "workspace/old-checkout/build/Release"].map {
            Self.app("AllInOneIME Settings", in: $0, identifier: Self.settingsID)
        }
        for (instant, files) in [(Array(copies.prefix(1)), Array(copies.dropFirst())), ([], copies), (copies, [])] {
            let shown = rows("settings", instant: instant, files: files)
            #expect(shown.filter { $0 == .command(.settings) }.count == 1, "\(shown.map(\.id))")
            #expect(Set(opened(shown)).isDisjoint(with: copies.map(\.path)), "\(shown.map(\.id))")
        }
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

// POSIX file modes only (see Quality079PrivateConfigFilesAcceptanceTests).
#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// Quality review 0.7.9, plan row 15, OUTSIDE the decided scope (a finding for the lead: drop this commit if the scope
/// stays the config folder). iCloud sync's state.json (`ICloudSync.State.defaultURL`, `CorePaths.dataDir`/iCloudSync)
/// holds a copy of every synced setting's value (`entries[key].value`: custom commands and their prompts, the words
/// hidden from AI, the apps' settings), the same text config.json holds. It is written with Foundation's atomic write,
/// 0644 under umask 022. On a Mac its folder is under ~/Library (0700), so no other account reaches it; on Linux
/// `dataDir` is $XDG_DATA_HOME/allinoneime (~/.local/share/allinoneime), whose parents are often 0755. If config.json
/// becomes 0600, its copy should not stay 0644. The other stores that hold the user's text (learned.json,
/// recent-questions.json, the suggestions store, coding packs) are already written with `writePrivate` (0600) and
/// have tests of their own.
@Suite(.serialized)
struct Quality079PrivateSyncStateAcceptanceTests {
    static func mode(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int
    }

    static func octal(_ mode: Int?) -> String { mode.map { "0" + String($0, radix: 8) } ?? "<none>" }

    /// A Mac's first sync run makes state.json with its commands in it: 0600. A 0644 one (every earlier version's) is
    /// 0600 after the next run.
    @Test func theSyncStateIsTheUsersOnly() throws {
        let world = ProbeWorld()
        let drive = world.drive("q079-private-state")
        let a = ProbeMac("q079-sA", in: world, drive: drive) { $0.customCommands = [probeCommand("private-prompt")] }
        a.sync(at: pt(1))
        let state = a.engine.stateURL
        let text = (try? String(contentsOf: state, encoding: .utf8)) ?? ""
        try #require(text.contains("do private-prompt"), "setup: state.json holds no copy of the command's prompt")
        #expect(Self.mode(state) == 0o600, "the first run made state.json \(Self.octal(Self.mode(state)))")

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: state.path)
        a.edit(at: pt(2)) { $0.customCommands.append(probeCommand("another")) }
        a.sync(at: pt(3))
        try #require(((try? String(contentsOf: state, encoding: .utf8)) ?? "").contains("do another"), "setup: the run wrote no state")
        #expect(Self.mode(state) == 0o600, "a 0644 state.json after the next run is \(Self.octal(Self.mode(state)))")
    }
}
#endif

#if !os(Windows)
import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079PrivateSyncStateAcceptanceTests {
    static func mode(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int
    }

    static func octal(_ mode: Int?) -> String { mode.map { "0" + String($0, radix: 8) } ?? "<none>" }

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

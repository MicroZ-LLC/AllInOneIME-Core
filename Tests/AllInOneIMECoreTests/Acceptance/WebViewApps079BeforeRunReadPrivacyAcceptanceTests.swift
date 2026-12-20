import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct WebViewApps079BeforeRunReadPrivacyAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests
    typealias Read = WebViewApps079RunStartReadAcceptanceTests

    static let weChat = "com.tencent.xinWeChat"
    static let other = "com.example.other"

    static let fields: [Magic.Field] = [.macReads, .unreadable]

    static func rig(_ field: Magic.Field, app: String, told: Bool?, sourceLocation: SourceLocation = #_sourceLocation) throws -> Magic.Rig {
        let rig = Magic.Rig(field, trigger: "@", input: .chinese)
        rig.host.send(.blur)
        rig.host.app = app
        rig.host.cannotTellPasswordField = told == nil
        rig.host.passwordField = told == true
        rig.host.focus()
        rig.host.send(.passwordField(told, focus: rig.host.session.fieldSession))
        try Magic.check(rig, types: .chinese, sourceLocation: sourceLocation)
        let known: InputSession.PasswordField = told == nil ? .unknown : told == true ? .yes : .no
        try #require(rig.host.session.passwordField == known && !rig.host.session.secureInputActive(),
                     "the premise, \(app): the field told \(known), secure input off", sourceLocation: sourceLocation)
        rig.host.document = "100"
        return rig
    }

    static let keys = ["0", "1", "⌫", "⌫", "⌫", "⏎", " ", "2"]

    static func reads(_ rig: Magic.Rig) -> [(key: String, reads: [SessionOutput])] {
        keys.map { key in
            let event = key == "⌫" ? Backspace.backspace : key == "⏎" ? FakeHost.enter : key == " " ? FakeHost.space
                : KeyEvent(keyCode: 0, characters: key)
            let start = rig.host.outputs.count
            rig.press(event)
            if key == "⌫", !rig.host.document.isEmpty { rig.host.document.removeLast() }
            if key == "⏎" { rig.host.document += "\n" }
            return (key, Array(rig.host.outputs[start...].filter(Read.asksTheShell)))
        }
    }

    @Test(arguments: Self.fields)
    func noReadInWeChatsFieldNotKnownToBeNone(field: Magic.Field) throws {
        let rig = try Self.rig(field, app: Self.weChat, told: nil)
        for (key, reads) in Self.reads(rig) {
            #expect(reads.isEmpty, "\(field), WeChat, the field unknown: \(String(reflecting: key)) asks the shell \(reads)")
        }
    }

    @Test(arguments: Self.fields)
    func theReadInWeChatsFieldControls(field: Magic.Field) throws {
        for (app, told) in [(Self.other, nil), (Self.weChat, true)] as [(String, Bool?)] {
            let rig = try Self.rig(field, app: app, told: told)
            for (key, reads) in Self.reads(rig) {
                #expect(reads.isEmpty, "\(field), \(app), told \(String(describing: told)): \(String(reflecting: key)) asks the shell \(reads)")
            }
        }
        let none = try Self.rig(field, app: Self.weChat, told: false)
        for (key, reads) in Self.reads(none) {
            let wanted = key == "0" ? 1 : 0, most = key == " " ? 1 : wanted
            #expect(reads.count >= wanted && reads.count <= most,
                    "\(field), WeChat, told none: \(String(reflecting: key)) asks the shell \(reads), \(wanted)…\(most) wanted")
        }
    }
}

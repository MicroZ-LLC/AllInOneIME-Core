import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum InlineAnswer079Session {
    typealias Rig = AutocompleteTests.Rig
    typealias Settings = AutocompleteTests.Settings

    static let undo = KeyEvent(keyCode: 0x06, characters: "z", charactersIgnoringModifiers: "z", modifiers: .command)
    static let delete = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}")

    static func rig(_ settings: Settings = Settings(), app: String = "com.example.editor", model: ContinuingModel? = nil,
                    store: AutocompleteStore = AutocompleteStore(), _ adjust: (inout SessionServices) -> Void = { _ in }) -> Rig {
        AutocompleteTests().rig(settings, app: app, model: model, store: store, adjust)
    }

    static func showsAndTakes(_ r: Rig, _ typed: String, _ answer: String) {
        r.host.type(typed)
        #expect(r.host.ghost == answer, "\(typed)")
        r.clock.advance(0.5)
        #expect(r.host.press(FakeHost.tab), "\(typed)")
    }

    static func notTaken(_ r: Rig, _ typed: String) -> String? {
        r.host.document = ""
        r.host.focus()
        r.host.type(typed)
        let shown = r.host.ghost
        r.host.type("x")
        return shown
    }

    static func stopSums(_ r: Rig) {
        for number in 1...10 {
            #expect(notTaken(r, "\(number)+1=") == "\(number + 1)", "answer \(number) of ten")
        }
    }
}

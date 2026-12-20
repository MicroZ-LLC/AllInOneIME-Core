import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct ReplyPageChipAcceptanceTests {
    typealias Rig = ReplyFixRig

    static let pageMarker = "quillvexpageword"
    static let pageContext = PageContext(url: "https://example.com/thread/7", title: "Marker Page",
                                         visible: "Marker Page\nCan you review the draft by Monday? \(pageMarker)")

    enum NoWindow: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case readsNothing = "the reader answers nothing"
        case refusesPrivate = "the reader refuses (private field)"
        case notAllowed = "never asked (no permission)"
        case passwordUntold = "never asked (password check unanswered)"
        var testDescription: String { rawValue }
    }

    private func chromeField(_ way: NoWindow, english: Bool) -> (Rig.Field, Locked<Int>) {
        let pageReads = Locked(initialState: 0)
        let shell = Rig.Shell(nil)
        let field = Rig.Field(shell, app: Rig.chrome, english: english) { host in
            host.cannotTellPasswordField = true
            switch way {
            case .readsNothing:
                break
            case .refusesPrivate:
                host.session.services.frontContext = { app in
                    let read = shell.reader(for: app)
                    return { @Sendable in
                        _ = read?()
                        throw FrontContextRefusal.privateField
                    }
                }
            case .notAllowed:
                host.session.services.frontContextAllowed = { false }
            case .passwordUntold:
                host.fieldReadsWait = true
            }
            host.session.services.page = { _ in
                PageSource(wake: {}, release: {}, reader: {
                    { @Sendable in
                        pageReads.withLock { $0 += 1 }
                        return Self.pageContext
                    }
                })
            }
        }
        return (field, pageReads)
    }

    private static func sentThePage(_ field: Rig.Field) -> Bool {
        Rig.prompts(field).contains { $0.contains(pageMarker) }
    }

    private static func chipNamesPage(_ field: Rig.Field) -> Bool {
        guard case let .front(.ready(context))? = field.host.composer.attachment else { return false }
        if case .page = context.source { return true }
        return false
    }

    @Test(arguments: NoWindow.allCases, Rig.Typed.both)
    func typedReplyGoesWithoutThePage(way: NoWindow, typed: Rig.Typed) async {
        let (field, _) = chromeField(way, english: typed.english)
        Rig.write(typed, in: field)
        #expect(field.host.composer.draft == "@reply " + typed.text, "\(field.host.composer.draft)")
        await field.wait(Rig.quiet)
        let chipBefore = Self.chipNamesPage(field)
        let sent = await Rig.returnAndAgain(field)
        await field.wait(Rig.quiet)
        #expect(sent, "nothing was sent: draft \(field.host.composer.draft)")
        #expect(Rig.prompts(field).first?.contains(typed.text) == true, "the typed words didn't go: \(Rig.prompts(field))")
        #expect(!Self.sentThePage(field), "the page went with no chip naming it (chip before ⏎: \(chipBefore)): \(Rig.prompts(field))")
        #expect(!Rig.sentTheWindow(field), "\(Rig.prompts(field))")
    }

    @Test(arguments: NoWindow.allCases)
    func bareReplyDoesNotSendThePage(way: NoWindow) async {
        let (field, _) = chromeField(way, english: true)
        field.pick("reply")
        #expect(field.host.composer.draft == "@reply ", "\(field.host.composer.draft)")
        field.press(FakeHost.enter)
        await field.wait(Rig.quiet)
        if field.model.requests.isEmpty, !field.host.composer.draft.isEmpty { field.press(FakeHost.enter) }
        await field.wait(Rig.quiet * 2)
        #expect(!Self.sentThePage(field), "the page went with no chip naming it: \(Rig.prompts(field))")
    }
}

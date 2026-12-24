import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct KeptDraftTests {
    final class World: @unchecked Sendable {
        var secure = false
        var now: TimeInterval = 1_000
        var valid = true
        var config: Config
        init() {
            config = .default
            config.uiLanguage = "en"
            config.setOrder([Language.chinese, .english])
        }
    }

    func host(_ world: World) -> FakeHost {
        var services = SessionServices(loadSettings: { world.config })
        services.levelOne = { .engine(FakeEngine()) }
        services.engineIsValid = { _ in world.valid }
        services.secureInputActive = { world.secure }
        services.uptime = { world.now }
        let host = FakeHost(services: services)
        host.focus()
        return host
    }

    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    @Test(arguments: ["nihao", "@q"]) func aKeptDraftNeverComesBackWhileSecureInputIsOn(_ typed: String) async {
        await inEnglish {
            let world = World()
            let host = host(world)
            host.type(typed)
            host.send(.blur)
            #expect(host.session.keepsDraft)
            world.secure = true
            host.focus()
            #expect(!host.session.keepsDraft && !host.composer.isComposing && host.panel == nil, "\(host.preedit)")
            (host.appTypesKeys, host.secure) = (true, true)
            host.type("s")
            #expect(host.document == "s", "the password field holds \(host.document.debugDescription)")
        }
    }

    @Test func aKeptDraftNeverComesBackInASecureField() async {
        await inEnglish {
            let world = World()
            let host = host(world)
            host.type("nihao")
            host.send(.blur)
            host.send(.focus(FieldInfo(app: host.app, secure: true)))
            #expect(!host.session.keepsDraft && !host.composer.isComposing && host.panel == nil)
        }
    }

    @Test func aHeldDraftShowsOnlyOnceTheShellSaysItIsTheSameField() async {
        await inEnglish {
            let host = host(World())
            host.type("nihao")
            host.send(.blur)
            host.session.holdKeptDraft()
            host.focus()
            #expect(host.session.keepsDraft && host.panel == nil && host.composer.isComposing)
            host.releaseKeptDraft()
            #expect(!host.session.keepsDraft && host.preedit == "nihao" && host.panel != nil, "\(host.preedit)")
            host.type("wo")
            #expect(host.preedit == "nihaowo" && host.document.isEmpty, "\(host.preedit)")
        }
    }

    @Test func aHeldDraftGoesWithAKeyOrACancel() async {
        await inEnglish {
            let typed = host(World())
            typed.type("nihao")
            typed.send(.blur)
            typed.session.holdKeptDraft()
            typed.focus()
            typed.type("wo")
            #expect(!typed.session.keepsDraft && typed.preedit == "wo" && typed.document.isEmpty, "\(typed.preedit)")
            typed.releaseKeptDraft()
            #expect(typed.preedit == "wo")

            let other = host(World())
            other.type("nihao")
            other.send(.blur)
            other.session.holdKeptDraft()
            other.focus()
            other.send(.cancel)
            #expect(!other.session.keepsDraft && !other.composer.isComposing && other.panel == nil && other.document.isEmpty)
            other.type("ni")
            other.send(.blur)
            other.focus()
            #expect(other.preedit == "ni", "\(other.preedit)")
        }
    }

    @Test func aKeptDraftGoesAfterTenMinutes() async {
        await inEnglish {
            let world = World()
            let recent = host(world)
            recent.type("nihao")
            recent.send(.blur)
            world.now += InputSession.keptDraftLife - 1
            recent.focus()
            #expect(recent.preedit == "nihao", "\(recent.preedit)")

            let stale = host(world)
            stale.type("nihao")
            stale.send(.blur)
            world.now += InputSession.keptDraftLife + 1
            stale.focus()
            #expect(!stale.session.keepsDraft && !stale.composer.isComposing && stale.panel == nil && stale.document.isEmpty)
        }
    }

    @Test func aModifierKeyWithNoFocusToldShowsTheKeptDraft() async {
        await inEnglish {
            let host = host(World())
            host.type("nihao")
            host.send(.blur)
            #expect(host.session.keepsDraft && host.panel == nil)
            host.modifiers(ModifierChange(key: .modifier(.option, .left), modifiers: .option, timestamp: 1))
            #expect(!host.session.keepsDraft && host.preedit == "nihao" && host.panel != nil, "\(host.preedit)")
        }
    }

    @Test(arguments: ["shift", "capsLock", "option"]) func aHeldDraftGoesBeforeAModifierKeyActs(_ way: String) async {
        await inEnglish {
            let world = World()
            if way == "capsLock" { world.config.switchKey = .capsLock }
            if way == "option" { world.config.actionKey = .optionTap }
            let host = host(world)
            host.type(way == "option" ? "@improve ok" : "nihao")
            host.send(.blur)
            host.session.holdKeptDraft()
            host.focus()
            switch way {
            case "shift":
                host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 1))
                #expect(!host.session.keepsDraft && !host.composer.isComposing, "Shift down left the held draft")
                host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: 1.1))
            case "capsLock":
                host.modifiers(ModifierChange(key: .capsLock, modifiers: .capsLock, timestamp: 1))
            default:
                host.modifiers(ModifierChange(key: .modifier(.option, .left), modifiers: [.option, .leftOption], timestamp: 1))
                #expect(!host.session.keepsDraft && !host.composer.isComposing, "Option down left the held draft")
                host.modifiers(ModifierChange(key: .modifier(.option, .left), modifiers: [], timestamp: 1.1))
            }
            #expect(!host.session.keepsDraft && !host.composer.isComposing && host.panel == nil, "\(host.preedit)")
            #expect(host.document.isEmpty && host.marked.isEmpty, "the field typed in now holds \(host.document.debugDescription)")
            host.releaseKeptDraft()
            #expect(host.panel == nil && host.document.isEmpty)
        }
    }

    @Test func aHeldDraftGoesBeforeAShiftLetGoThatBeganBeforeTheFieldWasLeft() async {
        await inEnglish {
            let host = host(World())
            host.type("nihao")
            host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 1))
            host.send(.blur)
            host.session.holdKeptDraft()
            host.focus()
            host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: 1.1))
            #expect(!host.session.keepsDraft && !host.composer.isComposing && host.document.isEmpty, "\(host.document)")
        }
    }

    @Test(arguments: [Key.ModifierKind.command, .control]) func aModifierLetGoThatDoesNothingLeavesTheDraftHeld(_ kind: Key.ModifierKind) async {
        await inEnglish {
            let host = host(World())
            host.type("nihao")
            host.send(.blur)
            host.session.holdKeptDraft()
            host.focus()
            host.modifiers(ModifierChange(key: .modifier(kind, .left), modifiers: [], timestamp: 1))
            host.modifiers(ModifierChange(key: .modifier(kind, .right), modifiers: [], timestamp: 1.1))
            #expect(host.session.keepsDraft && host.panel == nil && host.document.isEmpty)
            host.releaseKeptDraft()
            #expect(host.preedit == "nihao", "\(host.preedit)")
        }
    }

    @Test(arguments: ["secure", "field", "anywhere"], [true, false])
    func aKeptDraftNeverGoesIntoAPasswordFieldToldWithTheKey(_ way: String, key: Bool) async {
        await inEnglish {
            let world = World()
            let host = host(world)
            host.type("nihao")
            host.send(.blur)
            #expect(host.session.keepsDraft)
            host.appTypesKeys = true
            var context = host.context
            switch way {
            case "secure": context.secure = true
            case "field": context.field = FieldInfo(app: host.app, secure: true)
            default: world.secure = true
            }
            if key {
                _ = host.press(KeyEvent(keyCode: 0, characters: "s"), with: context)
            } else {
                host.send(.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 1), context))
                host.send(.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: 1.1), context))
            }
            #expect(!host.session.keepsDraft && !host.preedit.contains("nihao"), "\(host.preedit)")
            #expect(!host.document.contains("nihao") && !host.document.contains("你"), "the password field holds \(host.document.debugDescription)")
        }
    }

    @Test func aKeptDraftGoesBeforeASecureFocusIsTaken() async {
        await inEnglish {
            let world = World()
            let host = host(world)
            host.type("nihao")
            host.send(.blur)
            world.secure = true
            host.send(.focus(FieldInfo(app: host.app)))
            #expect(!host.session.keepsDraft && !host.composer.isComposing && host.panel == nil && host.document.isEmpty)
        }
    }

    @Test func librimeDeployedAgainWhileADraftIsKeptLeavesNothingComposed() async {
        await inEnglish {
            let world = World()
            let host = host(world)
            host.type("nihao")
            host.send(.blur)
            world.valid = false
            host.focus()
            world.valid = true
            #expect(host.composer.phase == .idle && !host.composer.isComposing, "\(host.composer.phase)")
            #expect(host.panel == nil && host.document.isEmpty)
            host.type("wo")
            #expect(host.preedit == "wo", "\(host.preedit)")
        }
    }

    @Test func aCommandsDraftStaysWhenLibrimeIsDeployedAgain() async {
        await inEnglish {
            let world = World()
            let host = host(world)
            host.composer.setInputMode(.english)
            host.type("@improve ok")
            host.send(.blur)
            world.valid = false
            host.focus()
            world.valid = true
            #expect(host.preedit == "improve › ok" && host.composer.phase == .drafting, "\(host.preedit)")
        }
    }
}

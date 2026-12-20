import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum SettingsV2Apps {
    static let slack = "com.tinyspeck.slackmacgap"
    static let mail = "com.apple.mail"
    static let notes = "com.apple.Notes"
    static let terminal = "com.apple.Terminal"
    static let xcode = "com.apple.dt.Xcode"

    static let names = [slack: "Slack", mail: "Mail", notes: "Notes", terminal: "Terminal", xcode: "Xcode"]

    static func name(_ app: String) -> String? {
        names.first { $0.key.caseInsensitiveCompare(app) == .orderedSame }?.value
    }
}

final class SettingsV2World {
    let world: SuggestionsWorld
    let folder: URL
    let autocomplete = AutocompleteStore()
    let temperature = TemperatureSupport(file: nil)
    private(set) var learned: LearnedStore
    private(set) var fields: [SuggestionsField] = []
    private var focused: SuggestionsField?

    init(_ inputs: [Language] = [.chinese, .english]) {
        world = SuggestionsWorld(input: inputs[0])
        world.config.setOrder(inputs)
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("settings-v2-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        learned = LearnedStore(file: folder.appendingPathComponent("learned.json"), autocomplete: autocomplete, temperature: temperature)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    var config: Config {
        get { world.config }
        set { world.config = newValue }
    }

    var file: URL { folder.appendingPathComponent("learned.json") }

    func addCode() throws {
        world.addCode("python", packs: [try SuggestionsCodingPacksTests.shipped("python")])
    }

    @discardableResult
    func field(_ app: String) -> SuggestionsField {
        focused?.host.send(.blur)
        let learned = self.learned, autocomplete = self.autocomplete
        let field = world.field(app: app) { services in
            services.learned = learned
            services.autocomplete = autocomplete
            services.appName = SettingsV2Apps.name
        }
        fields.append(field)
        focused = field
        return field
    }

    @discardableResult
    func corrected(_ app: String, taps: Int = 1) -> SuggestionsField {
        let field = field(app)
        field.correct(taps: taps)
        return field
    }

    @discardableResult
    func used(_ app: String) -> SuggestionsField {
        let field = field(app)
        field.type("ok ")
        return field
    }

    func startingInput(_ app: String) -> Input { field(app).host.composer.input }

    func relaunch() {
        focused?.host.send(.blur)
        focused?.host.send(.close)
        focused = nil
        learned.flush()
        learned = LearnedStore(file: file, autocomplete: autocomplete, temperature: temperature)
    }

    var said: [String] { fields.flatMap(Self.said) }

    static func said(_ field: SuggestionsField) -> [String] {
        var said: [String] = [], up: String?
        for output in field.host.outputs {
            switch output {
            case let .notice(text), let .noticeElsewhere(text, _, _):
                if text != up { said.append(text) }
                up = text
            case let .panel(model):
                if let detail = model?.detail, detail != up { said.append(detail) }
                up = model?.detail
            default:
                break
            }
        }
        return said
    }

    func items() -> [LearnedItem] { learned.items(appName: SettingsV2Apps.name) }

    func learnedInput(_ app: String) -> Input? {
        for item in items() {
            if case let .startingInput(learnedApp, input) = item.kind, learnedApp.caseInsensitiveCompare(app) == .orderedSame { return input }
        }
        return nil
    }
}

extension SuggestionsField {
    func correct(taps: Int = 1) {
        for _ in 0..<taps { tapShift() }
        type("ok ")
    }
}

private let chinese = Input.language(.chinese)
private let english = Input.language(.english)
private let french = Input.language(.french)

@Suite(.serialized, SuggestionsOneAtATime())
struct SettingsV2LearningAcceptanceTests {
    typealias Apps = SettingsV2Apps

    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    @Test func twoFieldsInARowSwitchedBeforeTypingTeachTheApp() async throws {
        await inEnglish {
            let world = SettingsV2World()
            #expect(world.startingInput(Apps.slack) == chinese, "the default input (the first chip) before anything is learned")
            world.corrected(Apps.slack)
            world.corrected(Apps.slack)
            #expect(world.startingInput(Apps.slack) == english)
            #expect(world.startingInput(Apps.slack) == english, "from then on")
            #expect(world.startingInput(Apps.mail) == chinese, "another app as before")
        }
    }

    @Test func oneFieldSwitchedIsNotEnough() async throws {
        await inEnglish {
            let world = SettingsV2World()
            world.corrected(Apps.slack)
            #expect(world.startingInput(Apps.slack) == chinese)
            #expect(world.learnedInput(Apps.slack) == nil, "\(world.items())")
            #expect(world.said.filter { $0.contains("Slack") }.isEmpty, "\(world.said)")
        }
    }

    @Test func switchesAfterTypingTeachNothing() async throws {
        await inEnglish {
            let world = SettingsV2World()
            let first = world.field(Apps.slack)
            first.type("ni")
            first.tapShift()
            first.type("ok ")
            let second = world.field(Apps.slack)
            second.type("nihao ")
            second.tapShift()
            second.type("ok ")
            #expect(world.startingInput(Apps.slack) == chinese)
            #expect(world.learnedInput(Apps.slack) == nil, "\(world.items())")
        }
    }

    @Test func aSwitchAfterTypingDoesntBreakTheStreak() async throws {
        await inEnglish {
            let world = SettingsV2World()
            world.corrected(Apps.slack)
            let between = world.field(Apps.slack)
            between.type("wo ")
            between.tapShift()
            between.type("ok ")
            world.corrected(Apps.slack)
            #expect(world.startingInput(Apps.slack) == english)
        }
    }

    @Test func beforeTypingCountsFromTheFocusNotFromAnEmptyField() async throws {
        await inEnglish {
            let world = SettingsV2World()
            for _ in 0..<2 {
                let field = world.field(Apps.slack)
                field.host.document = "Dear team, "
                field.press(SuggestionKeys.left)
                field.correct()
            }
            #expect(world.startingInput(Apps.slack) == english)
        }
    }

    @Test func aFieldUsedWithoutASwitchDoesntBreakTheStreak() async throws {
        await inEnglish {
            let world = SettingsV2World()
            world.corrected(Apps.slack)
            world.used(Apps.slack)
            world.used(Apps.slack)
            world.corrected(Apps.slack)
            #expect(world.startingInput(Apps.slack) == english)
        }
    }

    @Test func aSwitchToAnotherInputRestartsTheStreak() async throws {
        await inEnglish {
            let world = SettingsV2World([.chinese, .english, .french])
            world.corrected(Apps.slack, taps: 1)
            world.corrected(Apps.slack, taps: 2)
            world.corrected(Apps.slack, taps: 1)
            let fourth = world.field(Apps.slack)
            #expect(fourth.host.composer.input == chinese, "EN, FR, EN: nothing learned")
            fourth.correct(taps: 1)
            #expect(world.startingInput(Apps.slack) == english)
        }
    }

    @Test func aFieldIsCorrectedToTheInputItWasLeftIn() async throws {
        await inEnglish {
            let world = SettingsV2World([.chinese, .english, .french])
            world.corrected(Apps.mail, taps: 2)
            world.corrected(Apps.mail, taps: 2)
            #expect(world.startingInput(Apps.mail) == french)
        }
    }

    @Test func eachAppHasItsOwnStreak() async throws {
        await inEnglish {
            let world = SettingsV2World()
            world.corrected(Apps.slack)
            world.corrected(Apps.mail)
            world.corrected(Apps.mail)
            #expect(world.startingInput(Apps.mail) == english, "Mail: twice in a row")
            #expect(world.startingInput(Apps.slack) == chinese, "Slack: once, Mail's fields don't count for it")
            world.corrected(Apps.slack)
            #expect(world.startingInput(Apps.slack) == english, "Slack: twice, Mail's fields didn't break it")
        }
    }

    @Test func codeIsLearnedLikeALanguage() async throws {
        try await inEnglish {
            let world = SettingsV2World([.english])
            try world.addCode()
            #expect(world.config.inputs == [english, .code])
            world.corrected(Apps.notes)
            world.corrected(Apps.notes)
            let field = world.field(Apps.notes)
            #expect(field.host.composer.input == .code && field.host.composer.coding)
            #expect(world.startingInput(Apps.slack) == english)
            #expect(world.learnedInput(Apps.notes) == .code, "\(world.items())")
        }
    }

    @Test func theGlobalDefaultIsNeverLearned() async throws {
        await inEnglish {
            let world = SettingsV2World()
            let before = world.config
            for app in [Apps.slack, Apps.mail, Apps.notes, Apps.xcode] {
                world.corrected(app)
                world.corrected(app)
            }
            #expect(world.config == before)
            #expect(world.config.inputLanguages == [.chinese, .english] && world.config.defaultInput == .chinese)
            #expect(world.startingInput(Apps.terminal) == chinese)
            #expect(world.startingInput(Apps.slack) == english)
        }
    }

    @Test(arguments: ["en", "zh"])
    func whatIsLearnedIsSaidOnce(_ language: String) async throws {
        await withInterfaceLanguage(language) {
            let world = SettingsV2World()
            world.config.uiLanguage = language
            world.corrected(Apps.slack)
            let saidEarly = SettingsV2World.said(world.fields[0]).filter { $0.contains("Slack") }
            #expect(saidEarly.isEmpty, "nothing learned yet")
            world.corrected(Apps.slack)
            let next = world.field(Apps.slack)
            let saidByThen = world.said.filter { $0.contains("Slack") }
            #expect(saidByThen.count == 1, "\(world.said)")
            if language == "en" {
                #expect(saidByThen.first?.contains("English") == true, "\(saidByThen)")
            } else {
                #expect(saidByThen.first?.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } == true,
                        "in Chinese: \(saidByThen)")
            }
            next.type("ok ")
            world.used(Apps.slack)
            world.used(Apps.slack)
            #expect(world.said.filter { $0.contains("Slack") }.count == 1, "\(world.said)")
        }
    }

    @Test func theLearnedInputThenTheAppsOwnThenTheDefault() async throws {
        try await inEnglish {
            let world = SettingsV2World([.chinese, .english, .french])
            world.config.changeProfile(for: Apps.slack) { $0.inputLanguage = .english }
            let profiles = world.config.appProfiles
            #expect(world.startingInput(Apps.slack) == english, "the app's own")
            #expect(world.startingInput(Apps.mail) == chinese, "the default")
            world.corrected(Apps.slack)
            world.corrected(Apps.slack)
            #expect(world.startingInput(Apps.slack) == french, "learned, over the app's own")
            #expect(world.config.appProfiles == profiles, "the app's own stays in the settings as it was")
            let item = try #require(world.items().first { $0.kind == .startingInput(app: Apps.slack, input: french) }, "\(world.items())")
            world.learned.forget(item)
            #expect(world.startingInput(Apps.slack) == english, "forgotten: the app's own again")
            world.config.removePreviousAppSettings(for: Apps.slack)
            #expect(world.startingInput(Apps.slack) == chinese, "that removed: the default")
        }
    }

    @Test func learningTheDefaultInputOverridesTheAppsOwn() async throws {
        await inEnglish {
            let world = SettingsV2World()
            world.config.changeProfile(for: Apps.mail) { $0.inputLanguage = .english }
            world.corrected(Apps.mail)
            world.corrected(Apps.mail)
            #expect(world.startingInput(Apps.mail) == chinese)
            #expect(world.config.profile(for: Apps.mail)?.inputLanguage == .english, "the settings as they were")
        }
    }

    @Test func aLearnedInputNoLongerAmongTheInputsIsPassedOver() async throws {
        await inEnglish {
            let world = SettingsV2World([.chinese, .english, .french])
            world.corrected(Apps.slack, taps: 2)
            world.corrected(Apps.slack, taps: 2)
            #expect(world.startingInput(Apps.slack) == french)
            world.config.setOrder([Language.chinese, .english])
            #expect(world.startingInput(Apps.slack) == chinese)
            world.config.changeProfile(for: Apps.slack) { $0.inputLanguage = .english }
            #expect(world.startingInput(Apps.slack) == english)
        }
    }

    @Test func aForgottenAppLearnsAgainTwiceInARow() async throws {
        try await inEnglish {
            let world = SettingsV2World()
            world.corrected(Apps.slack)
            world.corrected(Apps.slack)
            let item = try #require(world.items().first { $0.kind == .startingInput(app: Apps.slack, input: english) }, "\(world.items())")
            #expect(item.text.contains("Slack") && item.text.contains("English"), "\(item.text)")
            world.learned.forget(item)
            #expect(world.learnedInput(Apps.slack) == nil)
            #expect(world.startingInput(Apps.slack) == chinese)
            world.corrected(Apps.slack)
            #expect(world.startingInput(Apps.slack) == chinese, "once after Forget is not enough")
            world.corrected(Apps.slack)
            #expect(world.startingInput(Apps.slack) == english)
        }
    }

    @Test func forgetAllForgetsTheStreaks() async throws {
        await inEnglish {
            let world = SettingsV2World()
            world.corrected(Apps.slack)
            world.learned.forgetAll()
            world.corrected(Apps.slack)
            #expect(world.startingInput(Apps.slack) == chinese)
            world.corrected(Apps.slack)
            #expect(world.startingInput(Apps.slack) == english)
        }
    }

    @Test func whatIsLearnedIsInTheLocalStoreNotTheConfigNorTheSyncedDocument() async throws {
        await inEnglish {
            let world = SettingsV2World()
            world.config.changeProfile(for: Apps.mail) { $0.noAI = true }
            let config = world.config
            let synced = ICloudSync.values(of: config, in: Set(ICloudSync.Category.allCases))
            world.corrected(Apps.slack)
            world.corrected(Apps.slack)
            world.corrected(Apps.mail)
            world.corrected(Apps.mail)
            #expect(world.startingInput(Apps.slack) == english && world.startingInput(Apps.mail) == english)
            #expect(world.config == config)
            #expect(ICloudSync.values(of: world.config, in: Set(ICloudSync.Category.allCases)) == synced)
            let store = LearnedStore.defaultURL.standardizedFileURL.path
            #expect(store.hasPrefix(CorePaths.dataDir.standardizedFileURL.path + "/"), "\(store)")
            #expect(store != Config.defaultURL.standardizedFileURL.path)
            #expect(!store.hasPrefix(CorePaths.configDir.standardizedFileURL.path + "/"))
            #expect(!store.hasPrefix(ICloudSyncFolder.iCloudDriveRoot().standardizedFileURL.path + "/"))
        }
    }

    @Test func theStoreKeepsNoTextTyped() async throws {
        try await inEnglish {
            let world = SettingsV2World()
            for _ in 0..<2 {
                let field = world.field(Apps.slack)
                field.tapShift()
                field.type("zebrafinch quokka ")
            }
            let other = world.used(Apps.mail)
            other.type("nihao ")
            world.relaunch()
            let data = try Data(contentsOf: world.file)
            let text = String(decoding: data, as: UTF8.self)
            #expect(!data.isEmpty)
            for typed in ["zebrafinch", "quokka", "nihao", "你好"] {
                #expect(!text.contains(typed), "\(typed) in \(text)")
            }
            #expect(world.startingInput(Apps.slack) == english, "the file has what was learned")
        }
    }

    @Test func whatIsLearnedAndTheStreaksOutlastALaunch() async throws {
        await inEnglish {
            let world = SettingsV2World()
            world.corrected(Apps.slack)
            world.corrected(Apps.slack)
            world.corrected(Apps.mail)
            world.relaunch()
            #expect(world.startingInput(Apps.slack) == english)
            #expect(world.startingInput(Apps.mail) == chinese)
            world.corrected(Apps.mail)
            #expect(world.startingInput(Apps.mail) == english, "the streak begun before the launch")
        }
    }

    func learnEverything(_ world: SettingsV2World) {
        world.corrected(Apps.slack)
        world.corrected(Apps.slack)
        world.autocomplete.learn { learning in
            for _ in 0..<Autocomplete.Learning.window { _ = learning.record(false, in: Apps.mail) }
        }
        world.learned.turnTyposOff(in: Apps.terminal)
        for n in 1...42 { world.learned.recordPick(SuggestionPick(plugin: "github", source: "issues", match: "#\(1000 + n)")) }
        world.temperature.remember(.anthropic, model: "claude-reasoning-test")
    }

    @Test func theLearnedListHasARowForEachThingLearned() async throws {
        await inEnglish {
            let world = SettingsV2World()
            #expect(world.items().isEmpty)
            learnEverything(world)
            #expect(world.autocomplete.stopped(in: Apps.mail) && world.learned.typosOff(in: Apps.terminal))
            let items = world.items()
            #expect(items.count == 5, "\(items)")
            func row(_ kind: (LearnedItem.Kind) -> Bool) -> String? { items.first { kind($0.kind) }?.text }
            let slack = row { $0 == .startingInput(app: Apps.slack, input: english) }
            #expect(slack?.contains("Slack") == true && slack?.contains("English") == true, "\(items)")
            let mail = row { if case let .autocompleteStopped(app) = $0 { app.caseInsensitiveCompare(Apps.mail) == .orderedSame } else { false } }
            #expect(mail?.contains("Mail") == true && mail?.contains("Autocomplete") == true, "\(items)")
            let terminal = row { if case let .typosOff(app) = $0 { app.caseInsensitiveCompare(Apps.terminal) == .orderedSame } else { false } }
            #expect(terminal?.contains("Terminal") == true, "\(items)")
            #expect(row { $0 == .pickedRows(count: 42) }?.contains("42") == true, "\(items)")
            #expect(row { $0 == .noTemperature(provider: .anthropic, model: "claude-reasoning-test") }?.contains("claude-reasoning-test") == true,
                    "\(items)")
        }
    }

    @Test func forgetForgetsEachWhereItIsKept() async throws {
        await inEnglish {
            let world = SettingsV2World()
            learnEverything(world)
            #expect(world.items().count == 5, "\(world.items())")
            var on = world.config
            on.autocomplete = true
            for item in world.items() {
                let others = world.items().filter { $0 != item }
                world.learned.forget(item)
                let left = world.items()
                #expect(left.count == others.count && others.allSatisfy(left.contains), "\(item) forgotten alone: \(left)")
                switch item.kind {
                case .startingInput:
                    #expect(world.startingInput(Apps.slack) == chinese)
                case .autocompleteStopped:
                    #expect(!world.autocomplete.stopped(in: Apps.mail))
                    #expect(Autocomplete.isOn(in: Apps.mail, config: on, stopped: world.autocomplete.stopped(in: Apps.mail)))
                case .typosOff:
                    #expect(!world.learned.typosOff(in: Apps.terminal))
                case .pickedRows:
                    #expect(world.learned.picks.isEmpty)
                case .noTemperature:
                    #expect(world.temperature.models.isEmpty)
                }
            }
            #expect(world.items().isEmpty)
        }
    }

    @Test func forgetAllForgetsEverything() async throws {
        await inEnglish {
            let world = SettingsV2World()
            learnEverything(world)
            #expect(world.items().count == 5, "\(world.items())")
            world.learned.forgetAll()
            #expect(world.items().isEmpty)
            #expect(world.startingInput(Apps.slack) == chinese)
            #expect(!world.autocomplete.stopped(in: Apps.mail) && !world.learned.typosOff(in: Apps.terminal))
            #expect(world.learned.picks.isEmpty && world.temperature.models.isEmpty)
        }
    }

    @Test func whatIsForgottenStaysForgottenAfterALaunch() async throws {
        await inEnglish {
            let world = SettingsV2World()
            learnEverything(world)
            world.relaunch()
            #expect(world.items().count == 5, "kept across the launch: \(world.items())")
            world.learned.forgetAll()
            world.relaunch()
            #expect(world.items().isEmpty, "\(world.items())")
            #expect(world.startingInput(Apps.slack) == chinese)
        }
    }
}

import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct RealPrograms: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> RealPrograms? { testCase == nil ? nil : self }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        var platform = Platform.current
        #if os(Windows)
        platform.processes = WindowsProcessLauncher()
        #else
        platform.processes = FoundationProcessLauncher()
        #endif
        try await Platform.$override.withValue(platform) { try await function() }
    }
}

@Suite(MemorySecrets(), RealPrograms())
struct SourceSettingsTests {
    private struct Repository {
        let folder: URL
        let git = GitProgram()

        init(_ root: URL, bundles: [String]) async throws {
            folder = root.appendingPathComponent("repository", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try await run("init", "-q", "-b", "main")
            for bundle in bundles { try write(bundle, command: "hello") }
            try await commit("first")
        }

        var url: String { "file://" + (folder.path.hasPrefix("/") ? "" : "/") + folder.path }

        func run(_ arguments: String...) async throws {
            let own = ["-c", "user.name=Example", "-c", "user.email=example@example.com", "-c", "commit.gpgsign=false"]
            let result = try await git.run(own + arguments, in: folder)
            #expect(result.status == 0, "\(arguments): \(result.errors)")
        }

        func write(_ bundle: String, command: String) throws {
            let place = bundle.isEmpty ? folder : folder.appendingPathComponent(bundle, isDirectory: true)
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            let name = bundle.isEmpty ? "tools" : bundle
            let manifest = #"{"schemaVersion": 1, "name": "\#(name)", "title": "Title of \#(name)", "snippets": [{"name": "\#(command)", "text": "Hi"}]}"#
            try Data(manifest.utf8).write(to: place.appendingPathComponent(ExtensionBundle.manifestName))
        }

        func commit(_ subject: String) async throws {
            try await run("add", "-A")
            try await run("commit", "-q", "-m", subject)
        }
    }

    private func rig(_ bundles: [String] = [""]) async throws -> (SettingsRig, Repository) {
        let (rig, root) = (try SettingsRig(), TestScratch.temporary("sources-\(UUID().uuidString)", isDirectory: true))
        #expect(rig.field("extensions.sources") == nil, "no host that has git")
        rig.service.sources = SourceSettings(root: rig.service.extensionSourcesFolder, reveal: { _ in nil })
        return (rig, try await Repository(root, bundles: bundles))
    }

    private func wait(_ what: Comment, _ until: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(60)
        while !until(), .now < end { try await Task.sleep(for: .milliseconds(20)) }
        #expect(until(), what)
    }

    private func send(_ rig: SettingsRig, _ name: String, _ item: String? = nil, field: String = "extensions.sources") async -> SettingsProblem? {
        SettingsRig.problem(await rig.service.perform(SettingsAction(field: field, name: name, item: item)))
    }

    private func add(_ rig: SettingsRig, _ value: [String: AIConfig.JSONValue]) async -> SettingsProblem? {
        SettingsRig.problem(await rig.service.perform(SettingsAction(field: "extensions.sources", name: "add", value: .object(value))))
    }

    private func draft(_ rig: SettingsRig) -> SettingsDocument.Field? { rig.field("extensions.source") }

    private func source(_ rig: SettingsRig) -> SettingsDocument.Item? { rig.field("extensions.sources")?.items?.first }

    private func addTrusted(_ rig: SettingsRig, _ repository: Repository) async throws {
        #expect(await add(rig, ["url": .string(repository.url)]) == nil)
        try await wait("reviewed") { draft(rig)?.actions == ["source.enable", "dismiss"] }
        #expect(await send(rig, "source.enable", field: "extensions.source") == nil)
    }

    @Test func aSourceIsReviewedThenEnabledThenUpdated() async throws {
        let (rig, repository) = try await rig()
        #expect(rig.field("extensions.sources")?.schema?.map(\.id) == ["url", "branch", "path", "pin"])
        #expect(await add(rig, ["url": .string(repository.url)]) == nil)
        try await wait("reviewed") { draft(rig)?.actions == ["source.enable", "dismiss"] }
        #expect(draft(rig)?.label.contains("isn't signed") == true && draft(rig)?.items?.map(\.title) == ["Title of tools", "@hello · Insert text"])
        #expect(try rig.config().extensionSources.isEmpty && source(rig) == nil, "nothing is added before Enable")

        #expect(await send(rig, "source.enable", field: "extensions.source") == nil)
        #expect(try rig.config().extensionSources.map(\.url) == [repository.url] && draft(rig) == nil)
        #expect(source(rig)?.title == "Title of tools" && source(rig)?.detail?.contains("Loaded: @hello") == true)
        #expect(await add(rig, ["url": .string(repository.url)])?.message == "This source is already added.")

        try repository.write("", command: "goodbye")
        try await repository.commit("Another command")
        #expect(await send(rig, "source.check", repository.url) == nil)
        try await wait("found") { rig.field("extensions.sources")?.text == "1 update" }
        #expect(source(rig)?.actions?.first == "source.update" && source(rig)?.detail?.contains("Another command — Example") == true)
        #expect(source(rig)?.detail?.contains("@goodbye") == false)
        #expect(await send(rig, "source.update", repository.url) == nil)
        try await wait("updated") { source(rig)?.detail?.contains("Loaded: @goodbye") == true }
        #expect(rig.field("extensions.sources")?.text == nil)
    }

    @Test func aPinnedSourceStaysAndARemovedOneIsGone() async throws {
        let (rig, repository) = try await rig()
        try await addTrusted(rig, repository)
        #expect(await send(rig, "source.pin", repository.url) == nil)
        try await wait("pinned") { (try? rig.config().extensionSources.first?.pin) != nil }
        #expect(source(rig)?.actions?.contains("source.check") == false && source(rig)?.detail?.contains("pinned to") == true)
        #expect(rig.set(SettingsSchema.sourceField("pin", repository.url), .string("no-such-tag")) == nil)
        try await wait("refused") { rig.field("extensions.sources")?.status?.hasPrefix("The pin wasn't changed") == true }
        #expect(rig.set(SettingsSchema.sourceField("pin", repository.url), .string("")) == nil)
        try await wait("followed again") { (try? rig.config().extensionSources.first?.pin) == .some(nil) }

        #expect(await send(rig, "delete", repository.url) == nil)
        #expect(try rig.config().extensionSources.isEmpty && rig.config().extensionFolders.isEmpty && source(rig) == nil)
        let clone = ExtensionSources.cloneFolder(for: repository.url, root: rig.service.extensionSourcesFolder)
        #expect(!FileManager.default.fileExists(atPath: clone.path))
    }

    @Test func aCheckedSourceIsPinnedToWhereItIsAndToAnOlderCommit() async throws {
        let (rig, repository, added) = try await addedBeforeAnotherCommand()
        let sources = try #require(rig.service.sources), first = try #require(sources.statuses()[added.url]?.commit)
        #expect(await send(rig, "source.check", repository.url) == nil)
        try await wait("found") { rig.field("extensions.sources")?.text == "1 update" && !sources.isBusy(added) }
        #expect(await send(rig, "source.update", repository.url) == nil)
        try await wait("updated") { source(rig)?.detail?.contains("Loaded: @goodbye") == true && !sources.isBusy(added) }
        let checked = sources.statuses()[added.url]?.checked
        try await Task.sleep(for: .seconds(1))
        #expect(await send(rig, "source.check", repository.url) == nil)
        try await wait("checked") { sources.statuses()[added.url]?.checked != checked && !sources.isBusy(added) }
        #expect(await send(rig, "source.pin", repository.url) == nil)
        try await wait("pinned") { (try? rig.config().extensionSources.first?.pin) != nil && !sources.isBusy(added) }
        #expect(rig.set(SettingsSchema.sourceField("pin", repository.url), .string(String(first.prefix(12)))) == nil)
        try await wait("older") { source(rig)?.detail?.contains("Loaded: @hello") == true }
        #expect(rig.field("extensions.sources")?.status == nil)
    }

    @Test func aPinnedSourceIsNotUpdatedBecauseAnotherOneCanBe() async throws {
        let (rig, repository, added) = try await addedBeforeAnotherCommand()
        let sources = try #require(rig.service.sources), other = ExtensionSource(url: added.url + "-other", pin: "abc")
        sources.check(added)
        try await wait("checked") { sources.statuses()[added.url]?.updates.isEmpty == false && !sources.isBusy(added) }
        rig.service.store.config.extensionSources.append(other)
        rig.service.store.save()
        #expect(source(rig)?.actions?.contains("source.update") == true)
        #expect(await send(rig, "source.update", other.url)?.code == .notChangeable)
        #expect(!sources.isBusy(other) && repository.url == added.url)
    }

    @Test func oneOfSeveralBundlesIsPicked() async throws {
        let (rig, repository) = try await rig(["one", "two"])
        #expect(await add(rig, ["url": .string(repository.url)]) == nil)
        try await wait("listed") { draft(rig)?.items?.count == 2 }
        #expect(draft(rig)?.items?.map(\.id) == ["one", "two"])
        #expect(await send(rig, "source.choose", "two", field: "extensions.source") == nil)
        try await wait("reviewed") { draft(rig)?.items?.first?.title == "Title of two" }
        #expect(await send(rig, "dismiss", field: "extensions.source") == nil)
        #expect(draft(rig) == nil)
        let staging = rig.service.extensionSourcesFolder.appendingPathComponent(".staging")
        #expect(!FileManager.default.fileExists(atPath: staging.path), "what was cloned for a look is gone")
    }

    @Test func theBundlePickedLastIsTheOneReviewed() async throws {
        let (rig, repository) = try await rig(["one", "two"])
        #expect(await add(rig, ["url": .string(repository.url)]) == nil)
        try await wait("listed") { draft(rig)?.items?.count == 2 }
        let sources = try #require(rig.service.sources)
        sources.choose("one")
        sources.choose("two")
        try await wait("reviewed") { draft(rig)?.items?.first?.title == "Title of two" }
        try await Task.sleep(for: .milliseconds(200))
        #expect(draft(rig)?.items?.first?.title == "Title of two")
    }

    @Test func aBadAddressOrNoRepositorySaysWhy() async throws {
        let (rig, repository) = try await rig()
        #expect(await add(rig, ["url": .string("http://example.com/a.git")])?.message == "Plain http:// isn't used: use https:// or ssh.")
        #expect(await add(rig, ["url": .string("https://me:secret@example.com/a.git")])?.message.contains("credential helper") == true)
        #expect(await add(rig, ["url": .string(repository.url + "-missing")]) == nil)
        try await wait("failed") { draft(rig)?.actions == ["retry", "dismiss"] }
        #expect(draft(rig)?.status?.isEmpty == false && draft(rig)?.help?.contains("git ls-remote") == true)
        let missing = URL(fileURLWithPath: repository.folder.path + "-missing")
        try FileManager.default.copyItem(at: repository.folder, to: missing)
        #expect(await send(rig, "retry", field: "extensions.source") == nil)
        try await wait("reviewed") { draft(rig)?.actions == ["source.enable", "dismiss"] }
    }

    @Test func aFolderNobodyReviewedIsNotLoaded() async throws {
        let (rig, repository) = try await rig()
        try await addTrusted(rig, repository)
        let root = rig.service.extensionSourcesFolder
        #expect(ExtensionSourceFolders().folders(try rig.config(), root: root).count == 1)
        try FileManager.default.removeItem(at: root.appendingPathComponent(ExtensionSources.statusFileName))
        #expect(ExtensionSourceFolders().folders(try rig.config(), root: root).isEmpty)
        #expect(source(rig)?.actions == ["source.review", "delete"])
    }

    private struct GitThatWaits: GitRunning {
        let held: Locked<Bool>

        func run(_ arguments: [String], in directory: URL?) async throws -> GitResult {
            while held.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(10)) }
            return try await GitProgram().run(arguments, in: directory)
        }
    }

    @Test func pinningWhileSomethingElseRunsIsSaidAndChangesNothing() async throws {
        let (rig, repository) = try await rig()
        try await addTrusted(rig, repository)
        let held = Locked(initialState: true)
        let sources = SourceSettings(
            root: rig.service.extensionSourcesFolder, git: { _ in GitThatWaits(held: held) }, reveal: { _ in nil })
        rig.service.sources = sources
        let source = try #require(try rig.config().extensionSources.first)
        sources.check(source)
        try await wait("checking") { sources.isBusy(source) }
        sources.pin(source, to: "main")
        try await wait("said") { sources.trouble != nil }
        #expect(rig.field("extensions.sources")?.status?.contains("busy") == true)
        held.withLock { $0 = false }
        try await wait("checked") { !sources.isBusy(source) }
        #expect(try rig.config().extensionSources.first?.pin == nil)
    }

    @Test func enablingWaitsForWhatRunsOnTheSource() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let held = Locked(initialState: false)
        let sources = SourceSettings(
            root: rig.service.extensionSourcesFolder, git: { _ in GitThatWaits(held: held) }, reveal: { _ in nil })
        rig.service.sources = sources
        sources.review(added)
        try await wait("reviewed") { draft(rig)?.actions == ["source.enable", "dismiss"] }
        held.withLock { $0 = true }
        sources.check(added)
        try await wait("checking") { sources.isBusy(added) }
        #expect(await send(rig, "source.enable", field: "extensions.source")?.message.contains("busy") == true)
        #expect(draft(rig) != nil && source(rig)?.detail?.contains("Loaded: @hello") == true)
        held.withLock { $0 = false }
        try await wait("checked") { !sources.isBusy(added) }
        #expect(await send(rig, "source.enable", field: "extensions.source") == nil)
        #expect(source(rig)?.detail?.contains("Loaded: @goodbye") == true && !sources.isBusy(added))
    }

    @Test(arguments: ["removed", "pinned", "another branch", "another path"])
    func aReviewOfASourceThatChangedSinceIsNotEnabled(_ change: String) async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let sources = try #require(rig.service.sources)
        sources.review(added)
        try await wait("reviewed") { draft(rig)?.actions == ["source.enable", "dismiss"] }
        switch change {
        case "removed": #expect(await send(rig, "delete", added.url) == nil)
        case "pinned":
            #expect(await send(rig, "source.pin", added.url) == nil)
            try await wait("pinned") { (try? rig.config().extensionSources.first?.pin) != nil && !sources.isBusy(added) }
        case "another branch": rig.service.store.config.extensionSources[0].branch = "other"
        default: rig.service.store.config.extensionSources[0].path = "other"
        }
        rig.service.store.save()
        let before = try rig.config().extensionSources
        #expect(await send(rig, "source.enable", field: "extensions.source") != nil)
        #expect(try rig.config().extensionSources == before && draft(rig) == nil)
    }

    private struct GitOfSeveral: GitRunning {
        let fetched: @Sendable () -> Void

        func run(_ arguments: [String], in directory: URL?) async throws -> GitResult {
            if arguments.contains("fetch") { fetched() }
            return try await GitProgram().run(arguments, in: directory)
        }
    }

    @Test func aSourceWhoseChecksAreTurnedOffMeanwhileIsNotChecked() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let fetches = Locked(initialState: 0), other = ExtensionSource(url: added.url + "-other"), service = rig.service
        let git = GitOfSeveral {
            fetches.withLock { $0 += 1 }
            _ = service.sources?.access?.change { config in
                for index in config.extensionSources.indices { config.extensionSources[index].autoCheck = false }
            }
        }
        let sources = SourceSettings(root: rig.service.extensionSourcesFolder, git: { _ in git }, reveal: { _ in nil })
        rig.service.sources = sources
        let clones = [added, other].map { ExtensionSources.cloneFolder(for: $0.url, root: sources.root) }
        try FileManager.default.copyItem(at: clones[0], to: clones[1])
        var status = try #require(sources.statuses()[added.url])
        status.url = other.url
        try sources.keep(status, for: other.url)
        service.store.config.extensionSources.append(other)
        await sources.checkAll()
        #expect(fetches.withLock { $0 } == 1)
    }

    @Test(arguments: [nil, "new"])
    func anUpdateOfASourceThatChangedMeanwhileIsNotPutIn(_ pin: String?) async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let service = rig.service
        let git = GitOfSeveral {
            _ = service.sources?.access?.change { $0.extensionSources[0].branch = "other" }
        }
        let sources = SourceSettings(root: rig.service.extensionSourcesFolder, git: { _ in git }, reveal: { _ in nil })
        rig.service.sources = sources
        let before = sources.statuses()[added.url]?.commit
        if let pin { sources.pin(added, to: pin) } else { sources.update(added) }
        try await wait("refused") { sources.statuses()[added.url]?.error?.contains("meanwhile") == true && !sources.isBusy(added) }
        #expect(sources.statuses()[added.url]?.commit == before && source(rig)?.detail?.contains("Loaded: @hello") == true)
        #expect(try rig.config().extensionSources.first?.pin == nil)
    }

    private struct GitWithout: GitRunning {
        let commands: [String]

        func run(_ arguments: [String], in directory: URL?) async throws -> GitResult {
            if !commands.allSatisfy({ !arguments.contains($0) }) { return GitResult(status: 128, output: "", errors: "fatal: no memory") }
            return try await GitProgram().run(arguments, in: directory)
        }
    }

    private struct GitThatStopsHalfway: GitRunning {
        func run(_ arguments: [String], in directory: URL?) async throws -> GitResult {
            let commit = arguments.contains("reset") || arguments.contains("merge") ? arguments.last : nil
            let head = try await GitProgram().run(["rev-parse", "HEAD"], in: directory).output.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let directory, arguments.contains("checkout") || (commit != nil && commit != head) else {
                return try await GitProgram().run(arguments, in: directory)
            }
            try Data("{}".utf8).write(to: directory.appendingPathComponent(ExtensionBundle.manifestName))
            try Data("new".utf8).write(to: directory.appendingPathComponent("só nova.txt"))
            return GitResult(status: 128, errors: "fatal: unable to unlink old file")
        }
    }

    private struct GitThatFails: GitRunning {
        let command: String
        let first: @Sendable (URL) throws -> Void

        func run(_ arguments: [String], in directory: URL?) async throws -> GitResult {
            guard let directory, arguments.contains(command) else { return try await GitProgram().run(arguments, in: directory) }
            try first(directory)
            return GitResult(status: 128, errors: "fatal: no memory")
        }
    }

    private static func manifest(in folder: URL) -> URL { folder.appendingPathComponent(ExtensionBundle.manifestName) }

    @Test func whatIsEditedDuringACheckThatFailsStays() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let clone = ExtensionSources.cloneFolder(for: added.url, root: rig.service.extensionSourcesFolder), edit = Data("{}".utf8)
        let git = GitThatFails(command: "fetch") { _ in try edit.write(to: Self.manifest(in: clone)) }
        let sources = SourceSettings(root: rig.service.extensionSourcesFolder, git: { _ in git }, reveal: { _ in nil })
        rig.service.sources = sources
        sources.check(added)
        try await wait("failed") { sources.statuses()[added.url]?.error != nil && !sources.isBusy(added) }
        #expect(try Data(contentsOf: Self.manifest(in: clone)) == edit && sources.statuses()[added.url]?.trusted == true)
    }

    @Test(arguments: [nil, "new"])
    func whatIsEditedDuringAFetchThatFailsStays(_ pin: String?) async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let clone = ExtensionSources.cloneFolder(for: added.url, root: rig.service.extensionSourcesFolder), edit = Data("{}".utf8)
        let git = GitThatFails(command: "fetch") { _ in try edit.write(to: Self.manifest(in: clone)) }
        let sources = SourceSettings(root: rig.service.extensionSourcesFolder, git: { _ in git }, reveal: { _ in nil })
        rig.service.sources = sources
        if let pin { sources.pin(added, to: pin) } else { sources.update(added) }
        try await wait("failed") { sources.statuses()[added.url]?.error != nil && !sources.isBusy(added) }
        #expect(try Data(contentsOf: Self.manifest(in: clone)) == edit && sources.statuses()[added.url]?.trusted == true)
    }

    private func staged(_ name: String, in clone: URL) async throws -> String {
        try await GitProgram().run(["show", ":" + name], in: clone).output
    }

    @Test(arguments: [false, true])
    func whatWasStagedStaysStaged(_ fails: Bool) async throws {
        let (rig, repository) = try await rig()
        try Data("theirs".utf8).write(to: repository.folder.appendingPathComponent("notes.txt"))
        try await repository.commit("Notes")
        try await addTrusted(rig, repository)
        try repository.write("", command: "goodbye")
        try await repository.commit("Another command")
        let added = try #require(try rig.config().extensionSources.first)
        let git: any GitRunning = fails ? GitWithout(commands: ["show"]) : GitProgram()
        let sources = SourceSettings(root: rig.service.extensionSourcesFolder, git: { _ in git }, reveal: { _ in nil })
        rig.service.sources = sources
        let clone = ExtensionSources.cloneFolder(for: added.url, root: sources.root), notes = clone.appendingPathComponent("notes.txt")
        try Data("staged".utf8).write(to: notes)
        #expect(try await GitProgram().run(["add", "notes.txt"], in: clone).status == 0)
        try Data("edited".utf8).write(to: notes)
        let before = try #require(sources.statuses()[added.url])
        sources.update(added)
        try await wait("ended") { sources.statuses()[added.url] != before && !sources.isBusy(added) }
        let now = try #require(sources.statuses()[added.url])
        #expect(now.trusted && (now.error != nil) == fails && (now.commit == before.commit) == fails)
        #expect(try String(contentsOf: notes, encoding: .utf8) == "edited")
        #expect(try await staged("notes.txt", in: clone) == "staged")
    }

    #if !os(Windows)
        @Test func aRecordInAFolderThatCannotBeOpenedTakesNothingAway() async throws {
            let (rig, repository) = try await rig()
            try await addTrusted(rig, repository)
            let sources = try #require(rig.service.sources), folders = try rig.config().extensionFolders
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: sources.root.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: sources.root.path) }
            #expect(throws: (any Error).self) { try ExtensionSourceStatus.read(from: sources.manager().statusFile) }
            sources.takeOutUnreviewed()
            #expect(try !folders.isEmpty && rig.config().extensionFolders == folders)
        }
    #endif

    @Test(arguments: [nil, "new"])
    func whatWasEditedBeforeComesBackAfterAGitThatFailed(_ pin: String?) async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let clone = ExtensionSources.cloneFolder(for: added.url, root: rig.service.extensionSourcesFolder)
        let edit = try Data(contentsOf: Self.manifest(in: clone)) + Data("\n\n".utf8)
        try edit.write(to: Self.manifest(in: clone))
        let sources = SourceSettings(root: rig.service.extensionSourcesFolder, git: { _ in GitThatStopsHalfway() }, reveal: { _ in nil })
        rig.service.sources = sources
        if let pin { sources.pin(added, to: pin) } else { sources.update(added) }
        try await wait("failed") { sources.statuses()[added.url]?.error?.contains("unlink") == true && !sources.isBusy(added) }
        #expect(try Data(contentsOf: Self.manifest(in: clone)) == edit && sources.statuses()[added.url]?.trusted == true)
    }

    @Test func anUpdateLeavesTheFilesItDoesNotTouchAsTheyWereEdited() async throws {
        let (rig, repository) = try await rig()
        try Data("theirs".utf8).write(to: repository.folder.appendingPathComponent("notes.txt"))
        try await repository.commit("Notes")
        try await addTrusted(rig, repository)
        try repository.write("", command: "goodbye")
        try await repository.commit("Another command")
        let sources = try #require(rig.service.sources), added = try #require(try rig.config().extensionSources.first)
        let notes = ExtensionSources.cloneFolder(for: added.url, root: sources.root).appendingPathComponent("notes.txt")
        try Data("mine".utf8).write(to: notes)
        sources.update(added)
        try await wait("updated") { source(rig)?.detail?.contains("Loaded: @goodbye") == true && !sources.isBusy(added) }
        #expect(try String(contentsOf: notes, encoding: .utf8) == "mine")
    }

    @Test func aLockLeftInAnotherCloneInsideDoesNotHoldUpAnUpdate() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let sources = try #require(rig.service.sources)
        let inner = ExtensionSources.cloneFolder(for: added.url, root: sources.root).appendingPathComponent("tools/.git")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try Data().write(to: inner.appendingPathComponent("index.lock"))
        sources.update(added)
        try await wait("updated") { source(rig)?.detail?.contains("Loaded: @goodbye") == true && !sources.isBusy(added) }
        #expect(FileManager.default.fileExists(atPath: inner.appendingPathComponent("index.lock").path))
    }

    @Test func anUpdateThatWouldReplaceWhatWasEditedIsRefused() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let clone = ExtensionSources.cloneFolder(for: added.url, root: rig.service.extensionSourcesFolder)
        #expect(try await GitProgram().run(["config", "merge.autostash", "true"], in: clone).status == 0)
        let sources = try #require(rig.service.sources), before = sources.statuses()[added.url]?.commit
        let manifest = Self.manifest(in: ExtensionSources.cloneFolder(for: added.url, root: sources.root))
        let edit = try Data(contentsOf: manifest) + Data("\n\n".utf8)
        try edit.write(to: manifest)
        sources.update(added)
        try await wait("refused") { sources.statuses()[added.url]?.error != nil && !sources.isBusy(added) }
        #expect(try Data(contentsOf: manifest) == edit)
        #expect(sources.statuses()[added.url]?.commit == before && sources.statuses()[added.url]?.trusted == true)
    }

    @Test func anUpdateWhoseStateCannotBeKeptLeavesTheOldCheckout() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let root = rig.service.extensionSourcesFolder, record = root.appendingPathComponent(ExtensionSources.statusFileName)
        let aside = record.appendingPathExtension("aside")
        let git = GitThatFails(command: "show") { _ in
            guard !FileManager.default.fileExists(atPath: aside.path) else { return }
            try FileManager.default.moveItem(at: record, to: aside)
            try FileManager.default.createDirectory(at: record, withIntermediateDirectories: false)
        }
        let sources = SourceSettings(root: root, git: { _ in git }, reveal: { _ in nil })
        rig.service.sources = sources
        sources.pin(added, to: "new")
        try await wait("failed") { sources.trouble != nil && !sources.isBusy(added) }
        try FileManager.default.removeItem(at: record)
        try FileManager.default.moveItem(at: aside, to: record)
        #expect(sources.statuses()[added.url]?.trusted == true)
        #expect(source(rig)?.detail?.contains("Loaded: @hello") == true)
    }

    private struct GitAndThen: GitRunning {
        let first: @Sendable () throws -> Void

        func run(_ arguments: [String], in directory: URL?) async throws -> GitResult {
            if arguments.contains("fetch") { try first() }
            return try await GitProgram().run(arguments, in: directory)
        }
    }

    @Test(arguments: [nil, "new"], ["extension.json", "mine.txt"])
    func whatIsEditedDuringAnUpdateStaysAndTheUpdateIsRefused(_ pin: String?, _ name: String) async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let clone = ExtensionSources.cloneFolder(for: added.url, root: rig.service.extensionSourcesFolder)
        let file = clone.appendingPathComponent(name), edit = Data("{ }".utf8), git = GitAndThen { try edit.write(to: file) }
        let sources = SourceSettings(root: rig.service.extensionSourcesFolder, git: { _ in git }, reveal: { _ in nil })
        rig.service.sources = sources
        let before = sources.statuses()[added.url]?.commit
        if let pin { sources.pin(added, to: pin) } else { sources.update(added) }
        try await wait("refused") { sources.statuses()[added.url]?.error?.contains("meanwhile") == true && !sources.isBusy(added) }
        #expect(try Data(contentsOf: file) == edit && sources.statuses()[added.url]?.commit == before)
        #expect(try rig.config().extensionSources.first?.pin == nil)
        #expect(!FileManager.default.fileExists(atPath: sources.manager().stagingFolder.path))
    }

    @Test(arguments: [false, true])
    func anUpdateWaitsForAGitThatWorksInTheCheckoutAndACheckDoesNot(_ startsLater: Bool) async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let root = rig.service.extensionSourcesFolder, clone = ExtensionSources.cloneFolder(for: added.url, root: root)
        let lock = clone.appendingPathComponent(".git/index.lock"), locks = { @Sendable in try Data().write(to: lock) }
        if !startsLater { try locks() }
        let sources = SourceSettings(root: root, git: { _ in GitAndThen { try locks() } }, reveal: { _ in nil })
        rig.service.sources = sources
        let before = sources.statuses()[added.url]?.commit
        sources.update(added)
        try await wait("refused") { sources.statuses()[added.url]?.error?.contains("index.lock") == true && !sources.isBusy(added) }
        #expect(sources.statuses()[added.url]?.commit == before && FileManager.default.fileExists(atPath: lock.path))
        sources.check(added)
        try await wait("checked") { sources.statuses()[added.url]?.updates.isEmpty == false && !sources.isBusy(added) }
        #expect(sources.statuses()[added.url]?.error == nil)
    }

    private struct GitUsedAfterTheLastLook: GitRunning {
        let clone: URL, looks = Locked(initialState: 0)

        func run(_ arguments: [String], in directory: URL?) async throws -> GitResult {
            let result = try await GitProgram().run(arguments, in: directory)
            guard arguments.contains("ls-files"), directory?.standardizedFileURL == clone.standardizedFileURL else { return result }
            guard looks.withLock({ $0 += 1; return $0 }) == 2 else { return result }
            let marks = ["update-index", "--assume-unchanged", ExtensionBundle.manifestName]
            return try await GitProgram().run(marks, in: clone).status == 0 ? result : GitResult(status: 1, errors: "not marked")
        }
    }

    @Test func aMarkInTheIndexMadeJustBeforeTheSwapStays() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let root = rig.service.extensionSourcesFolder, clone = ExtensionSources.cloneFolder(for: added.url, root: root)
        let git = GitUsedAfterTheLastLook(clone: clone)
        let sources = SourceSettings(root: root, git: { _ in git }, reveal: { _ in nil })
        rig.service.sources = sources
        sources.update(added)
        try await wait("refused") { sources.statuses()[added.url]?.error?.contains("meanwhile") == true && !sources.isBusy(added) }
        let marks = try await GitProgram().run(["ls-files", "-v", ExtensionBundle.manifestName], in: clone).output
        #expect(marks.hasPrefix("h ") && git.looks.withLock { $0 } == 2)
    }

    @Test func anEditOfTheSameLengthAndDateDuringAnUpdateStays() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let file = ExtensionSources.cloneFolder(for: added.url, root: rig.service.extensionSourcesFolder).appendingPathComponent("mine.txt")
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let write = { @Sendable (text: String) in
            try Data(text.utf8).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        }
        try write("before")
        let sources = SourceSettings(
            root: rig.service.extensionSourcesFolder, git: { _ in GitAndThen { try write("edited") } }, reveal: { _ in nil })
        rig.service.sources = sources
        sources.update(added)
        try await wait("refused") { sources.statuses()[added.url]?.error?.contains("meanwhile") == true && !sources.isBusy(added) }
        #expect(try String(contentsOf: file, encoding: .utf8) == "edited")
    }

    @Test func aCheckFindsAnUpdateThatMovesASubmodule() async throws {
        let (rig, repository) = try await rig()
        try Data("[submodule \"lib\"]\n\tpath = lib\n\turl = ./lib\n".utf8).write(to: repository.folder.appendingPathComponent(".gitmodules"))
        for (digit, adds) in [("1", true), ("2", false)] {
            let entry = "160000," + String(repeating: digit, count: 40) + ",lib"
            try await repository.run("add", ".gitmodules")
            try await repository.run("update-index", "--add", "--cacheinfo", entry)
            try await repository.run("commit", "-q", "-m", "Library \(digit)")
            if adds { try await addTrusted(rig, repository) }
        }
        let sources = try #require(rig.service.sources), added = try #require(try rig.config().extensionSources.first)
        sources.check(added)
        try await wait("checked") { sources.statuses()[added.url]?.updates.isEmpty == false && !sources.isBusy(added) }
        #expect(sources.statuses()[added.url]?.error == nil)
    }

    @Test func aCheckWhoseCopyFailsLeavesTheRepositoryAlone() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let sources = try #require(rig.service.sources), staging = sources.manager().stagingFolder
        let repository = ExtensionSources.cloneFolder(for: added.url, root: sources.root).appendingPathComponent(".git")
        let before = try FileManager.default.subpathsOfDirectory(atPath: repository.path).sorted()
        try Data().write(to: staging)
        sources.check(added)
        try await wait("failed") { sources.statuses()[added.url]?.error != nil && !sources.isBusy(added) }
        #expect(try FileManager.default.subpathsOfDirectory(atPath: repository.path).sorted() == before)
    }

    @Test func whatChangesInTheRepositoryDuringAnUpdateStays() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let clone = ExtensionSources.cloneFolder(for: added.url, root: rig.service.extensionSourcesFolder)
        let file = clone.appendingPathComponent(".git/config"), edit = try Data(contentsOf: file) + Data("[note]\n\tmine = true\n".utf8)
        let sources = SourceSettings(
            root: rig.service.extensionSourcesFolder, git: { _ in GitAndThen { try edit.write(to: file) } }, reveal: { _ in nil })
        rig.service.sources = sources
        sources.update(added)
        try await wait("refused") { sources.statuses()[added.url]?.error?.contains("meanwhile") == true && !sources.isBusy(added) }
        #expect(try Data(contentsOf: file) == edit && source(rig)?.detail?.contains("Loaded: @hello") == true)
    }

    @Test(arguments: [true, false])
    func aCheckLeavesTheRepositoryAsItWas(_ works: Bool) async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let repository = ExtensionSources.cloneFolder(for: added.url, root: rig.service.extensionSourcesFolder).appendingPathComponent(".git")
        let git = GitWithout(commands: works ? [] : ["log"])
        let sources = SourceSettings(root: rig.service.extensionSourcesFolder, git: { _ in git }, reveal: { _ in nil })
        rig.service.sources = sources
        let before = try FileManager.default.subpathsOfDirectory(atPath: repository.path).sorted(), status = sources.statuses()[added.url]
        sources.check(added)
        try await wait("checked") { sources.statuses()[added.url] != status && !sources.isBusy(added) }
        #expect(sources.statuses()[added.url]?.updates.isEmpty == !works)
        #expect(try FileManager.default.subpathsOfDirectory(atPath: repository.path).sorted() == before)
        #expect(!FileManager.default.fileExists(atPath: sources.manager().stagingFolder.path))
    }

    @Test func aSourceClonedAgainPutsTheOldFolderInTheTrash() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let trash = rig.url.deletingLastPathComponent().appendingPathComponent("trash")
        var platform = Platform.current
        platform.files = FolderTrashFileOps(trash: trash)
        try await Platform.$override.withValue(platform) {
            let sources = try #require(rig.service.sources)
            let notes = ExtensionSources.cloneFolder(for: added.url, root: sources.root).appendingPathComponent("notes.txt")
            try Data("mine".utf8).write(to: notes)
            sources.review(added)
            try await wait("reviewed") { draft(rig)?.actions == ["source.enable", "dismiss"] }
            #expect(await send(rig, "source.enable", field: "extensions.source") == nil)
            #expect(source(rig)?.detail?.contains("Loaded: @goodbye") == true && !FileManager.default.fileExists(atPath: notes.path))
            #expect(!FileManager.default.fileExists(atPath: sources.manager().stagingFolder.path))
        }
        let old = try #require(try FileManager.default.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil).first)
        #expect(try String(contentsOf: old.appendingPathComponent("notes.txt"), encoding: .utf8) == "mine")
    }

    @Test func aPinMadeWhileTheSettingsBreakIsSaidAndUndone() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let settings = rig.url, service = rig.service
        let git = GitAndThen {
            try Data("{ nope".utf8).write(to: settings)
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: settings.path)
            service.checkForChanges()
        }
        let sources = SourceSettings(root: rig.service.extensionSourcesFolder, git: { _ in git }, reveal: { _ in nil })
        rig.service.sources = sources
        let before = sources.statuses()
        sources.pin(added, to: "new")
        try await wait("said") { sources.trouble != nil && !sources.isBusy(added) }
        #expect(sources.statuses() == before)
        let clone = ExtensionSources.cloneFolder(for: added.url, root: sources.root)
        #expect(try String(contentsOf: Self.manifest(in: clone), encoding: .utf8).contains("hello"))
    }

    #if !os(Windows)
        @Test func theCopyIsClosedToOthersFromTheStart() async throws {
            let (rig, _, added) = try await addedBeforeAnotherCommand()
            let root = rig.service.extensionSourcesFolder, modes = Locked<[Int]>(initialState: [])
            let staging = ExtensionSourceManager(root: root, git: GitProgram()).stagingFolder
            let git = GitAndThen {
                for name in try FileManager.default.contentsOfDirectory(atPath: staging.path) {
                    let mode = try FileManager.default.attributesOfItem(atPath: staging.appendingPathComponent(name).path)[.posixPermissions]
                    modes.withLock { $0.append((mode as? NSNumber)?.intValue ?? 0) }
                }
            }
            let sources = SourceSettings(root: root, git: { _ in git }, reveal: { _ in nil })
            rig.service.sources = sources
            sources.update(added)
            try await wait("updated") { source(rig)?.detail?.contains("Loaded: @goodbye") == true && !sources.isBusy(added) }
            #expect(!modes.withLock { $0 }.isEmpty && modes.withLock { $0 }.allSatisfy { $0 == 0o700 })
        }

        @Test(arguments: [true, false])
        func aPipeOrAFileThatCannotBeReadStopsNoCheck(_ isPipe: Bool) async throws {
            let (rig, _, added) = try await addedBeforeAnotherCommand()
            let sources = try #require(rig.service.sources)
            let file = ExtensionSources.cloneFolder(for: added.url, root: sources.root).appendingPathComponent("extra")
            if isPipe { #expect(mkfifo(file.path, 0o600) == 0) } else {
                try Data("x".utf8).write(to: file)
                try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
            }
            sources.check(added)
            try await wait("checked") { sources.statuses()[added.url]?.updates.isEmpty == false && !sources.isBusy(added) }
            #expect(sources.statuses()[added.url]?.error == nil && !FileManager.default.fileExists(atPath: sources.manager().stagingFolder.path))
        }

        @Test(arguments: [nil, "new"])
        func aPipeStopsAnUpdateSinceItsCopyWouldBeWithoutIt(_ pin: String?) async throws {
            let (rig, _, added) = try await addedBeforeAnotherCommand()
            let sources = try #require(rig.service.sources), before = sources.statuses()[added.url]?.commit
            let pipe = ExtensionSources.cloneFolder(for: added.url, root: sources.root).appendingPathComponent("extra")
            #expect(mkfifo(pipe.path, 0o600) == 0)
            if let pin { sources.pin(added, to: pin) } else { sources.update(added) }
            try await wait("refused") { sources.statuses()[added.url]?.error != nil && !sources.isBusy(added) }
            #expect(sources.statuses()[added.url]?.commit == before && FileManager.default.fileExists(atPath: pipe.path))
            #expect(!FileManager.default.fileExists(atPath: sources.manager().stagingFolder.path))
        }

        private struct StrandingFileOps: FileOps {
            static let hidden = ".hidden-"
            let system = SystemFileOps(), isStuck: Bool

            func swap(_ source: URL, into destination: URL, exists: Bool) throws {
                try system.swap(source, into: destination, exists: exists)
                let hidden = destination.deletingLastPathComponent().appendingPathComponent(Self.hidden + destination.lastPathComponent)
                guard exists else { return }
                try FileManager.default.moveItem(at: source, to: isStuck ? hidden : SystemFileOps.swapAside(for: destination))
            }
            func recoverInterruptedSwaps(in folder: URL) {
                for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(Self.hidden) {
                    let place = folder.appendingPathComponent(String(name.dropFirst(Self.hidden.count)))
                    try? FileManager.default.moveItem(at: folder.appendingPathComponent(name), to: place)
                }
            }
            func writePrivate(_ data: Data, to url: URL, stagingIn staging: URL?) throws {
                try system.writePrivate(data, to: url, stagingIn: staging)
            }
            func modificationDate(atPath path: String) -> Date? { system.modificationDate(atPath: path) }
            func trash(_ url: URL) throws { try system.trash(url) }
            func isQuarantined(_ url: URL) -> Bool { false }
        }

        private func cloneBesideAnOldOne(_ root: URL) throws -> (ExtensionSourceManager, ExtensionSourceManager.Clone, old: URL) {
            let manager = ExtensionSourceManager(root: root, git: GitProgram()), url = "https://git.example.com/team/extensions"
            let (old, staged) = (ExtensionSources.cloneFolder(for: url, root: root), manager.stagingFolder.appendingPathComponent("new"))
            for (folder, text) in [(old, "mine"), (staged, "theirs")] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try Data(text.utf8).write(to: folder.appendingPathComponent("notes.txt"))
            }
            return (manager, .init(folder: staged, status: ExtensionSourceStatus(url: url), bundles: []), old)
        }

        private func notes(_ folder: URL) throws -> String {
            try String(contentsOf: folder.appendingPathComponent("notes.txt"), encoding: .utf8)
        }

        @Test(arguments: [false, true])
        func anOldCheckoutStrandedByTheSwapIsFoundAgain(_ isStuck: Bool) throws {
            let root = TestScratch.temporary("stranded-\(UUID().uuidString)", isDirectory: true)
            let (manager, clone, old) = try cloneBesideAnOldOne(root)
            var platform = Platform.current, saves = 0
            platform.files = StrandingFileOps(isStuck: isStuck)
            let error = Platform.$override.withValue(platform) {
                #expect(throws: (any Error).self) {
                    try manager.install(clone, saving: { _ in
                        saves += 1
                        #expect(try notes(clone.folder) == "mine" && notes(old) == "theirs")
                        throw CocoaError(.fileWriteUnknown)
                    }, stuck: {})
                }
            }
            #expect(error != nil && saves == (isStuck ? 0 : 1))
            if isStuck { #expect(try notes(old) == "mine") }
        }

        @Test func aCheckoutThatIsARelativeLinkIsClonedAgain() throws {
            let root = TestScratch.temporary("linked-\(UUID().uuidString)", isDirectory: true)
            let (manager, clone, old) = try cloneBesideAnOldOne(root)
            try FileManager.default.moveItem(at: old, to: root.appendingPathComponent("elsewhere"))
            try FileManager.default.createSymbolicLink(atPath: old.path, withDestinationPath: "elsewhere")
            try manager.install(clone, saving: { _ in }, stuck: {})
            #expect(try notes(old) == "theirs" && notes(root.appendingPathComponent("elsewhere")) == "mine")
        }

        @Test func anOldCheckoutThatCanGoNowhereStaysWhereItIs() throws {
            let root = TestScratch.temporary("kept-\(UUID().uuidString)", isDirectory: true)
            var (manager, clone, _) = try cloneBesideAnOldOne(root)
            manager.trashItem = { _ in
                try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root.path)
                throw CocoaError(.fileWriteNoPermission)
            }
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path) }
            try manager.install(clone, trashesOld: true, saving: { _ in }, stuck: {})
            manager.removeLeftovers(olderThan: 0)
            #expect(try notes(clone.folder) == "mine")
        }

        @Test func aBundleThatBecomesALinkOutOfItsCloneIsNotLoaded() async throws {
            let (rig, repository) = try await rig(["one"])
            try await addTrusted(rig, repository)
            let sources = try #require(rig.service.sources), loaded = ExtensionSourceFolders(), config = try rig.config()
            let clone = ExtensionSources.cloneFolder(for: repository.url, root: sources.root)
            #expect(loaded.folders(config, root: sources.root).count == 1)
            let bundle = clone.appendingPathComponent("one"), outside = rig.url.deletingLastPathComponent().appendingPathComponent("outside")
            try FileManager.default.moveItem(at: bundle, to: outside)
            try FileManager.default.createSymbolicLink(at: bundle, withDestinationURL: outside)
            #expect(loaded.folders(config, root: sources.root).isEmpty)
        }
    #endif

    @Test(arguments: [nil, "new"])
    func anIgnoredFileIsNotReplaced(_ pin: String?) async throws {
        let (rig, repository) = try await rig()
        try Data("notes.txt\n".utf8).write(to: repository.folder.appendingPathComponent(".gitignore"))
        try await repository.commit("Ignore")
        try await addTrusted(rig, repository)
        try Data("theirs".utf8).write(to: repository.folder.appendingPathComponent("notes.txt"))
        try await repository.run("add", "-f", "notes.txt")
        try await repository.commit("Notes")
        try await repository.run("tag", "new")
        let sources = try #require(rig.service.sources), added = try #require(try rig.config().extensionSources.first)
        let notes = ExtensionSources.cloneFolder(for: added.url, root: sources.root).appendingPathComponent("notes.txt")
        try Data("mine".utf8).write(to: notes)
        if let pin { sources.pin(added, to: pin) } else { sources.update(added) }
        try await wait("refused") { sources.statuses()[added.url]?.error?.contains("notes.txt") == true && !sources.isBusy(added) }
        #expect(try String(contentsOf: notes, encoding: .utf8) == "mine")
    }

    @Test(arguments: [true, false])
    func aFolderThatIsNoCloneOfItsOwnIsNotUpdated(_ isLink: Bool) async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let sources = try #require(rig.service.sources)
        let clone = ExtensionSources.cloneFolder(for: added.url, root: sources.root), other = rig.url.deletingLastPathComponent()
        let moved = isLink ? clone : clone.appendingPathComponent(".git"), place = other.appendingPathComponent("elsewhere")
        try FileManager.default.moveItem(at: moved, to: place)
        if isLink { try FileManager.default.createSymbolicLink(at: clone, withDestinationURL: place) } else {
            try Data("gitdir: \(place.path)\n".utf8).write(to: moved)
        }
        let own = isLink ? place : clone, head = try await GitProgram().run(["rev-parse", "HEAD"], in: own)
        sources.update(added)
        try await wait("refused") { sources.statuses()[added.url]?.error?.contains("re-clone") == true && !sources.isBusy(added) }
        #expect(try await GitProgram().run(["rev-parse", "HEAD"], in: own) == head && head.status == 0)
    }

    #if !os(Windows)
        @Test func foldersThatCannotBeWrittenLeaveNoCopyBehind() async throws {
            let (rig, _, added) = try await addedBeforeAnotherCommand()
            let sources = try #require(rig.service.sources)
            let cache = ExtensionSources.cloneFolder(for: added.url, root: sources.root).appendingPathComponent("cache")
            try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: cache.appendingPathComponent("file"))
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: cache.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cache.path) }
            sources.update(added)
            try await wait("updated") { source(rig)?.detail?.contains("Loaded: @goodbye") == true && !sources.isBusy(added) }
            #expect(!FileManager.default.fileExists(atPath: sources.manager().stagingFolder.path))
        }
    #endif

    @Test func aFailedPinStaysOnItsBranch() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let clone = ExtensionSources.cloneFolder(for: added.url, root: rig.service.extensionSourcesFolder)
        let branch = try await GitProgram().run(["symbolic-ref", "HEAD"], in: clone)
        let sources = SourceSettings(root: rig.service.extensionSourcesFolder, git: { _ in GitWithout(commands: ["show"]) }, reveal: { _ in nil })
        rig.service.sources = sources
        sources.pin(added, to: "new")
        try await wait("failed") { sources.trouble != nil && !sources.isBusy(added) }
        #expect(branch.status == 0 && branch.output.contains("refs/heads/"))
        #expect(try await GitProgram().run(["symbolic-ref", "HEAD"], in: clone) == branch)
    }

    @Test func aSourcesFieldsDoNotTellItsAddress() {
        let url = "https://git.example.com/" + String(repeating: "team/", count: 100) + "private.git"
        let fields = ["trust", "autoCheck", "pin"].map { SettingsSchema.sourceField($0, url) }
        #expect(fields.allSatisfy { $0.count < 64 && !$0.contains("example") && !$0.contains("private") })
        #expect(SettingsSchema.sourceField("pin", url) != SettingsSchema.sourceField("pin", url + "2"))
    }

    @Test func aRecordThatCannotBeReadForAMomentTakesNothingAway() async throws {
        let (rig, repository) = try await rig()
        try await addTrusted(rig, repository)
        let sources = try #require(rig.service.sources), folders = try rig.config().extensionFolders
        let file = sources.manager().statusFile, aside = file.appendingPathExtension("aside")
        #expect(!folders.isEmpty && sources.statuses()[repository.url]?.trusted == true)
        try FileManager.default.moveItem(at: file, to: aside)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        let date = try #require(try FileManager.default.attributesOfItem(atPath: aside.path)[.modificationDate] as? Date)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        let loaded = ExtensionSourceFolders(), config = try rig.config()
        #expect(loaded.folders(config, root: sources.root).isEmpty)
        sources.takeOutUnreviewed()
        #expect(throws: (any Error).self) { try sources.keep(nil, for: "https://example.com/other.git") }
        #expect(try rig.config().extensionFolders == folders)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: aside, to: file)
        #expect(sources.statuses()[repository.url]?.trusted == true && !loaded.folders(config, root: sources.root).isEmpty)
    }

    @Test(arguments: [nil, "new"])
    func filesChangedByAGitThatFailedArePutBack(_ pin: String?) async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let sources = SourceSettings(root: rig.service.extensionSourcesFolder, git: { _ in GitThatStopsHalfway() }, reveal: { _ in nil })
        rig.service.sources = sources
        if let pin { sources.pin(added, to: pin) } else { sources.update(added) }
        try await wait("failed") { sources.statuses()[added.url]?.error?.contains("unlink") == true && !sources.isBusy(added) }
        #expect(source(rig)?.detail?.contains("Loaded: @hello") == true && sources.statuses()[added.url]?.trusted == true)
        let clone = ExtensionSources.cloneFolder(for: added.url, root: sources.root)
        #expect(!FileManager.default.fileExists(atPath: clone.appendingPathComponent("só nova.txt").path))
    }

    private struct Git243: GitRunning {
        func run(_ arguments: [String], in directory: URL?) async throws -> GitResult {
            if !Set(arguments).isDisjoint(with: ["reset", "checkout"]), arguments.contains("--end-of-options") {
                return GitResult(status: 128, errors: "fatal: option '--end-of-options' must come before non-option arguments")
            }
            return try await GitProgram().run(arguments, in: directory)
        }
    }

    @Test(arguments: [nil, "new", "commit"])
    func anOlderGitUpdatesAndPinsToo(_ pin: String?) async throws {
        let (rig, repository, added) = try await addedBeforeAnotherCommand()
        let sources = SourceSettings(root: rig.service.extensionSourcesFolder, git: { _ in Git243() }, reveal: { _ in nil })
        rig.service.sources = sources
        let commit = try await GitProgram().run(["rev-parse", "new"], in: repository.folder).output
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let pin { sources.pin(added, to: pin == "commit" ? commit : pin) } else { sources.update(added) }
        try await wait("done") { sources.statuses()[added.url]?.commit == commit && !sources.isBusy(added) }
        #expect(source(rig)?.detail?.contains("Loaded: @goodbye") == true && sources.trouble == nil)
    }

    private func addedBeforeAnotherCommand() async throws -> (SettingsRig, Repository, ExtensionSource) {
        let (rig, repository) = try await rig()
        try await addTrusted(rig, repository)
        try repository.write("", command: "goodbye")
        try await repository.commit("Another command")
        try await repository.run("tag", "new")
        return (rig, repository, try #require(try rig.config().extensionSources.first))
    }

    @Test(arguments: [nil, "new"])
    func gitFailingAfterTheCheckoutLeavesTheOldOne(_ pin: String?) async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let sources = SourceSettings(root: rig.service.extensionSourcesFolder, git: { _ in GitWithout(commands: ["show"]) }, reveal: { _ in nil })
        rig.service.sources = sources
        let before = sources.statuses()[added.url]?.commit
        if let pin { sources.pin(added, to: pin) } else { sources.update(added) }
        try await wait("failed") { sources.statuses()[added.url]?.error?.contains("no memory") == true && !sources.isBusy(added) }
        #expect(sources.statuses()[added.url]?.commit == before && source(rig)?.detail?.contains("Loaded: @hello") == true)
        #expect(try rig.config().extensionSources.first?.pin == nil)
    }

    @Test func nothingIsUpdatedFromAnUnknownVersion() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let sources = SourceSettings(
            root: rig.service.extensionSourcesFolder, git: { _ in GitWithout(commands: ["HEAD"]) }, reveal: { _ in nil })
        rig.service.sources = sources
        sources.pin(added, to: "new")
        try await wait("failed") { sources.trouble != nil && !sources.isBusy(added) }
        #expect(sources.statuses()[added.url]?.trusted == true && source(rig)?.detail?.contains("Loaded: @hello") == true)
    }

    @Test func aCheckThatFailsTouchesNothing() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let clone = ExtensionSources.cloneFolder(for: added.url, root: rig.service.extensionSourcesFolder), git = GitProgram()
        let own = ["-c", "user.name=Example", "-c", "user.email=example@example.com", "-c", "commit.gpgsign=false"]
        #expect(try await git.run(own + ["commit", "-q", "--allow-empty", "-m", "Mine"], in: clone).status == 0)
        let mine = try await git.run(["rev-parse", "HEAD"], in: clone).output
        let manifest = clone.appendingPathComponent(ExtensionBundle.manifestName), edited = Data("{}".utf8)
        try edited.write(to: manifest)
        let sources = SourceSettings(
            root: rig.service.extensionSourcesFolder, git: { _ in GitWithout(commands: ["fetch"]) }, reveal: { _ in nil })
        rig.service.sources = sources
        sources.check(added)
        try await wait("failed") { sources.statuses()[added.url]?.error != nil && !sources.isBusy(added) }
        #expect(try await git.run(["rev-parse", "HEAD"], in: clone).output == mine)
        #expect(try Data(contentsOf: manifest) == edited && sources.statuses()[added.url]?.trusted == true)
    }

    @Test func aPinHoldsTheSourceUntilItsSettingIsSaved() async throws {
        let (rig, _, added) = try await addedBeforeAnotherCommand()
        let sources = try #require(rig.service.sources), own = try #require(sources.access), before = sources.statuses()
        let held = Locked<Bool?>(initialState: nil)
        sources.attach(
            SourceSettings.Access(
                config: own.config,
                change: { [weak sources] _ in
                    let busy = sources?.isBusy(added)
                    held.withLock { $0 = busy }
                    return SettingsProblem(.failed, field: nil, message: "full")
                }, changed: own.changed, plugins: own.plugins))
        sources.pin(added, to: "new")
        try await wait("said") { sources.trouble != nil }
        #expect(held.withLock { $0 } == true && sources.statuses() == before && !sources.isBusy(added))
        #expect(source(rig)?.detail?.contains("Loaded: @hello") == true)
    }

    #if !os(Windows)
    @Test func trustThatCannotBeSavedIsSaidAndNothingIsAdded() async throws {
        let (rig, repository) = try await rig()
        #expect(await add(rig, ["url": .string(repository.url)]) == nil)
        try await wait("reviewed") { draft(rig)?.actions == ["source.enable", "dismiss"] }
        let status = rig.service.extensionSourcesFolder.appendingPathComponent(ExtensionSources.statusFileName)
        try FileManager.default.createDirectory(at: status.appendingPathComponent("in the way"), withIntermediateDirectories: true)
        #expect(await send(rig, "source.enable", field: "extensions.source") != nil)
        #expect(try rig.config().extensionSources.isEmpty && rig.config().extensionFolders.isEmpty)
        try FileManager.default.removeItem(at: status)
        #expect(await send(rig, "source.enable", field: "extensions.source") == nil)
        #expect(try rig.config().extensionSources.map(\.url) == [repository.url] && source(rig)?.title == "Title of tools")
        let staging = rig.service.extensionSourcesFolder.appendingPathComponent(".staging")
        #expect(!FileManager.default.fileExists(atPath: staging.path))
    }

    @Test func aPinThatCannotBeSavedLeavesTheSourceWhereItWas() async throws {
        let (rig, repository) = try await rig()
        try await repository.run("tag", "old")
        try repository.write("", command: "goodbye")
        try await repository.commit("Another command")
        try await addTrusted(rig, repository)
        #expect(source(rig)?.detail?.contains("Loaded: @goodbye") == true)
        let (folder, sources) = (rig.url.deletingLastPathComponent(), try #require(rig.service.sources))
        let (added, before) = (try #require(try rig.config().extensionSources.first), sources.statuses())
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        #expect(rig.set(SettingsSchema.sourceField("pin", repository.url), .string("old")) == nil)
        try await wait("said") { rig.field("extensions.sources")?.status?.hasPrefix("The pin wasn't changed") == true }
        #expect(sources.statuses() == before && !sources.isBusy(added))
        #expect(source(rig)?.detail?.contains("Loaded: @goodbye") == true)
    }

    @Test func anAddingWhoseConfigCannotBeSavedLeavesTheOldCheckout() async throws {
        let (rig, repository) = try await rig()
        try await addTrusted(rig, repository)
        try repository.write("", command: "goodbye")
        try await repository.commit("Another command")
        let sources = try #require(rig.service.sources), before = sources.statuses()
        var again = try #require(try rig.config().extensionSources.first)
        again.branch = "main"
        sources.review(again)
        try await wait("reviewed") { draft(rig)?.items?.last?.title.hasPrefix("@goodbye") == true }
        let folder = rig.url.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        #expect(await send(rig, "source.enable", field: "extensions.source")?.message.hasPrefix("Couldn't save") == true)
        #expect(sources.statuses() == before && source(rig)?.detail?.contains("Loaded: @hello") == true)
        #expect(draft(rig)?.actions == ["source.enable", "dismiss"], "what was reviewed can be tried again")

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        #expect(await send(rig, "source.enable", field: "extensions.source") == nil)
        #expect(source(rig)?.detail?.contains("Loaded: @goodbye") == true && draft(rig) == nil)
    }

    @Test(arguments: ["old", ""])
    func aPinWhoseStateCannotBeSavedLeavesTheOldCheckout(_ pin: String) async throws {
        let (rig, repository) = try await rig()
        try await repository.run("tag", "old")
        try repository.write("", command: "goodbye")
        try await repository.commit("Another command")
        try await addTrusted(rig, repository)
        if pin.isEmpty {
            #expect(rig.set(SettingsSchema.sourceField("pin", repository.url), .string("old")) == nil)
            try await wait("pinned") { (try? rig.config().extensionSources.first?.pin) == "old" }
        }
        let loaded = pin.isEmpty ? "Loaded: @hello" : "Loaded: @goodbye", kept = try rig.config().extensionSources
        #expect(source(rig)?.detail?.contains(loaded) == true)
        let folder = rig.service.extensionSourcesFolder
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        #expect(rig.set(SettingsSchema.sourceField("pin", repository.url), .string(pin)) == nil)
        try await wait("said") { rig.field("extensions.sources")?.status?.hasPrefix("The pin wasn't changed") == true }
        #expect(source(rig)?.detail?.contains(loaded) == true)
        #expect(try rig.config().extensionSources == kept)
    }

    @Test(arguments: ["source.check", "source.update"])
    func aCheckOrUpdateWhoseResultCannotBeSavedSaysSo(_ action: String) async throws {
        let (rig, repository) = try await rig()
        try await addTrusted(rig, repository)
        if action == "source.update" {
            try repository.write("", command: "goodbye")
            try await repository.commit("Another command")
            #expect(await send(rig, "source.check", repository.url) == nil)
            try await wait("found") { source(rig)?.actions?.first == "source.update" }
        }
        let folder = rig.service.extensionSourcesFolder, status = folder.appendingPathComponent(ExtensionSources.statusFileName)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: status.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        #expect(await send(rig, action, repository.url) == nil)
        try await wait("said") { rig.field("extensions.sources")?.status?.hasPrefix("The source's state couldn't be saved: ") == true }
        #expect(source(rig)?.detail?.contains("Loaded: @hello") == true, "what runs is what the saved state says")
    }
    #endif
}

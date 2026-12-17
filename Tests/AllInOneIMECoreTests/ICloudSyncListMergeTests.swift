import Foundation
import Testing
@testable import AllInOneIMECore

/// `ICloudSync.listMerged`'s edges the acceptance tests (SyncListMergeAcceptanceTests) don't reach: values that aren't
/// lists, duplicates, items with no identity, long lists, and a merge that settles.
struct ICloudSyncListMergeTests {
    typealias J = AIConfig.JSONValue
    static func words(_ items: [String]) -> J { .array(items.map { .string($0) }) }
    static func merged(_ file: [String], _ old: [String], _ new: [String], key: String = ICloudSync.removedCandidatesKey) -> [String]? {
        ICloudSync.listMerged(file: words(file), old: words(old), new: words(new), key: key)?.strings
    }

    @Test("a value that isn't a list, or a key that isn't a synced list: nil (the caller takes it whole, as before)")
    func notAList() {
        #expect(ICloudSync.listMerged(file: .string("x"), old: Self.words(["a"]), new: Self.words(["a", "b"]), key: "fuzzyPinyin") == nil)
        #expect(ICloudSync.listMerged(file: nil, old: Self.words(["a"]), new: Self.words(["a", "b"]), key: "fuzzyPinyin") == nil)
        #expect(Self.merged(["a"], ["a"], ["a", "b"], key: "keyboardLayouts") == nil)
    }

    @Test("an item twice in the file stays (no item neither side removed is dropped); one removed goes every time")
    func duplicates() {
        #expect(Self.merged(["a", "b", "a"], ["a", "b"], ["a", "b", "c"]) == ["a", "b", "c", "a"])  // c after b, as in `new`
        #expect(Self.merged(["a", "b", "a", "x"], ["a", "b"], ["b"]) == ["b", "x"])
        #expect(Self.merged(["a", "x"], ["a"], ["a", "y", "y"]) == ["a", "y", "x"])
    }

    @Test("items with no identity (a command without a name, an English word with no letters) are told by their value")
    func noIdentity() {
        let nameless: J = .object(["prompt": .string("p")]), other: J = .object(["prompt": .string("q")])
        let merged = ICloudSync.listMerged(file: .array([nameless, other]), old: .array([nameless]), new: .array([]),
                                           key: ICloudSync.commandsKey)
        #expect(merged == .array([other]))
        #expect(Self.merged(["中文", "x"], ["中文"], ["中文", "y"], key: ICloudSync.englishWordsKey) == ["中文", "y", "x"])
    }

    @Test("thousands of words merge in linear time, each once, and the merge settles")
    func longLists() {
        let old = (0..<5000).map { "w\($0)" }
        let file = old + ["fileOnly"], new = Array(old.dropFirst(10)) + ["newOnly"]
        let clock = ContinuousClock()
        var out: [String]?
        let took = clock.measure { out = Self.merged(file, old, new) }
        #expect(took < .seconds(2))
        #expect(out?.count == 4992 && out?.first == "w10" && Set(out ?? []).count == 4992)
        // Applied again on its own result: nothing changes.
        #expect(Self.merged(out ?? [], old, new) == out)
    }

    @Test("an edit on one side and a removal on the other keep the edit; the writer's edit wins over the file's")
    func edits() {
        let c = { (name: String, prompt: String) -> J in .object(["name": .string(name), "prompt": .string(prompt)]) }
        let old: J = .array([c("alpha", "1"), c("beta", "1")])
        let fileEdited: J = .array([c("alpha", "file"), c("beta", "1")])
        #expect(ICloudSync.listMerged(file: fileEdited, old: old, new: .array([c("beta", "1")]), key: ICloudSync.commandsKey) == fileEdited)
        let both = ICloudSync.listMerged(file: fileEdited, old: old, new: .array([c("Alpha", "new"), c("beta", "1")]), key: ICloudSync.commandsKey)
        #expect(both == .array([c("Alpha", "new"), c("beta", "1")]))
    }
}

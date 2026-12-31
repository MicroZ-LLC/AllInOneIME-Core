import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ClipboardStoreTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    let folder = TestScratch.temporary("clipboard-store-\(UUID().uuidString)", isDirectory: true)
    var url: URL { folder.appendingPathComponent("clipboard-history.json") }

    func opened(limit: Int = 20) -> ClipboardStore {
        let store = ClipboardStore(url: url)
        store.load(limit: limit)
        store.waitForWrites()
        return store
    }

    func image(_ bytes: UInt8) -> ClipboardStore.CopiedImage {
        .init(png: Data([0x89, 0x50, bytes]), thumbnail: Data([0x89, bytes]), width: 640, height: 480)
    }

    @discardableResult
    func copy(_ text: String, _ second: Double = 0, to store: ClipboardStore, limit: Int = 20) -> Bool {
        store.record(text, at: Self.start + second, limit: limit)
    }

    @discardableResult
    func copy(_ image: ClipboardStore.CopiedImage, _ second: Double = 0, to store: ClipboardStore, limit: Int = 20) -> Bool {
        store.record(image, at: Self.start + second, limit: limit, generation: store.generation)
    }

    func files() -> [String] {
        FileManager.default.enumerator(atPath: folder.path)?.compactMap { $0 as? String }.sorted() ?? []
    }

    func imageFiles() -> [String] { files().filter { $0.hasSuffix(".png") } }

    @Test func theNewestComesFirstAndTheSameContentOnce() {
        let store = opened()
        copy("one", 1, to: store)
        copy(image(1), 2, to: store)
        copy("two", 3, to: store)
        copy(image(2), 4, to: store)
        #expect(store.items.map(\.text) == ["", "two", "", "one"] && store.items.map { $0.image != nil } == [true, false, true, false])
        copy("one", 5, to: store)
        copy(image(1), 6, to: store)
        #expect(store.items.map(\.copiedAt) == [6, 5, 4, 3].map { Self.start + $0 }, "\(store.items)")
        #expect(store.items.map(\.text) == ["", "one", "", "two"] && store.isNewest(image(1)) && !store.isNewest(image(2)))
        #expect(store.items.first?.image?.width == 640 && store.items.first?.image?.height == 480 && store.items.first?.image?.bytes == 3)
    }

    @Test(arguments: [(5, 5), (7, 7), (1, 5), (nil, 20)] as [(Int?, Int)])
    func atMostTheNumberSetIsKept(set: Int?, kept: Int) {
        var config = Config.default
        config.clipboardHistoryLimit = set
        let (store, limit) = (opened(), config.clipboardHistoryKept)
        for second in 1...30 { copy("text \(second)", Double(second), to: store, limit: limit) }
        #expect(store.items.map(\.text) == (31 - kept...30).reversed().map { "text \($0)" }, "\(store.items.map(\.text))")
        store.trim(to: 3)
        store.waitForWrites()
        #expect(store.items.map(\.text) == ["text 30", "text 29", "text 28"] && opened().items == store.items)
        #expect(opened(limit: 2).items.map(\.text) == ["text 30", "text 29"])
    }

    @Test func theHistoryIsThereWhenOpenedAgain() throws {
        let store = opened()
        copy("two\nlines, 中文 and 👩‍👩‍👧", 1, to: store)
        copy(image(1), 2.5, to: store)
        copy("  spaces kept \n", 3, to: store)
        store.waitForWrites()
        let again = opened()
        #expect(again.items == store.items && again.items.count == 3, "\(again.items)")
        let id = try #require(again.items[1].image?.id)
        #expect(try Data(contentsOf: #require(again.imageFile(id))) == image(1).png)
        copy("two\nlines, 中文 and 👩‍👩‍👧", 4, to: again)
        #expect(again.items.map(\.text) == ["two\nlines, 中文 and 👩‍👩‍👧", "  spaces kept \n", ""], "\(again.items)")
    }

    @Test func anImageIsAFileBesideTheList() throws {
        let store = opened()
        #expect(copy(image(1), to: store))
        store.waitForWrites()
        let kept = try #require(store.items.first?.image)
        let (file, thumbnail) = (try #require(store.imageFile(kept.id)), try #require(kept.thumbnail))
        #expect(file.path.hasPrefix(folder.path) && imageFiles().count == 2, "\(files())")
        #expect(try Data(contentsOf: file) == image(1).png)
        #expect(try Data(contentsOf: URL(fileURLWithPath: thumbnail)) == image(1).thumbnail)
        let full = try #require(ClipboardStore.imagePath(thumbnail: thumbnail))
        #expect(try Data(contentsOf: URL(fileURLWithPath: full)) == image(1).png)
        #expect(store.imageFile("another") == nil)
    }

    @Test(arguments: [false, true])
    func anImagesFilesGoWithItsEntry(byTrimming: Bool) throws {
        let store = opened()
        copy(image(1), 1, to: store, limit: 5)
        let id = try #require(store.items.first?.image?.id)
        copy(image(2), 2, to: store, limit: 5)
        for second in 3...5 { copy("text \(second)", Double(second), to: store, limit: 5) }
        store.waitForWrites()
        #expect(imageFiles().count == 4 && store.imageFile(id) != nil, "\(files())")
        if byTrimming { store.trim(to: 4) } else { copy("text 6", 6, to: store, limit: 5) }
        store.waitForWrites()
        #expect(store.imageFile(id) == nil && imageFiles().count == 2 && !imageFiles().contains { $0.contains(id) }, "\(files())")
        #expect(opened().items == store.items)
    }

    @Test func whatALowerNumberLeavesOutWhenOpenedIsGoneFromTheDisk() throws {
        let store = opened()
        copy(image(1), 1, to: store)
        for second in 2...4 { copy("text \(second)", Double(second), to: store) }
        store.waitForWrites()
        #expect(imageFiles().count == 2, "\(files())")
        #expect(opened(limit: 2).items.map(\.text) == ["text 4", "text 3"])
        #expect(imageFiles().isEmpty, "\(files())")
        #expect(opened().items.map(\.text) == ["text 4", "text 3"])
    }

    @Test(arguments: [false, true])
    func aHigherNumberSetRightAfterALowerOneBringsNothingBack(sameStore: Bool) throws {
        let saved = opened()
        for second in 1...20 { copy("text \(second)", Double(second), to: saved) }
        saved.waitForWrites()
        let store = sameStore ? saved : ClipboardStore(url: url)
        for limit in [5, 20] { store.load(limit: limit) }
        store.waitForWrites()
        #expect(store.items.count == 5 && opened().items == store.items, "\(store.items)")
    }

    @Test func aListThatCouldNotBeSavedKeepsTheImagesOfTheOneThatWas() throws {
        let store = opened()
        copy(image(1), 1, to: store)
        store.waitForWrites()
        let (id, saved) = (try #require(store.items.first?.image?.id), try Data(contentsOf: url))
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url.appendingPathComponent("in-the-way"), withIntermediateDirectories: true)
        copy("newer", 2, to: store, limit: 1)
        copy(image(2), 2.2, to: store, limit: 1)
        copy("newer", 2.5, to: store, limit: 1)
        copy("newer", 3, to: store, limit: 1)
        store.waitForWrites()
        #expect(store.items.map(\.text) == ["newer"] && imageFiles().count == 2, "\(files())")
        try FileManager.default.removeItem(at: url)
        try saved.write(to: url)
        #expect(opened().items.first?.image?.id == id)
        copy("newest", 4, to: store, limit: 1)
        store.waitForWrites()
        #expect(imageFiles().isEmpty && opened().items.map(\.text) == ["newest"], "\(files())")
    }

    @Test func emptyingItDeletesItsFiles() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("damaged, with a copied text".utf8).write(to: url)
        let store = opened()
        copy("one", 1, to: store)
        copy(image(1), 2, to: store)
        store.waitForWrites()
        #expect(files().count >= 4, "\(files())")
        store.clear()
        #expect(store.items.isEmpty && files().isEmpty, "\(files())")
        #expect(opened().items.isEmpty)
        copy("after", 3, to: store)
        store.waitForWrites()
        #expect(opened().items.map(\.text) == ["after"])
    }

    @Test func anImageReadBeforeItWasEmptiedIsNotKept() {
        let store = opened()
        copy("one", to: store)
        let before = store.generation
        store.clear()
        #expect(!store.record(image(1), at: Self.start, limit: 20, generation: before))
        store.waitForWrites()
        #expect(store.items.isEmpty && imageFiles().isEmpty, "\(files())")
    }

    @Test(arguments: ["", "not a list", "[1, 2]", "{}", #"{"items": [{"text": 5}]}"#, #"{"items": [{"text": "cut of"#, "\u{0}\u{1}\u{FFFD}", nil])
    func aDamagedFileOrAFolderInItsPlaceStartsAnEmptyHistory(text: String?) throws {
        try FileManager.default.createDirectory(at: text == nil ? url : folder, withIntermediateDirectories: true)
        if let text { try Data(text.utf8).write(to: url) }
        let store = opened()
        #expect(store.items.isEmpty)
        #expect(copy("new", 1, to: store) && copy(image(1), 2, to: store))
        store.waitForWrites()
        let aside = files().filter { $0.hasPrefix("clipboard-history-unreadable-") }
        #expect(aside.count == 1, "moved aside: \(files())")
        if let text { #expect(try Data(contentsOf: folder.appendingPathComponent(#require(aside.first))) == Data(text.utf8)) }
        #expect(opened().items == store.items && store.items.count == 2, "\(files())")
    }

    @Test func anImageWithoutItsFileIsLeftOut() throws {
        let store = opened()
        copy("one", 1, to: store)
        copy(image(1), 2, to: store)
        copy(image(2), 3, to: store)
        store.waitForWrites()
        let id = try #require(store.items[1].image?.id)
        try FileManager.default.removeItem(at: #require(store.imageFile(id)))
        let again = opened()
        #expect(again.items.count == 2 && again.isNewest(image(2)) && again.items.last?.text == "one", "\(again.items)")
        #expect(imageFiles().count == 2, "its thumbnail goes too: \(files())")
    }
}

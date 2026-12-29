import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore
#if os(Windows)
import WinSDK
#endif

struct ClipboardStoreUnreadTests {
    struct HeldFiles: FileOps {
        let started = DispatchSemaphore(value: 0)
        let released = DispatchSemaphore(value: 0)
        var failing = "nothing"

        func swap(_ source: URL, into destination: URL, exists: Bool) throws {
            try SystemFileOps().swap(source, into: destination, exists: exists)
        }

        func recoverInterruptedSwaps(in folder: URL) { SystemFileOps().recoverInterruptedSwaps(in: folder) }
        func modificationDate(atPath path: String) -> Date? { SystemFileOps().modificationDate(atPath: path) }
        func trash(_ url: URL) throws { try SystemFileOps().trash(url) }
        func isQuarantined(_ url: URL) -> Bool { SystemFileOps().isQuarantined(url) }

        func writePrivate(_ data: Data, to url: URL, stagingIn staging: URL?) throws {
            started.signal()
            _ = released.wait(timeout: .now() + 60)
            if url.path.hasSuffix(failing) { throw CocoaError(.fileWriteOutOfSpace) }
            try SystemFileOps().writePrivate(data, to: url, stagingIn: staging)
        }
    }

    enum Hindrance: CaseIterable {
        #if os(Windows)
        case openedAlone, partLocked
        #else
        case noAccess
        #endif
    }

    let kept = ClipboardStoreTests()

    #if os(Windows)
    func hinder(_ hindrance: Hindrance) -> HANDLE? {
        let share = hindrance == .openedAlone ? 0 : DWORD(FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE)
        let handle = kept.url.path.withCString(encodedAs: UTF16.self) {
            CreateFileW($0, GENERIC_READ, share, nil, DWORD(OPEN_EXISTING), DWORD(FILE_ATTRIBUTE_NORMAL), nil)
        }
        guard let handle, handle != INVALID_HANDLE_VALUE else { return nil }
        var start = OVERLAPPED()
        if hindrance == .openedAlone || LockFileEx(handle, DWORD(LOCKFILE_EXCLUSIVE_LOCK), 0, 1, 0, &start) { return handle }
        CloseHandle(handle)
        return nil
    }
    #endif

    func whileUnreadable(_ hindrance: Hindrance, _ body: () throws -> Void) throws -> Bool {
        #if os(Windows)
        guard let handle = hinder(hindrance) else {
            Issue.record("couldn't hold the history's file: \(GetLastError())")
            return false
        }
        defer { CloseHandle(handle) }
        #else
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: kept.url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: kept.url.path) }
        #endif
        guard (try? Data(contentsOf: kept.url)) == nil else { return false }
        try body()
        return true
    }

    func before() -> [ClipboardHistoryItem] {
        let store = kept.opened()
        kept.copy("one", 1, to: store)
        kept.copy(kept.image(1), 2, to: store)
        store.waitForWrites()
        return store.items
    }

    func expectAll(_ texts: [String], then old: [ClipboardHistoryItem], in store: ClipboardStore) throws {
        store.waitForWrites()
        #expect(store.items.map(\.text) == texts + old.map(\.text) && Array(store.items.dropFirst(texts.count)) == old, "\(store.items)")
        #expect(kept.opened().items == store.items, "\(kept.files())")
        let id = try #require(old.first?.image?.id)
        #expect(try Data(contentsOf: #require(store.imageFile(id))) == kept.image(1).png)
        #expect(!kept.files().contains { $0.contains("unreadable") }, "\(kept.files())")
    }

    @Test(arguments: Hindrance.allCases)
    func aFileThatCouldNotBeReadIsReadBeforeTheNextWrite(hindrance: Hindrance) throws {
        let (old, store) = (before(), ClipboardStore(url: kept.url))
        guard try whileUnreadable(hindrance, {
            store.load(limit: 20)
            store.waitForWrites()
            #expect(store.items.isEmpty && kept.imageFiles().count == 2, "\(kept.files())")
        }) else { return }
        kept.copy("new", 3, to: store)
        try expectAll(["new"], then: old, in: store)
    }

    @Test(arguments: Hindrance.allCases)
    func aFileStillUnreadableAtTheNextWriteLosesNothing(hindrance: Hindrance) throws {
        let (old, store) = (before(), ClipboardStore(url: kept.url))
        guard try whileUnreadable(hindrance, {
            store.load(limit: 20)
            kept.copy("new", 3, to: store)
            store.waitForWrites()
            #expect(store.items.map(\.text) == ["new"])
            #expect(kept.imageFiles().count == 2 && !kept.files().contains { $0.contains("unreadable") }, "\(kept.files())")
        }) else { return }
        kept.copy("newer", 4, to: store)
        try expectAll(["newer", "new"], then: old, in: store)
    }

    @Test(arguments: Hindrance.allCases, [false, true])
    func aLowerNumberSetAfterAFailedReadHolds(hindrance: Hindrance, byTrimming: Bool) throws {
        _ = before()
        let store = ClipboardStore(url: kept.url)
        guard try whileUnreadable(hindrance, { store.load(limit: 20) }) else { return }
        if byTrimming { store.trim(to: 1) } else { store.load(limit: 1) }
        store.waitForWrites()
        #expect(store.items.count == 1 && kept.opened().items == store.items, "\(store.items)")
    }

    @Test(arguments: Hindrance.allCases)
    func whatIsCopiedOnceTheNumberIsHigherAgainIsKept(hindrance: Hindrance) throws {
        let (old, store) = (before(), ClipboardStore(url: kept.url))
        guard try whileUnreadable(hindrance, {
            store.load(limit: 1)
            for second in 3...5 { kept.copy("new \(second)", Double(second), to: store) }
            store.waitForWrites()
        }) else { return }
        kept.copy("newest", 6, to: store)
        try expectAll(["newest", "new 5", "new 4", "new 3"], then: Array(old.prefix(1)), in: store)
    }

    @Test(arguments: Hindrance.allCases, [(2, false), (100, false), (1, true)])
    func whatNoLongerFitStaysAwayAndWhatWasCopiedAgainIsThereOnce(hindrance: Hindrance, copies: (count: Int, again: Bool)) throws {
        let (old, store) = (before(), ClipboardStore(url: kept.url))
        guard try whileUnreadable(hindrance, {
            store.load(limit: 3)
            for second in 1...copies.count { kept.copy("new \(second)", Double(second + 2), to: store, limit: 3) }
            if copies.again { for _ in 0..<50 { for text in ["one", "new 1"] { kept.copy(text, 4, to: store, limit: 3) } } }
            store.waitForWrites()
        }) else { return }
        store.trim(to: 20)
        store.waitForWrites()
        let texts = copies.again ? ["new 1", "one"] : (max(copies.count - 2, 1)...copies.count).reversed().map { "new \($0)" }
        #expect(store.items.map(\.text) == texts + old.prefix(3 - texts.count).map(\.text), "\(store.items)")
        #expect(kept.opened().items == store.items, "\(kept.files())")
    }

    @Test func whatIsCopiedBeforeTheFirstReadIsAddedToWhatWasSaved() throws {
        let (old, store) = (before(), ClipboardStore(url: kept.url))
        kept.copy("new", 3, to: store)
        store.waitForWrites()
        store.load(limit: 20)
        try expectAll(["new"], then: old, in: store)
    }

    @Test func anImageMissingWhenALowerNumberIsSetDoesNotComeBack() throws {
        let store = kept.opened()
        kept.copy(kept.image(1), 1, to: store)
        kept.copy("one", 2, to: store)
        store.waitForWrites()
        let id = try #require(store.items.last?.image?.id)
        let image = try #require(store.imageFile(id))
        let away = kept.folder.appendingPathComponent("away.png")
        try FileManager.default.moveItem(at: image, to: away)
        #expect(kept.opened(limit: 1).items.map(\.text) == ["one"])
        try FileManager.default.createDirectory(at: image.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: away, to: image)
        #expect(kept.opened().items.map(\.text) == ["one"], "\(kept.files())")
    }

    @Test(arguments: Hindrance.allCases)
    func imagesThatNoLongerFitAreDeletedWhileTheFileIsUnreadable(hindrance: Hindrance) throws {
        let (old, store) = (before(), ClipboardStore(url: kept.url))
        guard try whileUnreadable(hindrance, {
            store.load(limit: 3)
            for byte: UInt8 in [1, 2, 3, 4] { kept.copy(kept.image(byte), Double(byte) + 2, to: store, limit: 1) }
            store.waitForWrites()
            #expect(store.items.count == 1 && kept.imageFiles().count == 4, "\(kept.files())")
        }) else { return }
        store.load(limit: 3)
        store.waitForWrites()
        #expect(kept.opened().items == store.items && kept.imageFiles().count == 2, "\(old) \(kept.files())")
    }

    @Test(arguments: Hindrance.allCases)
    func anImageANumberOfZeroRemovesIsDeletedWhileTheFileStaysUnreadable(hindrance: Hindrance) throws {
        let (old, store) = (before(), ClipboardStore(url: kept.url))
        _ = try whileUnreadable(hindrance) {
            store.load(limit: 3)
            #expect(kept.copy(kept.image(2), 3, to: store, limit: 3))
            store.waitForWrites()
            #expect(kept.imageFiles().count == 4)
            store.load(limit: 0)
            store.waitForWrites()
            #expect(store.items.isEmpty && kept.imageFiles().count == 2, "\(old) \(kept.files())")
        }
    }

    @Test(arguments: Hindrance.allCases)
    func imagesReplacedWhileOthersAreBeingDeletedAreDeletedToo(hindrance: Hindrance) throws {
        let (old, store) = (before(), ClipboardStore(url: kept.url))
        _ = try whileUnreadable(hindrance) {
            for byte: UInt8 in 2...250 {
                kept.copy(kept.image(byte), 3, to: store, limit: 1)
                Thread.sleep(forTimeInterval: Double(byte % 50) * 0.00001)
                kept.copy("text \(byte)", 4, to: store, limit: 1)
            }
            store.waitForWrites()
            #expect(kept.imageFiles().count == 2, "\(old) \(kept.imageFiles().count)")
        }
    }

    enum Emptied: CaseIterable { case whenOpened, onceOpened, beforeOpening }

    @Test(arguments: Emptied.allCases)
    func aNumberOfZeroLeavesNothingOnTheDisk(emptied: Emptied) {
        _ = before()
        let store = emptied == .onceOpened ? kept.opened() : ClipboardStore(url: kept.url)
        if emptied == .whenOpened { store.load(limit: 0) } else { store.trim(to: 0) }
        store.waitForWrites()
        #expect(store.items.isEmpty && kept.opened().items.isEmpty && kept.imageFiles().isEmpty, "\(kept.files())")
    }

    @Test func imagesLeftWithoutAHistoryAreDeletedWhenItIsOpened() throws {
        _ = before()
        try FileManager.default.removeItem(at: kept.url)
        #expect(kept.imageFiles().count == 2)
        #expect(kept.opened(limit: 0).items.isEmpty && kept.imageFiles().isEmpty, "\(kept.files())")
    }

    @Test func aDamagedHistoryPutAsideKeepsItsImagesWhenOpened() throws {
        _ = before()
        try Data("cut off".utf8).write(to: kept.url)
        for _ in 0..<2 { #expect(kept.opened().items.isEmpty && kept.imageFiles().count == 2, "\(kept.files())") }
        let store = kept.opened()
        kept.copy(kept.image(2), 3, to: store)
        store.waitForWrites()
        #expect(kept.opened().items == store.items && kept.imageFiles().count == 4, "\(kept.files())")
        store.clear()
        store.waitForWrites()
        #expect(kept.imageFiles().isEmpty && !kept.files().contains { $0.contains("unreadable") }, "\(kept.files())")
    }

    @Test(arguments: Hindrance.allCases, [1, 2] as [UInt8])
    func anImageCopiedBeforeTheHistoryIsFoundDamagedIsKept(hindrance: Hindrance, image: UInt8) throws {
        _ = before()
        try Data("cut off".utf8).write(to: kept.url)
        let store = ClipboardStore(url: kept.url)
        guard try whileUnreadable(hindrance, {
            kept.copy(kept.image(image), 3, to: store)
            store.waitForWrites()
        }) else { return }
        store.load(limit: 20)
        store.waitForWrites()
        let id = try #require(store.items.first?.image?.id)
        #expect(try Data(contentsOf: #require(store.imageFile(id))) == kept.image(image).png)
        #expect(kept.opened().items == store.items && kept.imageFiles().count == 4, "\(kept.files())")
        kept.copy("newer", 4, to: store, limit: 1)
        store.waitForWrites()
        #expect(kept.imageFiles().count == 2 && kept.imageFiles().allSatisfy { $0.contains("unreadable") }, "\(kept.files())")
    }

    @Test(arguments: [false, true])
    func anImageWhoseThumbnailCouldNotBeSavedLeavesNothing(isRead: Bool) {
        _ = before()
        let (store, held) = (isRead ? kept.opened() : ClipboardStore(url: kept.url), HeldFiles(failing: "-small.png"))
        for _ in 0..<2 { held.released.signal() }
        var platform = Platform.current
        platform.files = held
        #expect(!Platform.$override.withValue(platform) { kept.copy(kept.image(2), 3, to: store) })
        store.waitForWrites()
        #expect(kept.imageFiles().count == 2 && kept.opened().items.count == 2, "\(kept.files())")
    }

    @Test func aDamagedHistoryIsNotPutAsideWhileAnImageIsBeingSaved() async throws {
        _ = before()
        try Data("cut off".utf8).write(to: kept.url)
        let (store, held, image) = (ClipboardStore(url: kept.url), HeldFiles(), kept.image(1))
        let done = DispatchSemaphore(value: 0)
        var platform = Platform.current
        platform.files = held
        let slow = platform
        Thread.detachNewThread {
            Platform.$override.withValue(slow) { _ = store.record(image, at: ClipboardStoreTests.start, limit: 20, generation: 0) }
            done.signal()
        }
        #expect(await Timing.eventually { held.started.wait(timeout: .now()) == .success }, "an image is being written")
        held.released.signal()
        #expect(await Timing.eventually { held.started.wait(timeout: .now()) == .success }, "its thumbnail is being written")
        Thread.detachNewThread {
            store.load(limit: 20)
            done.signal()
        }
        try await Task.sleep(for: .milliseconds(100))
        for _ in 0..<4 { held.released.signal() }
        for _ in 0..<2 { #expect(await Timing.eventually { done.wait(timeout: .now()) == .success }) }
        store.waitForWrites()
        #expect(store.items.count == 1 && kept.opened().items == store.items, "\(store.items) \(kept.files())")
    }

    @Test func aNumberSetAgainDoesNotWaitForAnImageBeingSaved() async {
        let (store, held, image) = (kept.opened(), HeldFiles(), kept.image(1))
        let (saved, loaded) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
        var platform = Platform.current
        platform.files = held
        let slow = platform
        Thread.detachNewThread {
            Platform.$override.withValue(slow) { _ = store.record(image, at: ClipboardStoreTests.start, limit: 20, generation: 0) }
            saved.signal()
        }
        #expect(await Timing.eventually { held.started.wait(timeout: .now()) == .success }, "an image is being written")
        Thread.detachNewThread {
            store.load(limit: 20)
            loaded.signal()
        }
        #expect(await Timing.eventually { loaded.wait(timeout: .now()) == .success }, "the number is set meanwhile")
        for _ in 0..<4 { held.released.signal() }
        #expect(await Timing.eventually { saved.wait(timeout: .now()) == .success })
        store.waitForWrites()
        #expect(store.items.count == 1)
    }

    @Test(arguments: [0, 1, 2])
    func aNumberSetWhileAnImageIsBeingSavedHoldsForItToo(limit: Int) async {
        let store = kept.opened()
        kept.copy("one", 1, to: store)
        kept.copy("two", 2, to: store)
        store.waitForWrites()
        let (held, image, saved) = (HeldFiles(), kept.image(1), DispatchSemaphore(value: 0))
        var platform = Platform.current
        platform.files = held
        let slow = platform
        Thread.detachNewThread {
            Platform.$override.withValue(slow) { _ = store.record(image, at: ClipboardStoreTests.start + 3, limit: 20, generation: 0) }
            saved.signal()
        }
        #expect(await Timing.eventually { held.started.wait(timeout: .now()) == .success }, "an image is being written")
        store.trim(to: limit)
        for _ in 0..<4 { held.released.signal() }
        #expect(await Timing.eventually { saved.wait(timeout: .now()) == .success })
        store.waitForWrites()
        #expect(store.items.count == limit && kept.opened().items == store.items, "\(store.items)")
        #expect(kept.imageFiles().count == (limit == 0 ? 0 : 2), "\(kept.files())")
    }

    @Test func whatWasCopiedBeforeTheNumberWasZeroStaysAwayOnceItIsHigher() async {
        let store = kept.opened()
        let (held, image, saved, copied) = (HeldFiles(), kept.image(1), DispatchSemaphore(value: 0), store.now)
        var platform = Platform.current
        platform.files = held
        let slow = platform
        Thread.detachNewThread {
            Platform.$override.withValue(slow) { _ = store.record(image, at: ClipboardStoreTests.start + 3, limit: 20, generation: 0) }
            saved.signal()
        }
        #expect(await Timing.eventually { held.started.wait(timeout: .now()) == .success }, "an image is being written")
        store.trim(to: 0)
        let whileZero = store.now
        store.trim(to: 20)
        for _ in 0..<4 { held.released.signal() }
        #expect(await Timing.eventually { saved.wait(timeout: .now()) == .success })
        #expect(!store.record("one", at: ClipboardStoreTests.start + 4, limit: 20, asOf: copied))
        #expect(!store.record("two", at: ClipboardStoreTests.start + 5, limit: 0, asOf: whileZero))
        store.waitForWrites()
        #expect(store.items.isEmpty && kept.opened().items.isEmpty && kept.imageFiles().isEmpty, "\(kept.files())")
    }

    @Test func puttingADamagedHistoryAsideGoesOnWhereItStopped() throws {
        let old = before()
        let base = kept.url.deletingPathExtension().lastPathComponent
        let folder = kept.folder.appendingPathComponent("\(base)-unreadable-5-images")
        let id = try #require(old.first?.image?.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(
            at: kept.folder.appendingPathComponent("\(base)-images/\(id).png"), to: folder.appendingPathComponent("\(id).png"))
        try Data("cut off".utf8).write(to: kept.url)
        #expect(kept.opened().items.isEmpty)
        let aside = kept.files().filter { $0.contains("unreadable") }
        #expect(aside.count == 4 && aside.allSatisfy { $0.hasPrefix("\(base)-unreadable-5") }, "\(kept.files())")
    }

    @Test func nothingIsKeptWithANumberOfZero() {
        let (store, held) = (kept.opened(limit: 0), HeldFiles())
        for _ in 0..<4 { held.released.signal() }
        var platform = Platform.current
        platform.files = held
        #expect(!kept.copy("one", 1, to: store, limit: 0))
        #expect(!Platform.$override.withValue(platform) { kept.copy(kept.image(1), 2, to: store, limit: 0) })
        #expect(held.started.wait(timeout: .now()) == .timedOut, "no image is written")
        store.waitForWrites()
        #expect(store.items.isEmpty && kept.opened().items.isEmpty && kept.imageFiles().isEmpty, "\(kept.files())")
    }

    @Test func theSameContentSavedTwiceIsCutToTheNumberOnTheDiskToo() throws {
        let store = kept.opened()
        kept.copy("one", 1, to: store)
        store.waitForWrites()
        var file = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: kept.url)) as? [String: Any])
        let item = try #require((file["items"] as? [Any])?.first)
        file["items"] = [item, item]
        try JSONSerialization.data(withJSONObject: file).write(to: kept.url)
        #expect(kept.opened().items.count == 2 && kept.opened(limit: 1).items.count == 1)
        #expect(kept.opened().items.count == 1, "\(kept.opened().items)")
    }

    @Test func aNumberSetAgainWhileItsSaveIsFailingIsSaved() async {
        _ = before()
        let (store, held) = (kept.opened(), HeldFiles(failing: ".json"))
        var platform = Platform.current
        platform.files = held
        Platform.$override.withValue(platform) { store.trim(to: 0) }
        #expect(await Timing.eventually { held.started.wait(timeout: .now()) == .success }, "the save has begun")
        store.trim(to: 0)
        held.released.signal()
        store.waitForWrites()
        #expect(kept.opened().items.isEmpty && kept.imageFiles().isEmpty, "\(kept.files())")
    }

    #if !os(Windows)
    @Test func aNumberOfZeroThatCouldNotBeSavedIsSavedTheNextTimeItIsSet() throws {
        _ = before()
        let store = kept.opened()
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: kept.folder.path)
        store.trim(to: 0)
        store.waitForWrites()
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: kept.folder.path)
        store.load(limit: 0)
        store.waitForWrites()
        #expect(kept.opened().items.isEmpty && kept.imageFiles().isEmpty, "\(kept.files())")
    }

    @Test(arguments: [0o555, 0], [false, true])
    func whatCouldNotBeEmptiedIsEmptiedTheNextTime(permissions: Int, copiesNext: Bool) throws {
        _ = before()
        let aside = kept.folder.appendingPathComponent(kept.url.deletingPathExtension().lastPathComponent + "-unreadable-1.json")
        try Data("old".utf8).write(to: aside)
        let store = kept.opened()
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: kept.folder.path)
        store.clear()
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: kept.folder.path)
        if copiesNext { kept.copy("new", 3, to: store) } else { store.load(limit: 20) }
        store.waitForWrites()
        #expect(kept.opened().items.map(\.text) == (copiesNext ? ["new"] : []), "\(kept.files())")
        #expect(kept.imageFiles().isEmpty && !kept.files().contains { $0.contains("unreadable") }, "\(kept.files())")
    }

    #if !os(Windows)
    @Test func aFolderInPlaceOfTheFileThatCouldNotBeEmptiedMakesWayForNewCopies() throws {
        let store = kept.opened()
        let inside = kept.url.appendingPathComponent("inside")
        try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: kept.folder.path)
        store.clear()
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: kept.folder.path)
        kept.copy("after", 3, to: store)
        store.waitForWrites()
        #expect(kept.opened().items.map(\.text) == ["after"], "\(kept.files())")
    }
    #endif

    @Test func anImageThatCouldNotBeDeletedIsDeletedTheNextTimeAndNewerCopiesStay() throws {
        let store = kept.opened()
        kept.copy(kept.image(1), 1, to: store)
        store.waitForWrites()
        let id = try #require(store.items.first?.image?.id)
        let images = try #require(store.imageFile(id)).deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: images.path)
        store.clear()
        guard FileManager.default.fileExists(atPath: images.path) else { return }
        kept.copy("new", 3, to: store)
        store.waitForWrites()
        #expect(kept.opened().items.map(\.text) == ["new"], "\(kept.files())")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: images.path)
        store.load(limit: 20)
        store.waitForWrites()
        #expect(kept.imageFiles().isEmpty && kept.opened().items.map(\.text) == ["new"], "\(kept.files())")
    }

    @Test func imagesThatCouldNotBeReachedAreKept() throws {
        let old = before()
        let images = kept.folder.appendingPathComponent(kept.url.deletingPathExtension().lastPathComponent + "-images")
        let store = ClipboardStore(url: kept.url)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: images.path)
        store.load(limit: 20)
        kept.copy("new", 3, to: store)
        store.waitForWrites()
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: images.path)
        store.load(limit: 20)
        try expectAll(["new"], then: old, in: store)
    }

    @Test func aNumberOfZeroHoldsWhileTheImagesCouldNotBeReached() throws {
        _ = before()
        let images = kept.folder.appendingPathComponent(kept.url.deletingPathExtension().lastPathComponent + "-images")
        let store = ClipboardStore(url: kept.url)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: images.path)
        store.load(limit: 0)
        store.waitForWrites()
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: images.path)
        #expect(kept.opened().items.isEmpty && kept.imageFiles().isEmpty, "\(kept.files())")
    }

    @Test func aLowerNumberIsSavedWhenAnImageThatStaysCouldNotBeReached() throws {
        let old = before()
        let images = kept.folder.appendingPathComponent(kept.url.deletingPathExtension().lastPathComponent + "-images")
        let store = ClipboardStore(url: kept.url)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: images.path)
        store.load(limit: 1)
        store.waitForWrites()
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: images.path)
        #expect(kept.opened().items == [old[0]] && store.items == [old[0]] && kept.imageFiles().count == 2, "\(store.items) \(kept.files())")
    }

    @Test func aLowerNumberThatCouldNotBeSavedIsSavedTheNextTimeItIsSet() throws {
        _ = before()
        let store = ClipboardStore(url: kept.url)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: kept.folder.path)
        store.load(limit: 1)
        store.waitForWrites()
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: kept.folder.path)
        guard kept.opened().items.count == 2 else { return }
        store.load(limit: 1)
        store.waitForWrites()
        #expect(store.items.count == 1 && kept.opened().items == store.items, "\(store.items)")
    }
    #endif

    #if !os(Windows)
    @Test func aFileReadLateWhoseNextSaveFailsKeepsItsImages() throws {
        let old = kept.opened(limit: 2)
        kept.copy(kept.image(1), 1, to: old, limit: 2)
        kept.copy("one", 2, to: old, limit: 2)
        old.waitForWrites()
        let store = ClipboardStore(url: kept.url)
        guard try whileUnreadable(.noAccess, { store.load(limit: 2) }) else { return }
        let saved = try Data(contentsOf: kept.url)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: kept.folder.path)
        kept.copy("new", 3, to: store, limit: 2)
        store.waitForWrites()
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: kept.folder.path)
        #expect(try Data(contentsOf: kept.url) == saved && store.items.map(\.text) == ["new", "one"], "\(store.items)")
        #expect(kept.imageFiles().count == 2 && kept.opened(limit: 2).items.count == 2, "\(kept.files())")
        kept.copy("newer", 4, to: store, limit: 2)
        store.waitForWrites()
        #expect(kept.imageFiles().isEmpty, "\(kept.files())")
    }
    #endif

    @Test(arguments: Hindrance.allCases)
    func whatCouldNotBeReadStaysAwayOnceEmptied(hindrance: Hindrance) throws {
        _ = before()
        let store = ClipboardStore(url: kept.url)
        guard try whileUnreadable(hindrance, { store.load(limit: 20) }) else { return }
        store.clear()
        #expect(kept.files().isEmpty, "\(kept.files())")
        kept.copy("after", 3, to: store)
        store.waitForWrites()
        #expect(store.items.map(\.text) == ["after"] && kept.opened().items == store.items, "\(store.items)")
    }

    func whileEmptying(_ store: ClipboardStore, after queued: () -> Void = {}, _ body: () -> Void) async {
        let (held, emptied) = (HeldFiles(), DispatchSemaphore(value: 0))
        var platform = Platform.current
        platform.files = held
        let (slow, image) = (platform, kept.image(2))
        Thread.detachNewThread {
            Platform.$override.withValue(slow) { _ = store.record(image, at: ClipboardStoreTests.start, limit: 20, generation: 0) }
        }
        #expect(await Timing.eventually { held.started.wait(timeout: .now()) == .success }, "an image is being written")
        queued()
        Thread.detachNewThread {
            store.clear()
            emptied.signal()
        }
        #expect(await Timing.eventually { store.generation == 1 }, "emptying waits for the image")
        body()
        for _ in 0..<4 { held.released.signal() }
        #expect(await Timing.eventually { emptied.wait(timeout: .now()) == .success })
        store.waitForWrites()
    }

    @Test func aFileReadWhileTheHistoryIsBeingEmptiedDoesNotComeBack() async {
        _ = before()
        let store = ClipboardStore(url: kept.url)
        let loaded = DispatchSemaphore(value: 0)
        await whileEmptying(store) {
            Thread.detachNewThread {
                store.load(limit: 20)
                loaded.signal()
            }
            #expect(loaded.wait(timeout: .now() + 30) == .success, "read before the history is empty")
        }
        store.waitForWrites()
        #expect(store.items.isEmpty && kept.files().isEmpty, "\(store.items) \(kept.files())")
        kept.copy("after", 3, to: store)
        store.waitForWrites()
        #expect(kept.opened().items.map(\.text) == ["after"], "\(kept.opened().items)")
    }

    @Test func whatIsCopiedWhileTheHistoryIsBeingEmptiedIsKept() async {
        let store = kept.opened()
        await whileEmptying(store, after: { kept.copy("old", 2, to: store) }) { kept.copy("new", 3, to: store) }
        store.waitForWrites()
        #expect(store.items.map(\.text) == ["new"] && kept.opened().items == store.items, "\(store.items) \(kept.files())")
    }

    @Test(arguments: [0, 1])
    func aTextCopiedBeforeTheNumberIsSetOrTheHistoryEmptiedFollowsIt(limit: Int) {
        let store = kept.opened()
        kept.copy("one", 1, to: store)
        let copied = store.now
        store.trim(to: limit)
        #expect(store.record("two", at: ClipboardStoreTests.start + 2, limit: 20, asOf: copied) == (limit == 1))
        #expect(store.items.map(\.text) == (limit == 1 ? ["two"] : []))
        store.clear()
        #expect(!store.record("three", at: ClipboardStoreTests.start + 3, limit: 20, asOf: copied))
        store.waitForWrites()
        #expect(store.items.isEmpty && kept.opened().items.isEmpty, "\(store.items)")
    }

    @Test func anImageFromBeforeTheHistoryIsEmptiedIsNotWritten() async throws {
        let (store, held, image) = (kept.opened(), HeldFiles(), kept.image(3))
        for _ in 0..<4 { held.released.signal() }
        let copied = DispatchSemaphore(value: 0)
        var platform = Platform.current
        platform.files = held
        let watched = platform
        await whileEmptying(
            store,
            after: {
                Thread.detachNewThread {
                    Platform.$override.withValue(watched) {
                        _ = store.record(image, at: ClipboardStoreTests.start, limit: 20, generation: 0)
                    }
                    copied.signal()
                }
                Thread.sleep(forTimeInterval: 0.2)
            }, {})
        #expect(await Timing.eventually { copied.wait(timeout: .now()) == .success })
        store.waitForWrites()
        #expect(held.started.wait(timeout: .now()) == .timedOut, "no image is written")
        #expect(store.items.isEmpty && kept.files().isEmpty, "\(kept.files())")
    }

    @Test func anImageCopiedWhileTheHistoryIsBeingEmptiedIsKept() async throws {
        let (store, image) = (kept.opened(), kept.image(3))
        let copied = DispatchSemaphore(value: 0)
        await whileEmptying(store) {
            Thread.detachNewThread {
                _ = store.record(image, at: ClipboardStoreTests.start, limit: 20, generation: 1)
                copied.signal()
            }
        }
        #expect(await Timing.eventually { copied.wait(timeout: .now()) == .success })
        store.waitForWrites()
        let id = try #require(store.items.first?.image?.id)
        #expect(try Data(contentsOf: #require(store.imageFile(id))) == image.png)
        #expect(kept.opened().items == store.items && store.items.count == 1, "\(store.items) \(kept.files())")
    }
}

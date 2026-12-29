import Crypto
import Foundation

public final class ClipboardStore: @unchecked Sendable {
    public struct CopiedImage: Sendable {
        public var png: Data
        public var thumbnail: Data?
        public var width: Int
        public var height: Int

        public init(png: Data, thumbnail: Data?, width: Int, height: Int) {
            (self.png, self.thumbnail, self.width, self.height) = (png, thumbnail, width, height)
        }
    }

    private struct File: Codable {
        struct Image: Codable {
            var id: String
            var width: Int
            var height: Int
            var bytes: Int
        }

        struct Item: Codable {
            var text: String
            var image: Image?
            var copiedAt: Date
        }

        var items: [Item]
        var noteShown: Bool?
    }

    struct Moment: Equatable {
        var generation = 0
        var timesSet = 0
        var timesZero = 0
    }

    private struct State {
        var items: [ClipboardHistoryItem] = []
        var noteShown = false
        var now = Moment()
        var lastLimit = 0
        var unreadCopies = ClipboardUnreadCopies()
        var wasRead = false
        var unsaved = false
        var writing = false
        var imagesLeft = false
        var asideLeft = false
        var fileLeft = false
        var emptying = 0
        var savedImages: Set<String> = []
        var imagesAddedUnread: Set<String> = []

        func limit(_ asked: Int, asOf copied: Moment) -> Int {
            guard asked > 0, (copied.generation, copied.timesZero) == (now.generation, now.timesZero) else { return 0 }
            return copied.timesSet == now.timesSet ? asked : lastLimit
        }

        mutating func set(_ limit: Int) {
            (lastLimit, now.timesSet) = (limit, now.timesSet + 1)
            if limit <= 0 { now.timesZero += 1 }
            keep(limit)
        }

        mutating func keep(_ limit: Int, copied: ClipboardHistoryItem? = nil) {
            if copied != nil || items.count > limit { unsaved = true }
            let isNew = copied.map { copied in !items.contains { $0.hasSameContent(as: copied) } } ?? false
            if let copied { items = [copied] + items.filter { !$0.hasSameContent(as: copied) } }
            items = Array(items.prefix(limit))
            if !wasRead { unreadCopies.leave(atMost: limit - items.count, without: isNew ? copied : nil) }
        }

        func isUnused(image id: String) -> Bool {
            !savedImages.contains(id) && (wasRead || imagesAddedUnread.contains(id)) && !items.contains { $0.image?.id == id }
        }

        var needsSaving: Bool { unsaved || writing || imagesLeft || asideLeft }

        mutating func markRead() {
            (wasRead, imagesLeft, unreadCopies, imagesAddedUnread) = (true, true, ClipboardUnreadCopies(), [])
        }
    }

    public static var defaultURL: URL { CorePaths.dataDir.appendingPathComponent("clipboard-history.json") }

    public let url: URL
    private let state = Locked(initialState: State())
    private let fileInUse = NSLock()
    private let writes = DispatchQueue(label: "com.allinoneime.inputmethod.clipboard-store", qos: .utility)
    private let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "ime")

    public init(url: URL = ClipboardStore.defaultURL) {
        self.url = url
    }

    public var items: [ClipboardHistoryItem] { state.withLock { $0.items } }
    var now: Moment { state.withLock { $0.now } }
    public var generation: Int { state.withLock { $0.now.generation } }

    private var imagesURL: URL {
        url.deletingLastPathComponent().appendingPathComponent(baseName + "-images", isDirectory: true)
    }
    private var baseName: String { url.deletingPathExtension().lastPathComponent }
    private var asidePrefix: String { baseName + "-unreadable-" }

    public func load(limit: Int) {
        state.withLock { $0.set(limit) }
        if state.withLock({ !$0.wasRead }) { _ = fileInUse.withLock { readWhatWasUnread() } }
        if state.withLock({ $0.needsSaving }) { write() }
    }

    private func read() {
        let (generation, emptying) = state.withLock { ($0.now.generation, $0.emptying > 0) }
        guard !emptying else { return }
        let data: Data
        do { data = try Data(contentsOf: url) } catch CocoaError.fileReadNoSuchFile {
            return state.withLock { $0.markRead() }
        } catch {
            var folder: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &folder), folder.boolValue { return moveAside() }
            return failed("read", error)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let file = try? decoder.decode(File.self, from: data) else { return moveAside() }
        let read = file.items.compactMap(item)
        state.withLock { state in
            guard state.now.generation == generation else { return }
            let items = state.items + state.unreadCopies.left(of: read)
            state.items = items
            state.noteShown = state.noteShown || file.noteShown == true
            state.savedImages = Self.images(read)
            state.markRead()
            if items != read || read.count < file.items.count { state.unsaved = true }
        }
    }

    @discardableResult
    public func record(_ text: String, at date: Date, limit: Int) -> Bool {
        record(text, at: date, limit: limit, asOf: now)
    }

    func record(_ text: String, at date: Date, limit: Int, asOf copied: Moment) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            ClipboardHistoryItem.keeps(text)
        else { return false }
        return insert(ClipboardHistoryItem(text: text, copiedAt: date), limit: limit, asOf: copied)
    }

    @discardableResult
    public func record(_ image: CopiedImage, at date: Date, limit: Int, generation: Int) -> Bool {
        let copied = now
        guard image.png.count <= ClipboardHistoryImage.maxBytes, copied.generation == generation else { return false }
        let id = Self.id(image)
        return writes.sync {
            fileInUse.lock()
            defer { fileInUse.unlock() }
            guard state.withLock({ $0.limit(limit, asOf: copied) > 0 }), save(image, id: id) else { return false }
            let kept = ClipboardHistoryImage(
                id: id, width: image.width, height: image.height, bytes: image.png.count, thumbnail: thumbnail(id))
            return insert(ClipboardHistoryItem(image: kept, copiedAt: date), limit: limit, asOf: copied)
        }
    }

    public func isNewest(_ image: CopiedImage) -> Bool { items.first?.image?.id == Self.id(image) }

    private static func id(_ image: CopiedImage) -> String {
        SHA256.hash(data: image.png).map { String(format: "%02x", $0) }.joined()
    }

    public func trim(to limit: Int) {
        let toSave = state.withLock { state -> Bool in
            state.set(limit)
            return !state.wasRead || state.needsSaving
        }
        if toSave { write() }
    }

    public func clear() {
        state.withLock {
            $0.now.generation += 1
            $0 = State(now: $0.now, lastLimit: $0.lastLimit, wasRead: true, emptying: $0.emptying + 1)
        }
        defer { state.withLock { $0.emptying -= 1 } }
        writes.sync {
            fileInUse.lock()
            defer { fileInUse.unlock() }
            let erased = erase()
            let unsaved = state.withLock { state -> Bool in
                (state.savedImages, state.asideLeft, state.fileLeft) = ([], true, !erased)
                state.unsaved = !erased || !state.items.isEmpty || state.noteShown
                return state.unsaved
            }
            deleteLeftovers()
            if unsaved { write() }
        }
    }

    private func erase() -> Bool {
        unlessMissing("delete") { try FileManager.default.removeItem(at: url) }
    }

    private func unlessMissing(_ what: String, _ body: () throws -> Void) -> Bool {
        do { try body() } catch CocoaError.fileNoSuchFile { return true } catch CocoaError.fileReadNoSuchFile { return true } catch {
            failed(what, error)
            return false
        }
        return true
    }

    public func firstShowing() -> Bool {
        let first = state.withLock { state -> Bool in
            defer { state.noteShown = true }
            if !state.noteShown { state.unsaved = true }
            return !state.noteShown
        }
        if first { write() }
        return first
    }

    public func imageFile(_ id: String) -> URL? {
        items.contains { $0.image?.id == id } ? imageURL(id) : nil
    }

    public static func imagePath(thumbnail: String) -> String? {
        guard thumbnail.hasSuffix(smallSuffix), thumbnail.contains("-images/") || thumbnail.contains("-images\\") else { return nil }
        return String(thumbnail.dropLast(smallSuffix.count)) + ".png"
    }

    private static let asideImagesSuffix = "-images"
    private static let smallSuffix = "-small.png"

    public func waitForWrites() { writes.sync {} }

    private func insert(_ item: ClipboardHistoryItem, limit: Int, asOf copied: Moment) -> Bool {
        let added = state.withLock { state -> Bool in
            let limit = state.limit(limit, asOf: copied)
            guard limit > 0, state.items.first?.hasSameContent(as: item) != true else { return false }
            state.keep(limit, copied: item)
            return true
        }
        if added { write() } else { removeUnusedImages() }
        return added
    }

    private static func images(_ items: [ClipboardHistoryItem]) -> Set<String> { Set(items.compactMap { $0.image?.id }) }

    private func item(_ read: File.Item) -> ClipboardHistoryItem? {
        guard let image = read.image else { return ClipboardHistoryItem(text: read.text, copiedAt: read.copiedAt) }
        guard Self.isID(image.id) else { return nil }
        let isThere = try? isThere(imageURL(image.id))
        if isThere == false { return nil }
        return ClipboardHistoryItem(
            image: ClipboardHistoryImage(
                id: image.id, width: image.width, height: image.height, bytes: image.bytes,
                thumbnail: isThere == nil ? thumbnailURL(image.id).path : thumbnail(image.id)), copiedAt: read.copiedAt)
    }

    private func isThere(_ file: URL) throws -> Bool {
        do {
            _ = try FileManager.default.attributesOfItem(atPath: file.path)
            return true
        } catch CocoaError.fileReadNoSuchFile { return false } catch CocoaError.fileNoSuchFile { return false }
    }

    private static func isID(_ id: String) -> Bool {
        id.count == 64 && id.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    private func imageURL(_ id: String) -> URL { imagesURL.appendingPathComponent(id + ".png") }
    private func thumbnailURL(_ id: String) -> URL { imagesURL.appendingPathComponent(id + Self.smallSuffix) }

    private func thumbnail(_ id: String) -> String? {
        let file = thumbnailURL(id)
        return FileManager.default.fileExists(atPath: file.path) ? file.path : nil
    }

    private func save(_ image: CopiedImage, id: String) -> Bool {
        do {
            if try !isThere(imageURL(id)) { state.withLock { if !$0.wasRead { $0.imagesAddedUnread.insert(id) } } }
            try FileManager.default.createDirectory(at: imagesURL, withIntermediateDirectories: true)
            let files = Platform.current.files
            try files.writePrivate(image.png, to: imageURL(id))
            if let thumbnail = image.thumbnail { try files.writePrivate(thumbnail, to: thumbnailURL(id)) }
            return true
        } catch {
            failed("save an image", error)
            removeUnusedImages()
            return false
        }
    }

    private func write() {
        onDisk { [self] in save() }
    }

    private func onDisk(_ work: @escaping @Sendable () -> Void) {
        let platform = Platform.current
        writes.async { [self] in
            state.withLock { $0.writing = true }
            defer { state.withLock { $0.writing = false } }
            fileInUse.withLock { Platform.$override.withValue(platform, operation: work) }
        }
    }

    private func save() {
        guard readWhatWasUnread() else { return deleteLeftovers() }
        let (items, noteShown, unsaved) = state.withLock { state in
            defer { state.unsaved = false }
            return (state.items, state.noteShown, state.unsaved)
        }
        guard unsaved else { return deleteLeftovers() }
        if state.withLock({ $0.fileLeft }), erase() { state.withLock { $0.fileLeft = false } }
        let file = File(
            items: items.map { item in
                File.Item(
                    text: item.text,
                    image: item.image.map { File.Image(id: $0.id, width: $0.width, height: $0.height, bytes: $0.bytes) },
                    copiedAt: item.copiedAt)
            }, noteShown: noteShown)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Platform.current.files.writePrivate(try encoder.encode(file), to: url)
            state.withLock { $0.savedImages = Self.images(items) }
        } catch {
            state.withLock { $0.unsaved = true }
            failed("save", error)
        }
        deleteLeftovers()
    }

    private func readWhatWasUnread() -> Bool {
        guard state.withLock({ !$0.wasRead }) else { return true }
        read()
        return state.withLock { $0.wasRead }
    }

    private func removeUnusedImages() {
        onDisk { [self] in deleteLeftovers() }
    }

    private func deleteLeftovers() {
        let imagesLeft = !deleteUnusedImages()
        let asideLeft = state.withLock { $0.asideLeft } && !deleteAside()
        state.withLock { ($0.imagesLeft, $0.asideLeft) = (imagesLeft, asideLeft) }
    }

    private func deleteUnusedImages() -> Bool {
        let state = state.withLock { $0 }
        if state.wasRead, state.savedImages.isEmpty, Self.images(state.items).isEmpty {
            return unlessMissing("delete images") { try FileManager.default.removeItem(at: imagesURL) }
        }
        let deleted = delete(in: imagesURL) { state.isUnused(image: String($0.prefix(64))) }
        if deleted { self.state.withLock { $0.imagesAddedUnread.subtract(state.imagesAddedUnread.filter(state.isUnused)) } }
        return deleted
    }

    private func deleteAside() -> Bool {
        delete(in: url.deletingLastPathComponent()) { $0.hasPrefix(asidePrefix) }
    }

    private func delete(in folder: URL, _ isLeftover: (String) -> Bool) -> Bool {
        var leftovers: [String] = []
        let listed = unlessMissing("list") {
            leftovers = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter(isLeftover)
        }
        return leftovers.reduce(listed) { deleted, name in
            unlessMissing("delete") { try FileManager.default.removeItem(at: folder.appendingPathComponent(name)) } && deleted
        }
    }

    private func unfinishedAside() -> String? {
        let names = Set((try? FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)) ?? [])
        let folders = names.filter { $0.hasPrefix(asidePrefix) && $0.hasSuffix(Self.asideImagesSuffix) }
        return folders.map { String($0.dropLast(Self.asideImagesSuffix.count)) }.first { !names.contains($0 + ".json") }
    }

    private func moveAside() {
        let name = unfinishedAside() ?? "\(asidePrefix)\(Int(Date().timeIntervalSince1970 * 1000))"
        let aside = url.deletingLastPathComponent().appendingPathComponent(name)
        let (added, shared) = state.withLock { ($0.imagesAddedUnread, Self.images($0.items)) }
        let folder = URL(fileURLWithPath: aside.path + Self.asideImagesSuffix, isDirectory: true)
        let what = "move the images of an unreadable file aside"
        var images: [String] = []
        let listed = unlessMissing(what) {
            let names = try FileManager.default.contentsOfDirectory(atPath: imagesURL.path)
            images = names.filter { !added.contains(String($0.prefix(64))) }
            if !images.isEmpty { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        }
        let movedImages = images.reduce(listed) { moved, name in
            unlessMissing(what) {
                let (image, aside) = (imagesURL.appendingPathComponent(name), folder.appendingPathComponent(name))
                if FileManager.default.fileExists(atPath: aside.path) { try FileManager.default.removeItem(at: aside) }
                if shared.contains(String(name.prefix(64))) {
                    try FileManager.default.copyItem(at: image, to: aside)
                } else {
                    try FileManager.default.moveItem(at: image, to: aside)
                }
            } && moved
        }
        guard movedImages else { return }
        let moved = unlessMissing("move an unreadable file aside") {
            try FileManager.default.moveItem(at: url, to: aside.appendingPathExtension("json"))
        }
        if moved { state.withLock { $0.markRead() } }
    }

    private func failed(_ what: String, _ error: Error) {
        log.error("clipboard history: could not \(what): \(String(describing: type(of: error)))")
    }
}

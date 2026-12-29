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

    private struct Change {
        var copied: ClipboardHistoryItem?
        var limit: Int

        func applied(to items: [ClipboardHistoryItem]) -> [ClipboardHistoryItem] {
            guard let copied else { return Array(items.prefix(limit)) }
            return Array(([copied] + items.filter { !ClipboardStore.same($0, copied) }).prefix(limit))
        }
    }

    private struct State {
        var items: [ClipboardHistoryItem] = []
        var noteShown = false
        var generation = 0
        var changesBeforeRead: [Change] = []
        var unread = false
        var wasRead = false
        var saveFailed = false
        var emptying = 0
        var savedImages: Set<String> = []

        mutating func make(_ change: Change) {
            items = change.applied(to: items)
            if !wasRead { changesBeforeRead.append(change) }
        }

        mutating func markRead() { (unread, wasRead, changesBeforeRead) = (false, true, []) }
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
    public var generation: Int { state.withLock { $0.generation } }

    private var imagesURL: URL {
        url.deletingLastPathComponent().appendingPathComponent(baseName + "-images", isDirectory: true)
    }
    private var baseName: String { url.deletingPathExtension().lastPathComponent }
    private var asidePrefix: String { baseName + "-unreadable-" }

    public func load(limit: Int) {
        trim(to: limit)
        fileInUse.withLock { if state.withLock({ !$0.wasRead }) { read(savesWhatIsLeft: true) } }
    }

    private func read(savesWhatIsLeft: Bool) {
        let (generation, emptying) = state.withLock { ($0.generation, $0.emptying > 0) }
        guard !emptying else { return }
        let data: Data
        do { data = try Data(contentsOf: url) } catch CocoaError.fileReadNoSuchFile {
            return state.withLock { $0.markRead() }
        } catch {
            var folder: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &folder), folder.boolValue { return moveAside() }
            state.withLock { if $0.generation == generation { $0.unread = true } }
            return failed("read", error)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let file = try? decoder.decode(File.self, from: data) else { return moveAside() }
        let read = file.items.compactMap(item)
        let leavesSomeOut = state.withLock { state -> Bool in
            guard state.generation == generation else { return false }
            let items = state.changesBeforeRead.reduce(read) { $1.applied(to: $0) }
            state.items = items
            state.noteShown = state.noteShown || file.noteShown == true
            state.savedImages = Self.images(read)
            state.markRead()
            return read.contains { old in !items.contains { Self.same($0, old) } }
        }
        if leavesSomeOut, savesWhatIsLeft { write() } else { removeUnusedImages() }
    }

    @discardableResult
    public func record(_ text: String, at date: Date, limit: Int) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            ClipboardHistoryItem.keeps(text)
        else { return false }
        return insert(ClipboardHistoryItem(text: text, copiedAt: date), limit: limit)
    }

    @discardableResult
    public func record(_ image: CopiedImage, at date: Date, limit: Int, generation: Int) -> Bool {
        guard image.png.count <= ClipboardHistoryImage.maxBytes, self.generation == generation else { return false }
        let id = Self.id(image)
        return writes.sync {
            guard save(image, id: id) else { return false }
            let kept = ClipboardHistoryImage(
                id: id, width: image.width, height: image.height, bytes: image.png.count, thumbnail: thumbnail(id))
            return insert(ClipboardHistoryItem(image: kept, copiedAt: date), limit: limit, generation: generation)
        }
    }

    public func isNewest(_ image: CopiedImage) -> Bool { items.first?.image?.id == Self.id(image) }

    private static func id(_ image: CopiedImage) -> String {
        SHA256.hash(data: image.png).map { String(format: "%02x", $0) }.joined()
    }

    public func trim(to limit: Int) {
        let toSave = state.withLock { state -> Bool in
            let isLonger = state.items.count > limit
            state.make(Change(limit: limit))
            return isLonger || state.unread || state.saveFailed
        }
        if toSave { write() }
    }

    public func clear() {
        state.withLock { $0 = State(generation: $0.generation + 1, wasRead: true, emptying: $0.emptying + 1) }
        defer { state.withLock { $0.emptying -= 1 } }
        writes.sync {
            fileInUse.lock()
            defer { fileInUse.unlock() }
            state.withLock { $0.savedImages = [] }
            let folder = url.deletingLastPathComponent()
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            let aside = names.filter { $0.hasPrefix(asidePrefix) }.map { folder.appendingPathComponent($0) }
            for file in [url, imagesURL] + aside where FileManager.default.fileExists(atPath: file.path) {
                do { try FileManager.default.removeItem(at: file) } catch { failed("delete", error) }
            }
        }
    }

    public func firstShowing() -> Bool {
        let first = state.withLock { state -> Bool in
            defer { state.noteShown = true }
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

    private static let smallSuffix = "-small.png"

    public func waitForWrites() { writes.sync {} }

    private func insert(_ item: ClipboardHistoryItem, limit: Int, generation: Int? = nil) -> Bool {
        let added = state.withLock { state -> Bool in
            guard generation == nil || generation == state.generation else { return false }
            if let first = state.items.first, Self.same(first, item) { return false }
            state.make(Change(copied: item, limit: max(limit, 1)))
            return true
        }
        if added { write() } else { removeUnusedImages() }
        return added
    }

    private static func images(_ items: [ClipboardHistoryItem]) -> Set<String> { Set(items.compactMap { $0.image?.id }) }

    private static func same(_ a: ClipboardHistoryItem, _ b: ClipboardHistoryItem) -> Bool {
        a.image?.id == b.image?.id && a.text == b.text
    }

    private func item(_ read: File.Item) -> ClipboardHistoryItem? {
        guard let image = read.image else { return ClipboardHistoryItem(text: read.text, copiedAt: read.copiedAt) }
        guard Self.isID(image.id), FileManager.default.fileExists(atPath: imageURL(image.id).path) else { return nil }
        return ClipboardHistoryItem(
            image: ClipboardHistoryImage(
                id: image.id, width: image.width, height: image.height, bytes: image.bytes,
                thumbnail: thumbnail(image.id)), copiedAt: read.copiedAt)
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
            try FileManager.default.createDirectory(at: imagesURL, withIntermediateDirectories: true)
            let files = Platform.current.files
            try files.writePrivate(image.png, to: imageURL(id))
            if let thumbnail = image.thumbnail { try files.writePrivate(thumbnail, to: thumbnailURL(id)) }
            return true
        } catch {
            failed("save an image", error)
            return false
        }
    }

    private func write() {
        writes.async { [self] in fileInUse.withLock { save() } }
    }

    private func save() {
        guard readWhatWasUnread() else { return }
        let (items, noteShown) = state.withLock { ($0.items, $0.noteShown) }
        guard !items.isEmpty || noteShown else { return }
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
            state.withLock {
                ($0.savedImages, $0.saveFailed) = (Self.images(items), false)
                $0.markRead()
            }
        } catch {
            state.withLock { $0.saveFailed = true }
            failed("save", error)
        }
        deleteUnusedImages()
    }

    private func readWhatWasUnread() -> Bool {
        guard state.withLock({ $0.unread }) else { return true }
        read(savesWhatIsLeft: false)
        return state.withLock { !$0.unread }
    }

    private func removeUnusedImages() {
        writes.async { [self] in if state.withLock({ !$0.unread }) { deleteUnusedImages() } }
    }

    private func deleteUnusedImages() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: imagesURL.path)) ?? []
        let kept = state.withLock { Self.images($0.items).union($0.savedImages) }
        for name in names where !kept.contains(String(name.prefix(64))) {
            do { try FileManager.default.removeItem(at: imagesURL.appendingPathComponent(name)) } catch { failed("delete an image", error) }
        }
    }

    private func moveAside() {
        state.withLock { $0.markRead() }
        let name = "\(asidePrefix)\(Int(Date().timeIntervalSince1970 * 1000)).json"
        do { try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(name)) } catch {
            failed("move an unreadable file aside", error)
        }
    }

    private func failed(_ what: String, _ error: Error) {
        log.error("clipboard history: could not \(what): \(String(describing: type(of: error)))")
    }
}

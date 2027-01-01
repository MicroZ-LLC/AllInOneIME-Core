import Foundation

public struct ClipboardHistoryImage: Equatable, Hashable, Sendable {
    public static let maxBytes = 10 * 1024 * 1024

    public var id: String
    public var width: Int
    public var height: Int
    public var bytes: Int
    public var thumbnail: String?

    public init(id: String, width: Int, height: Int, bytes: Int, thumbnail: String? = nil) {
        (self.id, self.width, self.height, self.bytes, self.thumbnail) = (id, width, height, bytes, thumbnail)
    }
}

public struct ClipboardHistoryItem: Equatable, Hashable, Sendable {
    public static let maxLength = 100_000

    public static func keeps(_ text: String) -> Bool { text.utf16.count <= maxLength * 4 && text.count <= maxLength }

    public var text: String
    public var image: ClipboardHistoryImage?
    public var copiedAt: Date

    public init(text: String, copiedAt: Date) {
        self.text = text
        self.image = nil
        self.copiedAt = copiedAt
    }

    public init(image: ClipboardHistoryImage, copiedAt: Date) {
        self.text = ""
        self.image = image
        self.copiedAt = copiedAt
    }
}

public enum ClipboardHistoryState: Equatable, Sendable {
    case unavailable
    case recording
    case notAllowed
}

public struct ClipboardHistoryServices {
    @Wired public var state: () -> ClipboardHistoryState
    @Wired public var items: () -> [ClipboardHistoryItem]
    @Wired public var canPassPasteKey: () -> Bool
    @Wired public var firstShowing: () -> Bool
    @Wired public var openPermission: () -> Void
    public var now: () -> Date
    @Wired public var imageData: (String) -> Data?
    @Wired public var imageFile: (String) -> URL?
    @Wired public var clipboardIsNewest: () -> Bool
    @Wired public var clipboardIsAsShown: () -> Bool = { true }
    var takesHeldKeys: (([KeyEvent]) -> Void)?

    public init(
        state: (() -> ClipboardHistoryState)? = nil, items: (() -> [ClipboardHistoryItem])? = nil, canPassPasteKey: (() -> Bool)? = nil,
        firstShowing: (() -> Bool)? = nil, openPermission: (() -> Void)? = nil, now: (() -> Date)? = nil,
        imageData: ((String) -> Data?)? = nil, imageFile: ((String) -> URL?)? = nil, clipboardIsNewest: (() -> Bool)? = nil
    ) {
        _state = Wired(state, else: { .unavailable })
        _items = Wired(items, else: { [] })
        _canPassPasteKey = Wired(canPassPasteKey, else: { false })
        _firstShowing = Wired(firstShowing, else: { false })
        _openPermission = Wired(openPermission, else: {})
        self.now = now ?? { Platform.current.clock.now }
        _imageData = Wired(imageData, else: { _ in nil })
        _imageFile = Wired(imageFile, else: { _ in nil })
        _clipboardIsNewest = Wired(clipboardIsNewest, else: { false })
    }
}

extension Config {
    public static let defaultClipboardHistoryLimit = 20
    public static let clipboardHistoryLimits = 5...100

    public var clipboardHistoryOn: Bool { clipboardHistory != false }

    public var clipboardHistoryKept: Int {
        let limits = Self.clipboardHistoryLimits
        return min(max(clipboardHistoryLimit ?? Self.defaultClipboardHistoryLimit, limits.lowerBound), limits.upperBound)
    }
}

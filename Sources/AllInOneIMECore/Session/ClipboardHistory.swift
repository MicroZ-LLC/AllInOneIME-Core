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
    public var state: () -> ClipboardHistoryState
    public var items: () -> [ClipboardHistoryItem]
    public var canPassPasteKey: () -> Bool
    public var firstShowing: () -> Bool
    public var openPermission: () -> Void
    public var now: () -> Date
    public var imageData: (String) -> Data?
    public var imageFile: (String) -> URL?
    public var clipboardIsNewest: () -> Bool
    public var clipboardIsAsShown: () -> Bool = { true }
    var takesHeldKeys: (([KeyEvent]) -> Void)?

    public init(
        state: @escaping () -> ClipboardHistoryState = { .unavailable }, items: @escaping () -> [ClipboardHistoryItem] = { [] },
        canPassPasteKey: @escaping () -> Bool = { false }, firstShowing: @escaping () -> Bool = { false },
        openPermission: @escaping () -> Void = {}, now: @escaping () -> Date = { Platform.current.clock.now },
        imageData: @escaping (String) -> Data? = { _ in nil }, imageFile: @escaping (String) -> URL? = { _ in nil },
        clipboardIsNewest: @escaping () -> Bool = { false }
    ) {
        self.state = state
        self.items = items
        self.canPassPasteKey = canPassPasteKey
        self.firstShowing = firstShowing
        self.openPermission = openPermission
        self.now = now
        self.imageData = imageData
        self.imageFile = imageFile
        self.clipboardIsNewest = clipboardIsNewest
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

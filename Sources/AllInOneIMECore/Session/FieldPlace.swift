import Foundation

public struct FieldPlace: Equatable, Sendable {
    public var window: String?
    public var label: String?

    static let chatAppsWhoseFieldNamesTheChat: Set<String> = ["com.tinyspeck.slackmacgap"]

    public init(window: String? = nil, label: String? = nil) {
        self.window = window
        self.label = label
    }

    public static func tellsConversationsApart(_ place: FieldPlace?, app: String?) -> Bool {
        guard AppClass(app: app) == .chat else { return true }
        guard chatAppsWhoseFieldNamesTheChat.contains(app?.lowercased() ?? ""), let place else { return false }
        return place.window?.isEmpty == false && place.label?.isEmpty == false
    }
}

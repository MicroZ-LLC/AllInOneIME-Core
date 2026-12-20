import Foundation

public protocol UserLanguages: Sendable {
    var preferred: [String] { get }
}

public struct FoundationUserLanguages: UserLanguages {
    public init() {}

    public var preferred: [String] {
        let languages = Locale.preferredLanguages
        return languages.isEmpty ? ["en"] : languages
    }
}

extension Platform {
    public static var systemUserLanguages: any UserLanguages {
        #if os(Windows)
        return WindowsUserLanguages()
        #else
        return FoundationUserLanguages()
        #endif
    }
}

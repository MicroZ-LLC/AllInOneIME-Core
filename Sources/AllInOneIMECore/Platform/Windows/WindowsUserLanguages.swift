#if os(Windows)
import Foundation
import WinSDK

public struct WindowsUserLanguages: UserLanguages {
    public init() {}

    public var preferred: [String] {
        let languages = Self.windowsList
        return languages.isEmpty ? FoundationUserLanguages().preferred : languages
    }

    static var windowsList: [String] {
        var count: ULONG = 0
        var size: ULONG = 0
        let flags = DWORD(MUI_LANGUAGE_NAME)
        guard GetUserPreferredUILanguages(flags, &count, nil, &size), size > 0 else { return [] }
        var buffer = [WCHAR](repeating: 0, count: Int(size))
        guard GetUserPreferredUILanguages(flags, &count, &buffer, &size) else { return [] }
        return buffer.split(separator: 0).map { String(decoding: $0, as: UTF16.self) }.filter { !$0.isEmpty }
    }
}
#endif

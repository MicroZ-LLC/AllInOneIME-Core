#if os(Windows)
import Foundation
import WinSDK

extension AntigravityBackend {
    static func credentialManagerHasSignIn() -> Bool {
        var (count, found): (DWORD, UnsafeMutablePointer<PCREDENTIALW?>?) = (0, nil)
        let ok = "gemini*".withCString(encodedAs: UTF16.self) { CredEnumerateW($0, 0, &count, &found) }
        guard ok, let found else { return false }
        defer { CredFree(found) }
        return (0..<Int(count)).contains { index in
            found[index]?.pointee.TargetName.map { String(decodingCString: $0, as: UTF16.self).lowercased().contains("antigravity") }
                ?? false
        }
    }
}
#endif

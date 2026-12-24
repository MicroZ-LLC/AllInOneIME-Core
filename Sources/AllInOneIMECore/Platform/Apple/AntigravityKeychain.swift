#if canImport(Security)
import Foundation
import Security

extension AntigravityBackend {
    static func loginKeychainHasSignIn() -> Bool {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "gemini",
                                    kSecAttrAccount as String: "antigravity", kSecReturnAttributes as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }
}
#endif

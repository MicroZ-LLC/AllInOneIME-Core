#if canImport(Security)
import Foundation
import Security

private protocol AuthenticationUIFail { static var fail: CFString { get } }
private enum DeprecatedKeychainConstants: AuthenticationUIFail {
    @available(macOS, deprecated: 11) @available(iOS, deprecated: 14)
    static var fail: CFString { kSecUseAuthenticationUIFail }
}

extension APIKeys.Keychain {
    public static let login = legacyKeychain(asking: true)

    static let quietLogin = legacyKeychain(asking: false)

    public static func dataProtection(group: String, service: String = APIKeys.service,
                                      synchronizable: Bool = true) -> APIKeys.Keychain {
        @Sendable func query(_ account: String?) -> [String: Any] {
            var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                        kSecUseDataProtectionKeychain as String: true, kSecAttrAccessGroup as String: group,
                                        kSecAttrSynchronizable as String: synchronizable ? kCFBooleanTrue! : kCFBooleanFalse!]
            if let account { query[kSecAttrAccount as String] = account }
            return query
        }
        let accessible = (synchronizable ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly) as String
        return APIKeys.Keychain(
            kind: .synced,
            accounts: { (try? accounts(query(nil))) ?? [] },
            attributes: { account in attributes(query(account)) },
            read: { account in try? readKey(query(account)) },
            write: { account, key, label, comment, ending, saved in
                write(query(account), key: key, label: label, comment: comment, ending: ending, saved: saved,
                      adding: [kSecAttrAccessible as String: accessible])
            },
            setComment: { account, comment in
                keychainStatus(SecItemUpdate(query(account) as CFDictionary, [kSecAttrComment as String: comment] as CFDictionary))
            },
            delete: { account in keychainStatus(SecItemDelete(query(account) as CFDictionary)) },
            message: { code in SecCopyErrorMessageString(code, nil) as String? },
            add: { account, key, label, comment, ending, saved in
                add(query(account), key: key, label: label, comment: comment, ending: ending, saved: saved,
                    adding: [kSecAttrAccessible as String: accessible])
            },
            listing: { try accounts(query(nil)) },
            reading: { account in try readKey(query(account)) })
    }

    public static let processIsEntitled: Bool = {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, "keychain-access-groups" as CFString, nil)
        else { return false }
        return (value as? [String])?.contains(KeySync.accessGroup) == true
        #else
        return true
        #endif
    }()

    public static func storedAttributes(service: String, account: String, group: String, eitherSync: Bool) -> [String: Any]? {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecUseDataProtectionKeychain as String: true,
                                    kSecAttrAccessGroup as String: group, kSecReturnAttributes as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        if eitherSync { query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny }
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? [String: Any]
    }

    public static func deleteEitherSync(service: String, account: String, group: String) -> APIKeys.KeychainStatus {
        keychainStatus(SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                      kSecAttrAccount as String: account, kSecUseDataProtectionKeychain as String: true,
                                      kSecAttrAccessGroup as String: group,
                                      kSecAttrSynchronizable as String: kSecAttrSynchronizableAny] as CFDictionary))
    }

    public static func legacyKeychain(service: String = APIKeys.service, asking: Bool) -> APIKeys.Keychain {
        @Sendable func query(_ account: String?) -> [String: Any] {
            var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
            #if os(macOS)
            query[kSecUseDataProtectionKeychain as String] = false
            #endif
            if let account { query[kSecAttrAccount as String] = account }
            return query
        }
        @Sendable func reading(_ account: String) throws -> String? {
            guard !asking else { return try readKey(query(account)) }
            var silent = query(account)
            silent[kSecUseAuthenticationUI as String] = (DeprecatedKeychainConstants.self as any AuthenticationUIFail.Type).fail
            return try withoutAsking { try readKey(silent) }
        }
        return APIKeys.Keychain(
            kind: .legacy,
            accounts: { (try? accounts(query(nil))) ?? [] },
            attributes: { account in attributes(query(account)) },
            read: { account in try? reading(account) },
            write: { account, key, label, comment, ending, saved in
                let set = { write(query(account), key: key, label: label, comment: comment, ending: ending, saved: saved, adding: [:]) }
                return asking ? set() : withoutAsking(set)
            },
            setComment: { account, comment in
                keychainStatus(SecItemUpdate(query(account) as CFDictionary, [kSecAttrComment as String: comment] as CFDictionary))
            },
            delete: { account in
                asking ? keychainStatus(SecItemDelete(query(account) as CFDictionary))
                    : withoutAsking { keychainStatus(SecItemDelete(query(account) as CFDictionary)) }
            },
            message: { code in SecCopyErrorMessageString(code, nil) as String? },
            add: { account, key, label, comment, ending, saved in
                let set = { add(query(account), key: key, label: label, comment: comment, ending: ending, saved: saved, adding: [:]) }
                return asking ? set() : withoutAsking(set)
            },
            listing: { try accounts(query(nil)) },
            reading: reading)
    }

    private static func withoutAsking<T>(_ body: () throws -> T) rethrows -> T {
        #if os(macOS)
        SecKeychainSetUserInteractionAllowed(false)
        defer { SecKeychainSetUserInteractionAllowed(true) }
        #endif
        return try body()
    }

    private static func accounts(_ query: [String: Any]) throws -> [String] {
        var query = query
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var items: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &items)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let found = items as? [[String: Any]] else {
            throw APIKeys.KeychainError(status: status, message: SecCopyErrorMessageString(status, nil) as String?)
        }
        return Array(Set(found.compactMap { $0[kSecAttrAccount as String] as? String })).sorted()
    }

    private static func attributes(_ query: [String: Any]) -> APIKeys.ItemAttributes? {
        var query = query
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let found = item as? [String: Any] else { return nil }
        return APIKeys.ItemAttributes(created: found[kSecAttrCreationDate as String] as? Date,
                                      modified: found[kSecAttrModificationDate as String] as? Date,
                                      comment: found[kSecAttrComment as String] as? String,
                                      ending: APIKeys.ending(fromAttribute: found[kSecAttrGeneric as String] as? Data),
                                      label: found[kSecAttrLabel as String] as? String,
                                      saved: APIKeys.saved(fromAttribute: found[kSecAttrDescription as String] as? String))
    }

    private static func readKey(_ query: [String: Any]) throws -> String? {
        var query = query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            throw APIKeys.KeychainError(status: status, message: SecCopyErrorMessageString(status, nil) as String?)
        }
        return (item as? Data).flatMap { String(data: $0, encoding: .utf8) }
    }

    private static func write(_ query: [String: Any], key: String, label: String, comment: String, ending: String?,
                              saved: Date?, adding: [String: Any]) -> APIKeys.KeychainStatus {
        let values = values(key: key, label: label, comment: comment, ending: ending, saved: saved)
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        guard status == errSecItemNotFound else { return keychainStatus(status) }
        let item = query.merging(values) { $1 }.merging(adding) { $1 }
        return keychainStatus(SecItemAdd(item as CFDictionary, nil))
    }

    private static func add(_ query: [String: Any], key: String, label: String, comment: String, ending: String?,
                            saved: Date?, adding: [String: Any]) -> APIKeys.KeychainStatus {
        let item = query.merging(values(key: key, label: label, comment: comment, ending: ending, saved: saved)) { $1 }
            .merging(adding) { $1 }
        return keychainStatus(SecItemAdd(item as CFDictionary, nil))
    }

    private static func values(key: String, label: String, comment: String, ending: String?, saved: Date?) -> [String: Any] {
        var values: [String: Any] = [kSecValueData as String: Data(key.utf8), kSecAttrLabel as String: label,
                                     kSecAttrComment as String: comment,
                                     kSecAttrGeneric as String: APIKeys.endingAttribute(ending)]
        if let saved { values[kSecAttrDescription as String] = APIKeys.savedAttribute(saved) }
        return values
    }

    private static func keychainStatus(_ status: OSStatus) -> APIKeys.KeychainStatus {
        switch status {
        case errSecSuccess: return .ok
        case errSecItemNotFound: return .notFound
        default: return .failed(status)
        }
    }
}

#if os(macOS)
extension KeySync {
    static let appleStores: Stores? = APIKeys.Keychain.processIsEntitled
        ? Stores(login: .login, synced: .dataProtection(group: accessGroup),
                 replaced: .legacyKeychain(service: replacedService, asking: true), quietLogin: .quietLogin,
                 quietReplaced: .legacyKeychain(service: replacedService, asking: false))
        : nil
}
#endif
#endif

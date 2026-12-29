import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum AccountMail {
    private static let key = "hostedAccountMail"
    private static let asking = Locked(initialState: (now: false, waiting: [@Sendable () -> Void]()))

    public static func current() -> String? { current { await fetch() } }

    static func current(fetch: @escaping @Sendable () async -> Bool) -> String? {
        if let kept { return kept.isEmpty ? nil : kept }
        let starts = asking.withLock { asking in
            defer { asking.now = true }
            return !asking.now
        }
        guard starts else { return nil }
        Task.detached(priority: .utility) {
            let found = await fetch()
            let waiting = asking.withLock { asking in
                defer { asking = (false, []) }
                return asking.waiting
            }
            if found { waiting.forEach { $0() } }
        }
        return nil
    }

    static func whenFound(_ call: @escaping @Sendable () -> Void) {
        let waits = asking.withLock { asking in
            if asking.now { asking.waiting.append(call) }
            return asking.now
        }
        if !waits, kept?.isEmpty == false { call() }
    }

    static var kept: String? { Platform.current.defaults.string(forKey: key) }

    static func keep(_ mail: String?) { Platform.current.defaults.set(mail ?? "", forKey: key) }

    static func forget() { Platform.current.defaults.removeValue(forKey: key) }

    @discardableResult
    static func fetch(baseURL: String = HostedService.baseURL, session: URLSession = .shared) async -> Bool {
        guard let token = APIKeys.keychainKey(.hosted),
            let object = try? await HostedAccount.call("/me", method: "GET", body: nil, token: token, baseURL: baseURL, session: session),
            let account = try? HostedAccount.account(object, token: token)
        else { return false }
        HostedAccount.keepMail(account.email, signedInWith: token)
        return account.email != nil
    }
}

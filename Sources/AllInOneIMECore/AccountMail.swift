import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum AccountMail {
    private static let key = "hostedAccountMail"
    private static let asking = Locked(initialState: false)

    public static func current() -> String? {
        if let kept { return kept.isEmpty ? nil : kept }
        let starts = asking.withLock { asking in
            defer { asking = true }
            return !asking
        }
        guard starts else { return nil }
        Task.detached(priority: .utility) {
            await fetch()
            asking.withLock { $0 = false }
        }
        return nil
    }

    static var kept: String? { Platform.current.defaults.string(forKey: key) }

    static func keep(_ mail: String?) { Platform.current.defaults.set(mail ?? "", forKey: key) }

    static func forget() { Platform.current.defaults.removeValue(forKey: key) }

    static func fetch(baseURL: String = HostedService.baseURL, session: URLSession = .shared) async {
        guard let token = APIKeys.keychainKey(.hosted),
            let object = try? await HostedAccount.call("/me", method: "GET", body: nil, token: token, baseURL: baseURL, session: session),
            let account = try? HostedAccount.account(object, token: token)
        else { return }
        HostedAccount.keepMail(account.email, signedInWith: token)
    }
}

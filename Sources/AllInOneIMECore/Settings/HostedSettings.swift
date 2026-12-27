import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public final class HostedSettings: Sendable {
    public typealias Browser = @Sendable (URL, _ accept: @escaping @Sendable (URL) -> Bool) async throws -> Void

    struct State {
        var account: HostedAccount?
        var error: String?
        var loading = false
        var loaded = false
        var signIns = 0
    }

    private let state = Locked(initialState: State())
    private let browser: Browser
    let open: @Sendable (URL) -> Void
    private let session: URLSession

    public init(browser: @escaping Browser, open: @escaping @Sendable (URL) -> Void, session: URLSession = .shared) {
        (self.browser, self.open, self.session) = (browser, open, session)
    }

    var shown: State { state.withLock { $0 } }

    func loadOnce(changed: @escaping @Sendable () -> Void) {
        let starts = state.withLock { state -> Bool in
            guard !state.loaded, state.error == nil, !state.loading else { return false }
            state.loading = true
            return true
        }
        guard starts else { return }
        Task {
            _ = await refresh()
            changed()
        }
    }

    func refresh() async -> String? {
        let signIns = shown.signIns
        do {
            let account = try await HostedAccount.current(session: session)
            state.withLock { if $0.signIns == signIns { $0 = State(account: account, loaded: true, signIns: signIns) } }
            return nil
        } catch {
            let (text, stopped) = (UIText.describe(error), Task.isCancelled)
            state.withLock { if $0.signIns == signIns { ($0.error, $0.loading) = (stopped ? $0.error : text, false) } }
            return text
        }
    }

    func signIn() async throws {
        let signIn = HostedSignIn()
        let found = Locked<String?>(initialState: nil)
        try await browser(signIn.authorizationURL(.email)) { callback in
            guard let code = signIn.code(from: callback) else { return false }
            found.withLock { $0 = code }
            return true
        }
        try Task.checkCancellation()
        guard let code = found.withLock({ $0 }) else { throw NoAnswer() }
        let idToken = try await signIn.idToken(for: code, session: session)
        try Task.checkCancellation()
        let account = try await HostedAccount.signIn(idToken: idToken, session: session)
        state.withLock { $0 = State(account: account, loaded: true, signIns: $0.signIns + 1) }
    }

    func signOut() throws {
        try HostedAccount.signOut()
        state.withLock { $0 = State(signIns: $0.signIns + 1) }
    }

    struct NoAnswer: LocalizedError, InterfaceDescribedError {
        var interfaceDescription: String? { tr("没有拿到登录结果", "The sign-in didn't come back") }
        var errorDescription: String? { interfaceDescription }
    }
}

extension SettingsSchema {
    static let hostedAccountField = "hosted.account"
    static let hostedUsageField = "hosted.usage"
    static let hostedSubscriptionField = "hosted.subscription"

    func hostedFields() -> [Field] {
        guard let hosted else { return [] }
        guard keySource(.hosted) != .none else {
            var account = Field(
                id: Self.hostedAccountField, kind: .button, label: tr("用邮箱登录 / 注册", "Sign in / Sign up with Email"),
                help: tr(
                    "登录后每天免费 200 次，不用自己的 AWS 或 API key。",
                    "Signed in, you get 200 free requests a day, without an AWS account or API key of your own."))
            account.actions = [SettingsAction.signIn]
            return [account]
        }
        let shown = hosted.shown
        var account = Field(id: Self.hostedAccountField, kind: .button, label: tr("账号", "Account"), help: shown.account?.email)
        account.actions = [SettingsAction.signOut]
        var usage = Field(
            id: Self.hostedUsageField, kind: .button, label: tr("今天免费", "Free today"),
            help: shown.account.map { "\($0.freeRemaining) / \($0.freeLimit)" })
        usage.actions = [SettingsAction.refresh]
        usage.status = shown.error
        guard let known = shown.account else { return [account, usage] }
        return [account, usage, subscription(known)]
    }

    private func subscription(_ account: HostedAccount) -> Field {
        let left = account.isSubscribed || account.credits > 0 ? "\(account.credits)" : tr("未订阅", "None", key: "account.notSubscribed")
        let note = tr(
            "先用每天的免费次数，用完再用订阅的次数。付款在浏览器里完成，完成后点「刷新」。",
            "The day's free requests are used first, then the subscription's. Payment happens in the browser; click Refresh afterwards.")
        var field = Field(
            id: Self.hostedSubscriptionField, kind: .button, label: tr("订阅剩余", "Subscription") + tr("：", ": ") + left, help: note)
        field.actions = [account.isSubscribed ? SettingsAction.manageSubscription : SettingsAction.subscribe]
        return field
    }
}

extension SettingsAction {
    public static let signIn = "signIn"
    public static let signOut = "signOut"
    public static let refresh = "refresh"
    public static let subscribe = "subscribe"
    public static let manageSubscription = "manageSubscription"
}

extension HostedSettings {
    func perform(_ action: SettingsAction) async -> String? {
        guard action.name == SettingsAction.signIn else { return await refresh() }
        do {
            try await signIn()
            return nil
        } catch {
            return UIText.describe(error)
        }
    }

    func performNow(_ action: SettingsAction) -> String? {
        switch action.name {
        case SettingsAction.signOut:
            do { try signOut() } catch { return UIText.describe(error) }
        case SettingsAction.subscribe:
            if let account = shown.account, let sub = account.sub, let url = HostedService.checkoutURL(sub: sub, email: account.email) {
                open(url)
            }
        case SettingsAction.manageSubscription:
            if let url = URL(string: HostedService.portalLink) { open(url) }
        default:
            break
        }
        return nil
    }
}

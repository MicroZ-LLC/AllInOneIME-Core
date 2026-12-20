import Foundation
import Testing
@testable import AllInOneIMECore

enum KS {
    static let base = Date(timeIntervalSince1970: 1_790_000_000)
    static func t(_ seconds: TimeInterval) -> Date { base.addingTimeInterval(seconds) }

    static let openAILabel = "AllInOneIME: OpenAI-compatible API"
    static func replacedLabel(_ label: String) -> String { label + " (replaced)" }

    static func with<T>(_ store: APIKeys.Keychain, _ body: () throws -> T) rethrows -> T {
        var platform = Platform.current
        platform.secrets = store
        platform.processes = NoProcessLauncher()
        return try Platform.$override.withValue(platform) { try body() }
    }

    static func routed(login: KSStore, synced: KSStore, replaced: KSStore = KSStore(.replaced),
                       syncs: @escaping @Sendable () -> Bool) -> APIKeys.Keychain {
        .routed(login: login.keychain, synced: synced.keychain, replaced: replaced.keychain, syncs: syncs)
    }

    typealias Result = (moved: Set<String>, waiting: Set<String>, complete: Bool)

    static func turnOn(_ login: KSStore, synced: KSStore, replaced: KSStore) throws -> Result {
        let moves = try KeySync.merge(from: login.keychain, into: synced.keychain, aside: replaced.keychain)
        return (Set(moves.moved), Set(moves.waiting), moves.isComplete)
    }

    static func silentPass(_ login: KSStore, synced: KSStore, replaced: KSStore) throws -> Result {
        login.interactionAllowed = false
        defer { login.interactionAllowed = true }
        return try turnOn(login, synced: synced, replaced: replaced)
    }

    static func turnOff(_ synced: KSStore, into login: KSStore, replaced: KSStore) throws -> Result {
        let moves = try KeySync.merge(from: synced.keychain, into: login.keychain, aside: replaced.keychain)
        return (Set(moves.moved), Set(moves.waiting), moves.isComplete)
    }

    static func completes(_ body: () throws -> Result) -> Bool { (try? body())?.complete ?? false }

    static func keychainError(_ body: () throws -> Void) -> APIKeys.KeychainError? {
        do {
            try body()
            return nil
        } catch let error as APIKeys.KeychainError {
            return error
        } catch {
            return nil
        }
    }
}

final class KSLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String] = []
    func add(_ entry: String) { lock.withLock { entries.append(entry) } }
    var all: [String] { lock.withLock { entries } }
    func index(of entry: String) -> Int? { all.firstIndex(of: entry) }
    func lastIndex(of entry: String) -> Int? { all.lastIndex(of: entry) }
    func happened(_ first: String, before second: String) -> Bool {
        guard let a = index(of: first), let b = lastIndex(of: second) else { return false }
        return a < b
    }
}

final class KSStore: @unchecked Sendable {
    enum Role { case login, synced, replaced }
    struct Write: Equatable {
        var account: String
        var key: String
        var label: String
        var comment: String
        var ending: String?
    }

    let role: Role
    let name: String
    let log: KSLog
    private let inner = APIKeys.Keychain.inMemory()
    private let lock = NSLock()
    private var dates: [String: Date] = [:]
    private var savedTimes: [String: Date] = [:]
    private var recordedWrites: [Write] = []
    private var recordedDeletes: [String] = []
    private var promptingReads: [String: Int] = [:]
    private var passwordAccounts: Set<String> = []
    private var unreadableAccounts: Set<String> = []
    private var interaction = true
    private var garbledAccounts: Set<String> = []
    private var garbledWritten: Set<String> = []
    private var failingStatus: Int32?
    private var failingDeleteStatus: Int32?
    private var writesBeforeFailing: (count: Int, status: Int32)?
    private var askingActions: [String: () -> Void] = [:]

    init(_ role: Role, _ name: String? = nil, log: KSLog = KSLog()) {
        self.role = role
        self.name = name ?? "\(role)"
        self.log = log
    }

    func seed(_ account: String, _ key: String, label: String = "AllInOneIME: test", host: String = "", modified: Date,
              saved: Date? = nil) {
        _ = inner.write(account, key, label, host, APIKeys.ending(of: key), saved)
        lock.withLock {
            dates[account] = modified
            savedTimes[account] = saved
        }
    }

    func touch(_ account: String, comment: String? = nil, modified: Date) {
        guard inner.attributes(account) != nil else { return }
        if let comment { _ = inner.setComment(account, comment) }
        lock.withLock { dates[account] = modified }
    }

    func needPassword(_ accounts: Set<String>) { lock.withLock { passwordAccounts = accounts } }
    var interactionAllowed: Bool {
        get { lock.withLock { interaction } }
        set { lock.withLock { interaction = newValue } }
    }
    func unreadable(_ accounts: Set<String>) { lock.withLock { unreadableAccounts = accounts } }
    func garble(_ accounts: Set<String>) { lock.withLock { garbledAccounts = accounts } }
    func fail(with status: Int32?) { lock.withLock { failingStatus = status } }
    func failDeletes(with status: Int32?) { lock.withLock { failingDeleteStatus = status } }
    func failWrites(after count: Int, with status: Int32?) {
        lock.withLock { writesBeforeFailing = status.map { (count, $0) } }
    }
    func whileAsking(_ account: String, _ action: @escaping () -> Void) { lock.withLock { askingActions[account] = action } }

    func value(_ account: String) -> String? { inner.read(account) }
    func has(_ account: String) -> Bool { inner.attributes(account) != nil }
    func comment(_ account: String) -> String? { inner.attributes(account)?.comment }
    func modified(_ account: String) -> Date? { attributes(account)?.modified }
    func saved(_ account: String) -> Date? { attributes(account)?.saved }
    var writes: [Write] { lock.withLock { recordedWrites } }
    func lastWrite(_ account: String) -> Write? { writes.last { $0.account == account } }
    var deletes: [String] { lock.withLock { recordedDeletes } }
    func reads(_ account: String) -> Int { lock.withLock { promptingReads[account, default: 0] } }

    private func attributes(_ account: String) -> APIKeys.ItemAttributes? {
        guard var found = inner.attributes(account) else { return nil }
        let (date, saved) = lock.withLock { (dates[account], savedTimes[account]) }
        if let date { found.modified = date }
        found.saved = saved
        return found
    }

    private func changed(_ account: String) { lock.withLock { dates[account] = nil } }

    var keychain: APIKeys.Keychain {
        let inner = self.inner
        var store = inner
        store.accounts = { [self] in
            log.add("\(name).accounts")
            return inner.accounts()
        }
        store.attributes = { [self] account in
            log.add("\(name).attributes:\(account)")
            return attributes(account)
        }
        store.read = { [self] account in
            log.add("\(name).read:\(account)")
            guard inner.attributes(account) != nil else { return nil }
            let (needs, allowed, unreadable, garbled) = lock.withLock {
                (passwordAccounts.contains(account), interaction, unreadableAccounts.contains(account),
                 garbledWritten.contains(account))
            }
            if unreadable || (needs && !allowed) { return nil }
            if needs, let action = lock.withLock({ askingActions.removeValue(forKey: account) }) { action() }
            lock.withLock { promptingReads[account, default: 0] += 1 }
            return garbled ? "garbled-read-back" : inner.read(account)
        }
        store.write = { [self] account, key, label, comment, ending, saved in
            log.add("\(name).write:\(account)")
            if let status = lock.withLock({ failingStatus }) { return .failed(status) }
            let refused: Int32? = lock.withLock {
                guard let budget = writesBeforeFailing else { return nil }
                if budget.count <= 0 { return budget.status }
                writesBeforeFailing = (budget.count - 1, budget.status)
                return nil
            }
            if let refused { return .failed(refused) }
            lock.withLock {
                recordedWrites.append(Write(account: account, key: key, label: label, comment: comment, ending: ending))
                if let saved { savedTimes[account] = saved }
                if garbledAccounts.contains(account) { garbledWritten.insert(account) }
            }
            changed(account)
            return inner.write(account, key, label, comment, ending, saved)
        }
        store.setComment = { [self] account, comment in
            log.add("\(name).setComment:\(account)")
            if let status = lock.withLock({ failingStatus }) { return .failed(status) }
            changed(account)
            return inner.setComment(account, comment)
        }
        store.delete = { [self] account in
            log.add("\(name).delete:\(account)")
            if let status = lock.withLock({ failingStatus ?? failingDeleteStatus }) { return .failed(status) }
            lock.withLock {
                recordedDeletes.append(account)
                savedTimes[account] = nil
                garbledWritten.remove(account)
            }
            changed(account)
            return inner.delete(account)
        }
        switch role {
        case .login, .replaced: store.kind = .legacy
        case .synced: store.kind = .synced
        }
        return store
    }
}

@Suite(.serialized)
struct KeySyncAcceptanceTests {
    @Test func s1_withoutTheEntitlementTheStoreIsTheLoginKeychain() {
        #expect(APIKeys.Keychain.inMemory().kind == .memory)
        #if canImport(Security)
        #expect(APIKeys.Keychain.processIsEntitled == false)
        #expect(APIKeys.Keychain.login.kind == .legacy)
        #expect(Platform.systemSecrets.kind == .legacy)
        #endif
    }

    @Test func s2_syncOffSavesAndReadsUseTheLoginKeychain() throws {
        #expect(ICloudSyncSettings().syncsKeys == false)
        #expect(ICloudSyncSettings(enabled: true).syncsKeys == false)
        var rowOff = ICloudSyncSettings(enabled: true, keys: true)
        rowOff.keys = false
        #expect(rowOff.syncsKeys == false)

        for settings in [ICloudSyncSettings(), ICloudSyncSettings(enabled: true), rowOff] {
            let log = KSLog()
            let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log)
            synced.seed("gemini", "sk-test-synced-gemini-0001", modified: KS.t(500), saved: KS.t(500))
            let store = KS.routed(login: login, synced: synced, syncs: { settings.syncsKeys })

            #expect(store.read("gemini") == nil && !APIKeys.hasKeychainKey(account: "gemini", in: store),
                    "a read while key sync is off used the synced store")

            try APIKeys.save("sk-test-login-openai-0001", account: "openai", label: KS.openAILabel, in: store)
            #expect(login.value("openai") == "sk-test-login-openai-0001")
            #expect(login.lastWrite("openai")?.label == KS.openAILabel)
            #expect(!synced.has("openai"))
            #expect(store.read("openai") == "sk-test-login-openai-0001")

            try APIKeys.save("token-test-hosted-0001", account: "hosted", label: "AllInOneIME: AllInOneIME Cloud", in: store)
            #expect(login.value("hosted") == "token-test-hosted-0001" && !synced.has("hosted"))

            try APIKeys.save("sk-test-login-gemini-0001", account: "gemini", label: "AllInOneIME: Gemini API", in: store)
            #expect(login.value("gemini") == "sk-test-login-gemini-0001")
            #expect(store.read("gemini") == "sk-test-login-gemini-0001", "a read while key sync is off used the synced store")
            #expect(synced.value("gemini") == "sk-test-synced-gemini-0001" && synced.writes.isEmpty && synced.deletes.isEmpty)
        }
    }

    @Test func s3_syncOnOpenAIGoesToSyncedHostedToTheLoginKeychain() throws {
        #expect(ICloudSyncSettings().keys == false)
        let on = ICloudSyncSettings(enabled: true, keys: true)
        #expect(on.syncsKeys == true)
        #expect(ICloudSyncSettings(keys: true).syncsKeys == false)
        let encodedOn = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(on)) as? [String: Any]
        #expect(encodedOn?["keys"] as? Bool == true, "\(String(describing: encodedOn))")
        var rowOff = on
        rowOff.keys = false
        let encodedOff = String(decoding: try JSONEncoder().encode(rowOff), as: UTF8.self)
        #expect(!encodedOff.contains("\"keys\""), "\(encodedOff)")
        let decoded = try JSONDecoder().decode(ICloudSyncSettings.self, from: Data(#"{"enabled": true, "keys": true}"#.utf8))
        #expect(decoded.keys == true && decoded.syncsKeys == true)
        let decodedOff = try JSONDecoder().decode(ICloudSyncSettings.self, from: Data(#"{"enabled": true, "keys": false}"#.utf8))
        #expect(decodedOff.keys == false && decodedOff.syncsKeys == false)

        #expect(APIKeys.neverSynced.contains("hosted"))
        #expect(!APIKeys.neverSynced.contains("openai"))

        let login = KSStore(.login), synced = KSStore(.synced), replaced = KSStore(.replaced)
        let store = KS.routed(login: login, synced: synced, replaced: replaced, syncs: { on.syncsKeys })
        try APIKeys.save("sk-test-synced-openai-0001", account: "openai", label: KS.openAILabel, in: store)
        #expect(synced.value("openai") == "sk-test-synced-openai-0001")
        #expect(!login.has("openai") && !replaced.has("openai"))
        #expect(store.read("openai") == "sk-test-synced-openai-0001")

        try APIKeys.save("token-test-hosted-0001", account: "hosted", label: "AllInOneIME: AllInOneIME Cloud", in: store)
        #expect(login.value("hosted") == "token-test-hosted-0001")
        #expect(!synced.has("hosted") && !replaced.has("hosted"))
        #expect(store.read("hosted") == "token-test-hosted-0001")
    }

    @Test func s4_turningOnNewestWinsAndTheLoginCopyIsRemoved() throws {
        let login = KSStore(.login), synced = KSStore(.synced), replaced = KSStore(.replaced)
        login.seed("openai", "sk-test-login-newer-0001", label: KS.openAILabel, host: "api.openai.com", modified: KS.t(200),
                   saved: KS.t(200))
        synced.seed("openai", "sk-test-synced-older-0001", label: KS.openAILabel, host: "api.openai.com", modified: KS.t(300),
                    saved: KS.t(100))
        login.seed("gemini", "sk-test-login-older-0001", host: "generativelanguage.googleapis.com", modified: KS.t(500),
                   saved: KS.t(100))
        synced.seed("gemini", "sk-test-synced-newer-0001", modified: KS.t(200), saved: KS.t(200))
        let toolAccount = "extension.com.example.tool.token"
        login.seed(toolAccount, "tok-test-login-newer-0001", modified: KS.t(200))
        synced.seed(toolAccount, "tok-test-synced-older-0001", modified: KS.t(100))
        let skewAccount = "extension.com.example.skew.token"
        login.seed(skewAccount, "tok-test-login-skew-0001", modified: KS.t(100), saved: KS.t(100))
        synced.seed(skewAccount, "tok-test-synced-skew-0001", modified: KS.t(100), saved: Date().addingTimeInterval(10 * 86400))
        let nearAccount = "extension.com.example.near.token"
        login.seed(nearAccount, "tok-test-login-near-0001", modified: KS.t(100), saved: Date().addingTimeInterval(-60))
        synced.seed(nearAccount, "tok-test-synced-near-0001", modified: KS.t(100), saved: Date().addingTimeInterval(3600))
        login.seed("anthropic", "sk-test-login-only-0001", label: "AllInOneIME: Claude API", modified: KS.t(100),
                   saved: KS.t(100))
        login.seed("hosted", "token-test-hosted-0001", modified: KS.t(100), saved: KS.t(100))

        let result = try KS.turnOn(login, synced: synced, replaced: replaced)

        #expect(result.complete)
        #expect(synced.value("openai") == "sk-test-login-newer-0001", "the modification date won over the save time")
        #expect(synced.saved("openai") == KS.t(200), "the copy doesn't carry the time its key was saved")
        #expect(synced.value("gemini") == "sk-test-synced-newer-0001", "the modification date won over the save time")
        #expect(synced.value(toolAccount) == "tok-test-login-newer-0001")
        #expect(synced.value(skewAccount) == "tok-test-login-skew-0001", "a save time ten days ahead won")
        #expect(synced.value(nearAccount) == "tok-test-synced-near-0001", "a save time an hour ahead didn't count as itself")
        #expect(synced.value("anthropic") == "sk-test-login-only-0001")
        for account in ["openai", "gemini", toolAccount, skewAccount, nearAccount, "anthropic"] {
            #expect(!login.has(account), "\(account) left in the login keychain: \(login.deletes)")
        }
        #expect(replaced.value("gemini") == "sk-test-login-older-0001", "a login key that lost isn't kept aside")
        #expect(replaced.value(nearAccount) == "tok-test-login-near-0001", "a login key that lost isn't kept aside")
        #expect(replaced.value("openai") == "sk-test-synced-older-0001", "the overwritten synced key is nowhere")
        #expect(replaced.value(toolAccount) == "tok-test-synced-older-0001", "the overwritten synced key is nowhere")
        #expect(replaced.value(skewAccount) == "tok-test-synced-skew-0001", "the overwritten synced key is nowhere")
        #expect(replaced.value("anthropic") == "sk-test-login-only-0001", "a key moved into an empty slot isn't kept aside")
        #expect(replaced.lastWrite("anthropic")?.label == KS.replacedLabel("AllInOneIME: Claude API"))
        #expect(synced.lastWrite("anthropic")?.label == "AllInOneIME: Claude API")
        #expect(login.value("hosted") == "token-test-hosted-0001")
        #expect(!synced.has("hosted") && !replaced.has("hosted"), "the AllInOneIME Cloud sign-in was synced")
    }

    @Test func s5_turningOffCopiesSyncedIntoTheLoginKeychainAndLeavesSyncedAlone() throws {
        let login = KSStore(.login), synced = KSStore(.synced), replaced = KSStore(.replaced)
        synced.seed("openai", "sk-test-synced-openai-0001", label: KS.openAILabel, host: "api.openai.com", modified: KS.t(200),
                    saved: KS.t(200))
        synced.seed("gemini", "sk-test-synced-gemini-0001", modified: KS.t(300), saved: KS.t(300))
        login.seed("gemini", "sk-test-login-gemini-older1", modified: KS.t(400), saved: KS.t(100))
        login.seed("hosted", "token-test-hosted-0001", modified: KS.t(100), saved: KS.t(100))
        let syncedOpenAIStamp = synced.modified("openai"), syncedGeminiStamp = synced.modified("gemini")

        let result = try KS.turnOff(synced, into: login, replaced: replaced)

        #expect(result.complete)
        #expect(login.value("openai") == "sk-test-synced-openai-0001")
        #expect(login.comment("openai") == "api.openai.com")
        #expect(login.lastWrite("openai")?.label == KS.openAILabel)
        #expect(login.saved("openai") == KS.t(200), "the copy doesn't carry the time its key was saved")
        #expect(login.value("gemini") == "sk-test-synced-gemini-0001", "the modification date won over the save time")
        #expect(login.saved("gemini") == KS.t(300))
        #expect(replaced.value("gemini") == "sk-test-login-gemini-older1", "the overwritten login key is nowhere")
        #expect(!replaced.has("hosted"))
        #expect(login.value("hosted") == "token-test-hosted-0001")
        #expect(synced.writes.isEmpty && synced.deletes.isEmpty)
        #expect(synced.value("openai") == "sk-test-synced-openai-0001" && synced.value("gemini") == "sk-test-synced-gemini-0001")
        #expect(synced.modified("openai") == syncedOpenAIStamp && synced.modified("gemini") == syncedGeminiStamp)
        #expect(synced.saved("openai") == KS.t(200) && synced.saved("gemini") == KS.t(300))
    }

    @Test func s6_theMoveCopiesReadsBackThenDeletesTheLoginItem() throws {
        let log = KSLog()
        let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
        login.seed("openai", "sk-test-login-openai-a1b2", label: KS.openAILabel, host: "api.openai.com", modified: KS.t(100))
        let extensionAccount = "extension.com.example.tool.token"
        login.seed(extensionAccount, "tok-test-extension-c3d4", label: "AllInOneIME: Example Tool token", modified: KS.t(100))
        login.seed("hosted", "token-test-hosted-e5f6", label: "AllInOneIME: AllInOneIME Cloud", host: "cloud.example.com",
                   modified: KS.t(100))

        let result = try KS.silentPass(login, synced: synced, replaced: replaced)

        #expect(result.moved == ["openai", extensionAccount])
        #expect(result.waiting.isEmpty && result.complete)

        #expect(synced.lastWrite("openai") == KSStore.Write(account: "openai", key: "sk-test-login-openai-a1b2",
                                                           label: KS.openAILabel, comment: "api.openai.com", ending: "a1b2"))
        #expect(synced.value("openai") == "sk-test-login-openai-a1b2" && synced.comment("openai") == "api.openai.com")
        let tool = synced.lastWrite(extensionAccount)
        #expect(tool?.label == "AllInOneIME: Example Tool token" && tool?.ending == "c3d4" && tool?.comment == "")
        #expect(synced.saved("openai") == KS.t(100) && synced.saved(extensionAccount) == KS.t(100))
        #expect(replaced.lastWrite("openai") == KSStore.Write(account: "openai", key: "sk-test-login-openai-a1b2",
                                                             label: KS.replacedLabel(KS.openAILabel), comment: "api.openai.com",
                                                             ending: "a1b2"), "\(log.all)")
        #expect(replaced.value(extensionAccount) == "tok-test-extension-c3d4")
        #expect(replaced.lastWrite(extensionAccount)?.label == KS.replacedLabel("AllInOneIME: Example Tool token"))
        #expect(replaced.saved("openai") == KS.t(100))

        for account in ["openai", extensionAccount] {
            #expect(!login.has(account), "\(account) left in the login keychain")
            #expect(log.happened("synced.read:\(account)", before: "login.delete:\(account)"), "\(account): \(log.all)")
            #expect(log.happened("replaced.read:\(account)", before: "login.delete:\(account)"), "\(account): \(log.all)")
        }
        #expect(!result.moved.contains("hosted"))
        #expect(login.value("hosted") == "token-test-hosted-e5f6" && !login.deletes.contains("hosted"))
        #expect(!synced.has("hosted") && !replaced.has("hosted"))

        let login2 = KSStore(.login), synced2 = KSStore(.synced)
        login2.seed("openai", "sk-test-login-openai-a1b2", label: KS.openAILabel, host: "api.openai.com", modified: KS.t(100))
        synced2.garble(["openai"])
        let mismatch = try KS.silentPass(login2, synced: synced2, replaced: KSStore(.replaced))
        #expect(!mismatch.moved.contains("openai") && !mismatch.complete)
        #expect(login2.value("openai") == "sk-test-login-openai-a1b2")
        #expect(login2.deletes.isEmpty)
        #expect(!synced2.has("openai"), "the copy that didn't read back was left in the synced store")
    }

    @Test func s7_anItemThatNeedsThePasswordMovesAtItsFirstLoad() throws {
        let login = KSStore(.login), synced = KSStore(.synced), replaced = KSStore(.replaced)
        login.seed("gemini", "sk-test-login-gemini-g7h8", label: "AllInOneIME: Gemini API", modified: KS.t(100))
        login.needPassword(["gemini"])

        let result = try KS.silentPass(login, synced: synced, replaced: replaced)
        #expect(result.waiting == ["gemini"])
        #expect(!result.moved.contains("gemini"))
        #expect(login.has("gemini") && login.deletes.isEmpty)
        #expect(!synced.has("gemini") && !replaced.has("gemini"))
        #expect(login.reads("gemini") == 0)

        let store = KS.routed(login: login, synced: synced, replaced: replaced, syncs: { true })
        let first = KS.with(store) { APIKeys.load(.gemini) }
        #expect(first == "sk-test-login-gemini-g7h8")
        #expect(login.reads("gemini") == 1)
        #expect(synced.value("gemini") == "sk-test-login-gemini-g7h8", "not moved at its first load")
        #expect(synced.saved("gemini") == KS.t(100), "the copy doesn't say when its key was saved")
        #expect(replaced.value("gemini") == "sk-test-login-gemini-g7h8", "moved into an empty slot, yet not kept aside")
        #expect(!login.has("gemini"))
        let again = KS.with(store) { APIKeys.load(.gemini) }
        #expect(again == "sk-test-login-gemini-g7h8")
        #expect(login.reads("gemini") == 1, "the password was asked for again")
    }

    @Test func s8_aDuplicateWhenTheKeysMoveTheNewerWins() throws {
        let log = KSLog()
        let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
        login.seed("openai", "sk-test-login-older-0001", label: KS.openAILabel, modified: KS.t(200))
        synced.seed("openai", "sk-test-synced-newer-0001", label: KS.openAILabel, modified: KS.t(300), saved: KS.t(300))
        login.seed("gemini", "sk-test-login-newer-0001", label: "AllInOneIME: Gemini API", modified: KS.t(300))
        synced.seed("gemini", "sk-test-synced-older-0001", label: "AllInOneIME: Gemini API", modified: KS.t(400),
                    saved: KS.t(200))

        let result = try KS.silentPass(login, synced: synced, replaced: replaced)

        #expect(synced.value("openai") == "sk-test-synced-newer-0001")
        #expect(!result.moved.contains("openai"))
        #expect(replaced.value("openai") == "sk-test-login-older-0001", "a login key that lost isn't kept aside: \(log.all)")
        #expect(replaced.lastWrite("openai")?.label == KS.replacedLabel(KS.openAILabel))
        #expect(!login.has("openai"), "a login key that lost was left where routed reads and merges find it")
        #expect(log.happened("replaced.read:openai", before: "login.delete:openai"),
                "the login key was deleted before its kept copy was read back: \(log.all)")
        #expect(synced.value("gemini") == "sk-test-login-newer-0001", "the modification date won over the save time")
        #expect(synced.saved("gemini") == KS.t(300))
        #expect(result.moved.contains("gemini"))
        #expect(!login.has("gemini"))
        #expect(replaced.value("gemini") == "sk-test-synced-older-0001", "the overwritten synced key is nowhere")
        let store = KS.routed(login: login, synced: synced, replaced: replaced, syncs: { true })
        #expect(store.read("openai") == "sk-test-synced-newer-0001" && store.read("gemini") == "sk-test-login-newer-0001")
    }

    @Test func s9_removeWhileSyncingDeletesEveryCopy() throws {
        let login = KSStore(.login), synced = KSStore(.synced), replaced = KSStore(.replaced)
        synced.seed("openai", "sk-test-synced-openai-0001", modified: KS.t(300))
        login.seed("openai", "sk-test-login-openai-0001", modified: KS.t(100))
        replaced.seed("openai", "sk-test-replaced-openai-0001", modified: KS.t(50))
        synced.seed("gemini", "sk-test-synced-gemini-0001", modified: KS.t(300))
        replaced.seed("gemini", "sk-test-replaced-gemini-0001", modified: KS.t(50))
        let store = KS.routed(login: login, synced: synced, replaced: replaced, syncs: { true })

        try APIKeys.remove(account: "openai", in: store)

        #expect(!synced.has("openai") && !login.has("openai"))
        #expect(!replaced.has("openai"), "the key's replaced copy was left")
        #expect(!APIKeys.hasKeychainKey(account: "openai", in: store) && store.read("openai") == nil)
        #expect(synced.value("gemini") == "sk-test-synced-gemini-0001")
        #expect(replaced.value("gemini") == "sk-test-replaced-gemini-0001")
    }

    @Test func s10_anEmptySaveNeverRemovesAKey() throws {
        for syncing in [true, false] {
            let login = KSStore(.login), synced = KSStore(.synced)
            let store = KS.routed(login: login, synced: synced, syncs: { syncing })
            try APIKeys.save("sk-test-saved-openai-0001", account: "openai", label: KS.openAILabel, in: store)
            #expect((syncing ? synced : login).value("openai") == "sk-test-saved-openai-0001")
            login.seed("hosted", "token-test-hosted-0001", modified: KS.t(100))
            login.seed("gemini", "sk-test-login-gemini-0001", modified: KS.t(100))
            for (account, empty) in [("openai", ""), ("openai", "  \n"), ("hosted", ""), ("gemini", "\t")] {
                #expect(throws: APIKeys.EmptyKey.self) {
                    try APIKeys.save(empty, account: account, label: "AllInOneIME: test", in: store)
                }
            }
            #expect((syncing ? synced : login).value("openai") == "sk-test-saved-openai-0001", "syncing \(syncing)")
            #expect(login.value("hosted") == "token-test-hosted-0001")
            #expect(login.value("gemini") == "sk-test-login-gemini-0001")
            #expect(synced.deletes.isEmpty && login.deletes.isEmpty, "syncing \(syncing)")
            #expect(store.read("openai") == "sk-test-saved-openai-0001")
        }
    }

    @Test func s11_theHostBindingTravelsWithTheSyncedItem() throws {
        let synced = KSStore(.synced)
        let macA = KS.routed(login: KSStore(.login), synced: synced, syncs: { true })
        let macB = KS.routed(login: KSStore(.login), synced: synced, syncs: { true })

        try APIKeys.save("sk-test-synced-openai-0001", account: "openai", label: KS.openAILabel, host: "API.OpenAI.example",
                         in: macA)
        #expect(synced.comment("openai") == "api.openai.example")

        for mac in [macA, macB] {
            let sent = try KS.with(mac) { try APIKeys.load(.openai, for: "api.openai.example") }
            #expect(sent == "sk-test-synced-openai-0001")
            var saved: String?
            do {
                _ = try KS.with(mac) { try APIKeys.load(.openai, for: "relay.other.example") }
            } catch let ProviderError.keyForAnotherHost(provider, host) where provider == .openai {
                saved = host
            }
            #expect(saved == "api.openai.example", "the key went to another host")
        }
    }

    @Test func s12_theKeyCachePicksUpAChangeFromAnotherMac() throws {
        let account = "extension.com.example.keysync-s12.token"
        let synced = KSStore(.synced)
        let store = KS.routed(login: KSStore(.login), synced: synced, syncs: { true })
        try APIKeys.save("tok-test-first-0001", account: account, label: "AllInOneIME: test", in: store)
        #expect(KS.with(store) { APIKeys.keychainKey(account: account) } == "tok-test-first-0001")
        #expect(KS.with(store) { APIKeys.keychainKey(account: account) } == "tok-test-first-0001")
        #expect(synced.reads(account) == 1)

        synced.seed(account, "tok-test-second-0002", label: "AllInOneIME: test", modified: Date().addingTimeInterval(60))
        #expect(KS.with(store) { APIKeys.keychainKey(account: account) } == "tok-test-second-0002")
        #expect(KS.with(store) { APIKeys.keychainKey(account: account) } == "tok-test-second-0002")
        #expect(synced.reads(account) == 2)
    }

    @Test func s13_lockedOrUnentitledIsAKeychainErrorNeverAFallback() throws {
        for status: Int32 in [-25308, -34018] {
            for syncing in [true, false] {
                let login = KSStore(.login), synced = KSStore(.synced)
                let (failing, other) = syncing ? (synced, login) : (login, synced)
                failing.fail(with: status)
                let store = KS.routed(login: login, synced: synced, syncs: { syncing })
                let error = KS.keychainError {
                    try APIKeys.save("sk-test-openai-0001", account: "openai", label: KS.openAILabel, in: store)
                }
                #expect(error?.status == status, "status \(status), syncing \(syncing): \(String(describing: error))")
                #expect(other.writes.isEmpty && other.deletes.isEmpty && !other.has("openai"),
                        "status \(status), syncing \(syncing): fell back to the other store")
            }
        }
    }

    @Test func s14_twoMacsMoveOneAfterTheOtherTheNewerKeyWins() throws {
        let savedHere = KSStore(.synced)
        let before = Date()
        try APIKeys.save("sk-test-saved-now-0001", account: "openai", label: KS.openAILabel,
                         in: KS.routed(login: KSStore(.login), synced: savedHere, syncs: { true }))
        let savedAt = try #require(savedHere.saved("openai"), "APIKeys.save didn't record when the key was saved")
        #expect(savedAt >= before.addingTimeInterval(-2) && savedAt <= Date().addingTimeInterval(2), "\(savedAt)")

        for aFirst in [true, false] {
            let log = KSLog()
            let synced = KSStore(.synced, log: log)
            let loginA = KSStore(.login, "loginA", log: log), replacedA = KSStore(.replaced, "replacedA", log: log)
            let loginB = KSStore(.login, "loginB", log: log), replacedB = KSStore(.replaced, "replacedB", log: log)
            loginA.seed("openai", "sk-test-macA-older-a111", label: KS.openAILabel, host: "api.openai.com", modified: KS.t(100))
            loginB.seed("openai", "sk-test-macB-newer-b222", label: KS.openAILabel, host: "api.openai.com", modified: KS.t(200))
            let macA = KS.routed(login: loginA, synced: synced, replaced: replacedA, syncs: { true })
            let macB = KS.routed(login: loginB, synced: synced, replaced: replacedB, syncs: { true })
            func move(_ login: KSStore, _ replaced: KSStore) throws -> Set<String> {
                try KS.silentPass(login, synced: synced, replaced: replaced).moved
            }
            let order = aFirst ? "A first" : "B first"

            if aFirst {
                #expect(try move(loginA, replacedA).contains("openai"), "\(order)")
                #expect(macA.setComment("openai", "api.openai.com") == .ok)
                #expect(try move(loginB, replacedB).contains("openai"), "\(order): B's newer key lost: \(log.all)")
                #expect(!loginB.has("openai"), "\(order): B's key, moved, was left in its login keychain")
                #expect(replacedB.value("openai") == "sk-test-macA-older-a111", "\(order): A's key is nowhere: \(log.all)")
            } else {
                #expect(try move(loginB, replacedB).contains("openai"), "\(order)")
                #expect(macB.setComment("openai", "api.openai.com") == .ok)
                #expect(try !move(loginA, replacedA).contains("openai"), "\(order): A's older key won: \(log.all)")
                #expect(!loginA.has("openai"), "\(order): A's losing key was left in its login keychain: \(log.all)")
                #expect(replacedB.value("openai") == "sk-test-macB-newer-b222", "\(order): B's move into an empty slot isn't kept")
            }
            #expect(replacedA.value("openai") == "sk-test-macA-older-a111", "\(order): A's key isn't kept on A: \(log.all)")

            #expect(synced.value("openai") == "sk-test-macB-newer-b222", "\(order): \(log.all)")
            #expect(synced.saved("openai") == KS.t(200), "\(order): the synced copy doesn't say when B's key was saved")
            #expect(synced.comment("openai") == "api.openai.com")
            #expect(APIKeys.keyEnding(account: "openai", in: macA) == "b222")
            #expect(macA.read("openai") == "sk-test-macB-newer-b222" && macB.read("openai") == "sk-test-macB-newer-b222", "\(order)")
            #expect(!loginA.has("openai") && !loginB.has("openai"), "\(order)")
            #expect(replacedA.value("openai") == "sk-test-macA-older-a111", "\(order): a routed read took A's kept key")
        }
    }

    @Test func s15_removeWithKeySyncOffLeavesTheSyncedCopy() throws {
        var rowOff = ICloudSyncSettings(enabled: true, keys: true)
        rowOff.keys = false
        for settings in [ICloudSyncSettings(), ICloudSyncSettings(enabled: true), rowOff] {
            let login = KSStore(.login), synced = KSStore(.synced), replaced = KSStore(.replaced)
            synced.seed("openai", "sk-test-synced-openai-0001", modified: KS.t(300), saved: KS.t(300))
            login.seed("openai", "sk-test-login-openai-0001", modified: KS.t(200), saved: KS.t(200))
            replaced.seed("openai", "sk-test-replaced-openai-0001", modified: KS.t(50), saved: KS.t(50))
            login.seed("gemini", "sk-test-login-gemini-0001", modified: KS.t(200), saved: KS.t(200))
            replaced.seed("gemini", "sk-test-replaced-gemini-0001", modified: KS.t(50), saved: KS.t(50))
            let store = KS.routed(login: login, synced: synced, replaced: replaced, syncs: { settings.syncsKeys })

            try APIKeys.remove(account: "openai", in: store)

            let which = settings.enabled ? "keys row off" : "sync off"
            #expect(!login.has("openai"), "\(which): this Mac's copy left")
            #expect(!replaced.has("openai"), "\(which): the key's replaced copy was left")
            #expect(synced.value("openai") == "sk-test-synced-openai-0001", "\(which): removed from all Macs")
            #expect(synced.deletes.isEmpty && synced.writes.isEmpty, "\(which): \(synced.deletes)")
            #expect(!APIKeys.hasKeychainKey(account: "openai", in: store) && store.read("openai") == nil, "\(which)")
            #expect(login.value("gemini") == "sk-test-login-gemini-0001")
            #expect(replaced.value("gemini") == "sk-test-replaced-gemini-0001")
        }
    }

    @Test func s16_aMismatchWhereTheStoreHeldTheAccountKeepsItsItem() throws {
        do {
            let log = KSLog()
            let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
            synced.seed("openai", "sk-test-synced-other-mac-0001", label: KS.openAILabel, modified: KS.t(100), saved: KS.t(100))
            login.seed("openai", "sk-test-login-newer-0002", label: KS.openAILabel, modified: KS.t(300))
            synced.garble(["openai"])
            let result = try KS.silentPass(login, synced: synced, replaced: replaced)
            #expect(!result.moved.contains("openai") && !result.complete)
            #expect(synced.has("openai") && synced.deletes.isEmpty, "the synced item other Macs use was deleted: \(log.all)")
            #expect(login.value("openai") == "sk-test-login-newer-0002" && login.deletes.isEmpty, "\(log.all)")
            #expect(replaced.value("openai") == "sk-test-synced-other-mac-0001", "the overwritten synced key is nowhere: \(log.all)")
        }
        do {
            let log = KSLog()
            let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
            synced.seed("openai", "sk-test-synced-newer-0002", label: KS.openAILabel, modified: KS.t(300), saved: KS.t(300))
            login.seed("openai", "sk-test-login-older-0001", label: KS.openAILabel, modified: KS.t(100), saved: KS.t(100))
            login.garble(["openai"])
            let result = try KS.turnOff(synced, into: login, replaced: replaced)
            #expect(!result.complete)
            #expect(login.has("openai") && login.deletes.isEmpty, "this Mac's item was deleted: \(log.all)")
            #expect(synced.writes.isEmpty && synced.deletes.isEmpty, "\(log.all)")
            #expect(synced.value("openai") == "sk-test-synced-newer-0002")
            #expect(replaced.value("openai") == "sk-test-login-older-0001", "the overwritten login key is nowhere: \(log.all)")
        }
    }

    @Test func s17_aKeptLoserNeverComesBackAfterRemoveFromAllMacs() throws {
        #expect(KeySync.replacedService == "AllInOneIME replaced API key")
        #expect(KeySync.replacedService != APIKeys.service)

        let log = KSLog()
        let synced = KSStore(.synced, log: log)
        let loginA = KSStore(.login, "loginA", log: log), replacedA = KSStore(.replaced, "replacedA", log: log)
        let loginB = KSStore(.login, "loginB", log: log), replacedB = KSStore(.replaced, "replacedB", log: log)
        synced.seed("openai", "sk-test-macB-newer-b222", label: KS.openAILabel, host: "api.openai.com", modified: KS.t(300),
                    saved: KS.t(300))
        synced.seed("gemini", "sk-test-macB-newer-g222", label: "AllInOneIME: Gemini API", modified: KS.t(300), saved: KS.t(300))
        loginA.seed("openai", "sk-test-macA-older-a111", label: KS.openAILabel, host: "api.openai.com", modified: KS.t(100))
        loginA.seed("gemini", "sk-test-macA-older-g111", label: "AllInOneIME: Gemini API", modified: KS.t(100))
        loginA.needPassword(["gemini"])
        let macA = KS.routed(login: loginA, synced: synced, replaced: replacedA, syncs: { true })
        let macB = KS.routed(login: loginB, synced: synced, replaced: replacedB, syncs: { true })

        let first = try KS.silentPass(loginA, synced: synced, replaced: replacedA)
        #expect(!first.moved.contains("openai") && !first.moved.contains("gemini"), "\(first)")
        #expect(replacedA.value("openai") == "sk-test-macA-older-a111", "A's losing key isn't kept aside: \(log.all)")
        #expect(!loginA.has("openai"), "A's losing key was left in its login keychain: \(log.all)")
        #expect(log.happened("replacedA.write:openai", before: "loginA.delete:openai")
                && log.happened("replacedA.read:openai", before: "loginA.delete:openai"),
                "the login keychain's item was deleted before its kept copy was read back: \(log.all)")
        #expect(loginA.value("gemini") == "sk-test-macA-older-g111" && loginA.reads("gemini") == 0)
        #expect(!replacedA.has("gemini"))
        #expect(synced.value("openai") == "sk-test-macB-newer-b222" && synced.value("gemini") == "sk-test-macB-newer-g222")
        #expect(synced.writes.isEmpty, "\(log.all)")
        #expect(macA.read("openai") == "sk-test-macB-newer-b222")

        try APIKeys.remove(account: "openai", in: macB)
        try APIKeys.remove(account: "gemini", in: macB)
        #expect(!synced.has("openai") && !synced.has("gemini"))
        let removed = log.all.count

        #expect(macA.read("openai") == nil, "a kept loser came back: \(log.all)")
        #expect(KS.with(macA) { APIKeys.keychainKey(account: "openai") } == nil)
        #expect(!APIKeys.hasKeychainKey(account: "openai", in: macA) && APIKeys.keyEnding(account: "openai", in: macA) == nil)
        #expect(!macA.accounts().contains("openai"), "\(macA.accounts())")
        let second = try KS.silentPass(loginA, synced: synced, replaced: replacedA)
        #expect(!second.moved.contains("openai") && !second.moved.contains("gemini"), "\(second)")
        #expect(!synced.has("openai") && !synced.has("gemini"), "a kept loser went back to iCloud Keychain: \(log.all)")
        #expect(!log.all.dropFirst(removed).contains(where: { $0.hasPrefix("synced.write:") }), "\(log.all)")
        #expect(loginA.reads("gemini") == 0, "the silent pass asked for the password")
        #expect(macA.read("openai") == nil)
        #expect(replacedA.value("openai") == "sk-test-macA-older-a111")

        try APIKeys.remove(account: "openai", in: macA)
        #expect(!replacedA.has("openai"), "Remove… left the key's replaced copy")
    }

    @Test func s18_aLoserKeptByTurningOnNeverReturnsWhenTurnedOffAndOn() throws {
        let log = KSLog()
        let synced = KSStore(.synced, log: log)
        let loginA = KSStore(.login, "loginA", log: log), replacedA = KSStore(.replaced, "replacedA", log: log)
        synced.seed("openai", "sk-test-macB-newer-b222", label: KS.openAILabel, modified: KS.t(200), saved: KS.t(200))
        loginA.seed("openai", "sk-test-macA-older-a111", label: KS.openAILabel, modified: KS.t(400), saved: KS.t(100))
        let macB = KS.routed(login: KSStore(.login, "loginB", log: log), synced: synced, syncs: { true })

        _ = try KS.turnOn(loginA, synced: synced, replaced: replacedA)
        #expect(synced.value("openai") == "sk-test-macB-newer-b222")
        #expect(replacedA.value("openai") == "sk-test-macA-older-a111", "A's losing key isn't kept aside: \(log.all)")
        #expect(!loginA.has("openai"), "A's losing key was left where routed reads and merges find it: \(log.all)")

        try APIKeys.remove(account: "openai", in: macB)
        #expect(!synced.has("openai"))
        let removed = log.all.count

        _ = try KS.turnOff(synced, into: loginA, replaced: replacedA)
        #expect(!loginA.has("openai"), "\(log.all)")
        _ = try KS.turnOn(loginA, synced: synced, replaced: replacedA)
        #expect(!synced.has("openai"), "a kept loser went back to iCloud Keychain: \(log.all)")
        #expect(!log.all.dropFirst(removed).contains(where: { $0.hasPrefix("synced.write:") }), "\(log.all)")
        for syncing in [true, false] {
            let macA = KS.routed(login: loginA, synced: synced, replaced: replacedA, syncs: { syncing })
            #expect(macA.read("openai") == nil && !APIKeys.hasKeychainKey(account: "openai", in: macA), "syncing \(syncing)")
        }
        #expect(replacedA.value("openai") == "sk-test-macA-older-a111")
    }

    @Test func s19_aRestampedOldItemNeverOverwritesANewerSyncedKey() throws {
        let newer = "sk-test-synced-newer-b222", older = "sk-test-login-older-a111"
        do {
            let log = KSLog()
            let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
            synced.seed("openai", newer, label: KS.openAILabel, modified: KS.t(200), saved: KS.t(200))
            login.seed("openai", older, label: KS.openAILabel, modified: KS.t(100))
            _ = try KS.silentPass(login, synced: synced, replaced: replaced)
            #expect(!login.has("openai"), "the losing key was left for 0.6.4 to restamp: \(log.all)")
            login.touch("openai", comment: "api.openai.com", modified: Date())
            replaced.touch("openai", comment: "api.openai.com", modified: Date())
            _ = try KS.silentPass(login, synced: synced, replaced: replaced)
            _ = try KS.turnOn(login, synced: synced, replaced: replaced)
            let store = KS.routed(login: login, synced: synced, replaced: replaced, syncs: { true })
            #expect(store.read("openai") == newer, "\(log.all)")
            #expect(synced.value("openai") == newer && synced.writes.isEmpty && synced.deletes.isEmpty, "\(log.all)")
        }
        do {
            let log = KSLog()
            let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
            synced.seed("openai", newer, label: KS.openAILabel, modified: KS.t(200), saved: KS.t(200))
            login.seed("openai", older, label: KS.openAILabel, modified: KS.t(100))
            login.needPassword(["openai"])
            _ = try KS.silentPass(login, synced: synced, replaced: replaced)
            #expect(login.value("openai") == older, "a key that can't be read silently was lost: \(log.all)")
            login.touch("openai", comment: "api.openai.com", modified: Date())
            _ = try KS.silentPass(login, synced: synced, replaced: replaced)
            let store = KS.routed(login: login, synced: synced, replaced: replaced, syncs: { true })
            #expect(store.read("openai") == newer, "\(log.all)")
            #expect(KS.with(store) { APIKeys.keychainKey(account: "openai") } == newer)
            #expect(synced.value("openai") == newer && synced.writes.isEmpty && synced.deletes.isEmpty, "\(log.all)")
            #expect(login.reads("openai") == 0, "the password was asked for: \(log.all)")
            #expect(login.value("openai") == older)
        }
        do {
            let log = KSLog()
            let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
            synced.seed("openai", newer, label: KS.openAILabel, modified: KS.t(200), saved: KS.t(200))
            login.seed("openai", older, label: KS.openAILabel, host: "api.openai.com", modified: Date())
            _ = try KS.silentPass(login, synced: synced, replaced: replaced)
            let kept = [synced, login, replaced].compactMap { $0.value("openai") }
            #expect(kept.contains(newer), "the newer synced key is nowhere: \(log.all)")
            #expect(kept.contains(older), "the login keychain's key is nowhere: \(log.all)")
        }
    }

    @Test func s20_anOlderMacMovingFirstItsOverwrittenSyncedValueIsKeptAside() throws {
        let log = KSLog()
        let synced = KSStore(.synced, log: log)
        let loginA = KSStore(.login, "loginA", log: log), replacedA = KSStore(.replaced, "replacedA", log: log)
        let loginB = KSStore(.login, "loginB", log: log), replacedB = KSStore(.replaced, "replacedB", log: log)
        loginA.seed("openai", "sk-test-macA-older-a111", label: KS.openAILabel, host: "api.openai.com", modified: KS.t(100))
        loginB.seed("openai", "sk-test-macB-newer-b222", label: KS.openAILabel, host: "api.openai.com", modified: KS.t(200))

        #expect(try KS.silentPass(loginA, synced: synced, replaced: replacedA).moved.contains("openai"))
        #expect(synced.value("openai") == "sk-test-macA-older-a111")
        #expect(replacedA.value("openai") == "sk-test-macA-older-a111", "A's key moved into an empty slot isn't kept aside")
        let aMoved = log.all.count
        #expect(try KS.silentPass(loginB, synced: synced, replaced: replacedB).moved.contains("openai"))

        #expect(synced.value("openai") == "sk-test-macB-newer-b222", "\(log.all)")
        #expect(replacedB.value("openai") == "sk-test-macA-older-a111", "A's key, overwritten in iCloud Keychain, is nowhere: \(log.all)")
        let afterA = log.all.dropFirst(aMoved)
        let aside = afterA.firstIndex(of: "replacedB.write:openai"), overwritten = afterA.lastIndex(of: "synced.write:openai")
        let asideFirst = aside.flatMap { a in overwritten.map { a < $0 } } ?? false
        #expect(asideFirst, "not kept aside before it was overwritten: \(log.all)")
        #expect(!loginA.has("openai") && !loginB.has("openai"))
    }

    @Test func s21_anInterruptedTurnOnThenOffLeavesEveryMovedKeyReadableHere() throws {
        let log = KSLog()
        let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
        let keys = ["openai": "sk-test-login-openai-0001", "gemini": "sk-test-login-gemini-0001",
                    "anthropic": "sk-test-login-anthropic-0001"]
        for (account, key) in keys { login.seed(account, key, modified: KS.t(100), saved: KS.t(100)) }
        login.seed("hosted", "token-test-hosted-0001", modified: KS.t(100), saved: KS.t(100))
        synced.garble(["gemini"])
        let stores = KeySync.Stores(login: login.keychain, synced: synced.keychain, replaced: replaced.keychain,
                                    syncing: false)

        let on = try stores.turn(syncing: true)
        #expect(!on.isComplete, "a copy that didn't read back counted as moved: \(log.all)")
        #expect(stores.syncing)
        #expect(synced.value("openai") == keys["openai"] && !login.has("openai"), "\(log.all)")
        #expect(login.value("gemini") == keys["gemini"], "the key whose copy didn't read back was lost: \(log.all)")
        for (account, key) in keys { #expect(stores.store.read(account) == key, "\(account) unreadable while on: \(log.all)") }
        let syncedDeletes = synced.deletes.count, syncedWrites = synced.writes.count

        _ = try stores.turn(syncing: false)
        #expect(!stores.syncing)
        for (account, key) in keys {
            #expect(login.value(account) == key, "\(account) isn't in this Mac's login keychain again: \(log.all)")
            #expect(stores.store.read(account) == key, "\(account) unreadable once key sync is off: \(log.all)")
            #expect(KS.with(stores.store) { APIKeys.hasKeychainKey(account: account) }, "\(account)")
        }
        #expect(stores.store.read("hosted") == "token-test-hosted-0001")
        #expect(synced.deletes.count == syncedDeletes && synced.writes.count == syncedWrites, "\(log.all)")
        #expect(synced.value("openai") == keys["openai"] && synced.value("anthropic") == keys["anthropic"])
    }

    @Test func s22_twoMacsTurningOnBeforeSeeingEachOtherBothKeysSurvive() throws {
        let keyA = "sk-test-macA-key-a111", keyB = "sk-test-macB-key-b222"
        for bWins in [true, false] {
            let which = bWins ? "iCloud kept B's" : "iCloud kept A's"
            let log = KSLog()
            let syncedA = KSStore(.synced, "syncedA", log: log), syncedB = KSStore(.synced, "syncedB", log: log)
            let loginA = KSStore(.login, "loginA", log: log), replacedA = KSStore(.replaced, "replacedA", log: log)
            let loginB = KSStore(.login, "loginB", log: log), replacedB = KSStore(.replaced, "replacedB", log: log)
            loginA.seed("openai", keyA, label: KS.openAILabel, host: "api.openai.com", modified: KS.t(100), saved: KS.t(100))
            loginB.seed("openai", keyB, label: KS.openAILabel, host: "api.openai.com", modified: KS.t(200), saved: KS.t(200))

            let a = try KS.turnOn(loginA, synced: syncedA, replaced: replacedA)
            let b = try KS.turnOn(loginB, synced: syncedB, replaced: replacedB)
            #expect(a.moved.contains("openai") && b.moved.contains("openai") && a.complete && b.complete, "\(which): \(log.all)")
            #expect(!loginA.has("openai") && !loginB.has("openai"), "\(which)")

            let (winner, winnerSaved) = bWins ? (keyB, KS.t(200)) : (keyA, KS.t(100))
            for view in [syncedA, syncedB] {
                view.seed("openai", winner, label: KS.openAILabel, host: "api.openai.com", modified: KS.t(300), saved: winnerSaved)
            }

            #expect(replacedA.value("openai") == keyA, "\(which): A's key is nowhere on A: \(log.all)")
            #expect(replacedB.value("openai") == keyB, "\(which): B's key is nowhere on B: \(log.all)")
            #expect(replacedA.lastWrite("openai")?.label == KS.replacedLabel(KS.openAILabel))
            let everywhere = [syncedA, syncedB, loginA, loginB, replacedA, replacedB].compactMap { $0.value("openai") }
            #expect(everywhere.contains(keyA) && everywhere.contains(keyB), "\(which): \(everywhere)")
            let macA = KS.routed(login: loginA, synced: syncedA, replaced: replacedA, syncs: { true })
            let macB = KS.routed(login: loginB, synced: syncedB, replaced: replacedB, syncs: { true })
            #expect(macA.read("openai") == winner && macB.read("openai") == winner, "\(which)")
        }
    }

    @Test func s23_aSetAsideFailureKeepsTheMoveIncompleteAndTheRetryCompletes() throws {
        let log = KSLog()
        let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
        login.seed("openai", "sk-test-login-only-0001", label: KS.openAILabel, modified: KS.t(100), saved: KS.t(100))
        login.seed("gemini", "sk-test-login-newer-0002", modified: KS.t(300), saved: KS.t(300))
        synced.seed("gemini", "sk-test-synced-older-0001", modified: KS.t(200), saved: KS.t(200))
        login.seed("anthropic", "sk-test-login-older-0001", modified: KS.t(100), saved: KS.t(100))
        synced.seed("anthropic", "sk-test-synced-newer-0002", modified: KS.t(300), saved: KS.t(300))
        replaced.fail(with: -61)
        let stores = KeySync.Stores(login: login.keychain, synced: synced.keychain, replaced: replaced.keychain,
                                    syncing: false)
        func turnOn() -> Bool { (try? stores.turn(syncing: true))?.isComplete ?? false }

        #expect(!turnOn(), "a set-aside that failed counted as complete: \(log.all)")
        #expect(stores.syncing)
        #expect(login.value("openai") == "sk-test-login-only-0001", "a key moved without its replaced copy left: \(log.all)")
        #expect(login.value("gemini") == "sk-test-login-newer-0002", "\(log.all)")
        #expect(login.value("anthropic") == "sk-test-login-older-0001", "a losing key left without its replaced copy: \(log.all)")
        #expect(synced.value("gemini") == "sk-test-synced-older-0001", "a synced key was overwritten without its replaced copy")
        #expect(synced.value("anthropic") == "sk-test-synced-newer-0002")
        #expect(stores.store.read("openai") == "sk-test-login-only-0001")

        replaced.fail(with: nil)
        #expect(turnOn(), "the retry didn't complete: \(log.all)")
        #expect(synced.value("openai") == "sk-test-login-only-0001")
        #expect(synced.value("gemini") == "sk-test-login-newer-0002")
        #expect(synced.value("anthropic") == "sk-test-synced-newer-0002")
        #expect(replaced.value("openai") == "sk-test-login-only-0001", "the moved key's replaced copy wasn't made: \(log.all)")
        #expect(replaced.value("gemini") == "sk-test-synced-older-0001", "the overwritten synced key is nowhere: \(log.all)")
        #expect(replaced.value("anthropic") == "sk-test-login-older-0001", "the losing login key is nowhere: \(log.all)")
        for account in ["openai", "gemini", "anthropic"] {
            #expect(!login.has(account), "\(account) left in the login keychain after the retry: \(log.all)")
        }
    }

    @Test func s24_anUnreadableTargetIsNeverOverwrittenAndTheMoveIsRetried() throws {
        do {
            let log = KSLog()
            let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
            synced.seed("openai", "sk-test-synced-other-mac-0001", label: KS.openAILabel, modified: KS.t(100), saved: KS.t(100))
            login.seed("openai", "sk-test-login-newer-0002", label: KS.openAILabel, modified: KS.t(300), saved: KS.t(300))
            synced.unreadable(["openai"])

            #expect(!KS.completes { try KS.turnOn(login, synced: synced, replaced: replaced) }, "\(log.all)")
            #expect(synced.lastWrite("openai") == nil, "an item that couldn't be read was overwritten: \(log.all)")
            #expect(synced.value("openai") == "sk-test-synced-other-mac-0001")
            #expect(login.value("openai") == "sk-test-login-newer-0002" && login.deletes.isEmpty, "\(log.all)")

            synced.unreadable([])
            #expect(KS.completes { try KS.turnOn(login, synced: synced, replaced: replaced) }, "the retry didn't complete: \(log.all)")
            #expect(synced.value("openai") == "sk-test-login-newer-0002")
            #expect(replaced.value("openai") == "sk-test-synced-other-mac-0001", "the overwritten synced key is nowhere: \(log.all)")
            #expect(!login.has("openai"))
        }
        do {
            let log = KSLog()
            let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
            synced.seed("openai", "sk-test-synced-newer-0002", label: KS.openAILabel, modified: KS.t(300), saved: KS.t(300))
            login.seed("openai", "sk-test-login-older-0001", label: KS.openAILabel, modified: KS.t(100), saved: KS.t(100))
            login.needPassword(["openai"])
            login.interactionAllowed = false

            #expect(!KS.completes { try KS.turnOff(synced, into: login, replaced: replaced) }, "\(log.all)")
            #expect(login.lastWrite("openai") == nil, "an item that couldn't be read was overwritten: \(log.all)")
            #expect(login.value("openai") == "sk-test-login-older-0001")
            #expect(synced.writes.isEmpty && synced.deletes.isEmpty)

            login.interactionAllowed = true
            #expect(KS.completes { try KS.turnOff(synced, into: login, replaced: replaced) }, "the retry didn't complete: \(log.all)")
            #expect(login.value("openai") == "sk-test-synced-newer-0002")
            #expect(replaced.value("openai") == "sk-test-login-older-0001", "the overwritten login key is nowhere: \(log.all)")
            #expect(synced.value("openai") == "sk-test-synced-newer-0002" && synced.writes.isEmpty && synced.deletes.isEmpty)
        }
    }

    @Test func s25_withKeySyncOffKeysTouchOnlyTheLoginKeychain() throws {
        var rowOff = ICloudSyncSettings(enabled: true, keys: true)
        rowOff.keys = false
        for settings in [ICloudSyncSettings(), ICloudSyncSettings(enabled: true), rowOff] {
            let which = settings.enabled ? "keys row off" : "sync off"
            let log = KSLog()
            let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
            synced.seed("openai", "sk-test-synced-left-0001", label: KS.openAILabel, modified: KS.t(300), saved: KS.t(300))
            synced.seed("gemini", "sk-test-synced-left-0002", modified: KS.t(300), saved: KS.t(300))
            replaced.seed("openai", "sk-test-replaced-openai-0001", modified: KS.t(50), saved: KS.t(50))
            let store = KS.routed(login: login, synced: synced, replaced: replaced, syncs: { settings.syncsKeys })

            try APIKeys.save("sk-test-login-openai-0001", account: "openai", label: KS.openAILabel, host: "api.openai.com",
                             in: store)
            try APIKeys.save("sk-test-login-claude-0001", account: "anthropic", label: "AllInOneIME: Claude API", in: store)
            #expect(login.value("openai") == "sk-test-login-openai-0001" && login.value("anthropic") == "sk-test-login-claude-0001")
            #expect(try KS.with(store) { try APIKeys.load(.openai, for: "api.openai.com") } == "sk-test-login-openai-0001")
            #expect(try KS.with(store) { try APIKeys.load(.anthropic, for: "api.anthropic.com") } == "sk-test-login-claude-0001")
            #expect(login.comment("anthropic") == "api.anthropic.com", "\(which): the host wasn't bound in the login keychain")
            #expect(KS.with(store) { APIKeys.source(.openai) } == APIKeys.Source.keychain)
            #expect(KS.with(store) { APIKeys.source(.gemini) } == APIKeys.Source.none, "\(which): the synced store's key was seen")
            #expect(KS.with(store) { APIKeys.keychainKey(account: "gemini") } == nil)
            #expect(APIKeys.keyEnding(account: "openai", in: store) == "0001")
            #expect(Set(store.accounts()) == ["openai", "anthropic"], "\(which): \(store.accounts())")

            try APIKeys.remove(account: "openai", in: store)
            #expect(!login.has("openai") && !replaced.has("openai"), "\(which)")
            #expect(store.read("openai") == nil)

            let touched = log.all.filter { !$0.hasPrefix("login.") && !$0.hasPrefix("replaced.") }
            #expect(touched.isEmpty, "\(which): with key sync off, the synced store was touched: \(touched)")
            #expect(synced.value("openai") == "sk-test-synced-left-0001" && synced.value("gemini") == "sk-test-synced-left-0002")
        }
    }

    @Test func s26_theLoserOfS22TurnsKeySyncOffAndOnAndItsKeyStillExists() throws {
        let keyA = "sk-test-macA-key-a111", keyB = "sk-test-macB-key-b222"
        for bWins in [true, false] {
            let which = bWins ? "iCloud kept B's" : "iCloud kept A's"
            let log = KSLog()
            let syncedA = KSStore(.synced, "syncedA", log: log), syncedB = KSStore(.synced, "syncedB", log: log)
            let loginA = KSStore(.login, "loginA", log: log), replacedA = KSStore(.replaced, "replacedA", log: log)
            let loginB = KSStore(.login, "loginB", log: log), replacedB = KSStore(.replaced, "replacedB", log: log)
            loginA.seed("openai", keyA, label: KS.openAILabel, host: "api.openai.com", modified: KS.t(100), saved: KS.t(100))
            loginB.seed("openai", keyB, label: KS.openAILabel, host: "api.openai.com", modified: KS.t(200), saved: KS.t(200))
            _ = try KS.turnOn(loginA, synced: syncedA, replaced: replacedA)
            _ = try KS.turnOn(loginB, synced: syncedB, replaced: replacedB)
            let (winner, winnerSaved) = bWins ? (keyB, KS.t(200)) : (keyA, KS.t(100))
            for view in [syncedA, syncedB] {
                view.seed("openai", winner, label: KS.openAILabel, host: "api.openai.com", modified: KS.t(300), saved: winnerSaved)
            }
            #expect(replacedA.value("openai") == keyA && replacedB.value("openai") == keyB, "\(which): S22 didn't hold: \(log.all)")

            for (mac, own, login, synced, replaced) in [("A", keyA, loginA, syncedA, replacedA), ("B", keyB, loginB, syncedB, replacedB)] {
                let beforeOff = log.all.count
                let off = try KS.turnOff(synced, into: login, replaced: replaced)
                #expect(off.complete, "\(which), Mac \(mac): \(log.all)")
                #expect(login.value("openai") == winner, "\(which), Mac \(mac): \(log.all)")
                let offAside = log.all.dropFirst(beforeOff).filter { $0.hasPrefix("\(replaced.name).write:") }
                #expect(offAside.isEmpty, "\(which), Mac \(mac): copying back set a key aside: \(offAside)")
                #expect(replaced.value("openai") == own, "\(which), Mac \(mac): turning off wrote over its own key's copy")

                let on = try KS.turnOn(login, synced: synced, replaced: replaced)
                #expect(on.complete, "\(which), Mac \(mac): \(log.all)")
                #expect(!login.has("openai"), "\(which), Mac \(mac): \(log.all)")
                #expect(synced.value("openai") == winner, "\(which), Mac \(mac): \(log.all)")
                #expect(replaced.value("openai") == own,
                        "\(which), Mac \(mac): its own key's replaced copy was written over by the winner: \(log.all)")
                #expect([synced, replaced].compactMap { $0.value("openai") }.contains(own),
                        "\(which), Mac \(mac): its key is nowhere on it: \(log.all)")
            }
            let everywhere = [syncedA, syncedB, loginA, loginB, replacedA, replacedB].compactMap { $0.value("openai") }
            #expect(everywhere.contains(keyA) && everywhere.contains(keyB), "\(which): \(everywhere)")
            #expect(syncedA.value("openai") == winner && syncedB.value("openai") == winner)
        }
    }

    @Test func s27_aFailedLoginDeleteAfterAMoveDoesntLoseTheOldReplacedCopy() throws {
        let older = "sk-test-synced-older-0001", newer = "sk-test-login-newer-0002"
        let log = KSLog()
        let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
        synced.seed("openai", older, label: KS.openAILabel, host: "api.openai.com", modified: KS.t(100), saved: KS.t(100))
        login.seed("openai", newer, label: KS.openAILabel, host: "api.openai.com", modified: KS.t(300), saved: KS.t(300))
        login.failDeletes(with: -25293)

        _ = try? KS.turnOn(login, synced: synced, replaced: replaced)
        #expect(synced.value("openai") == newer, "\(log.all)")
        #expect(replaced.value("openai") == older, "the overwritten synced key isn't kept aside: \(log.all)")
        #expect(login.value("openai") == newer, "the fake's delete didn't fail: \(log.all)")

        for deleteWorks in [false, true] {
            if deleteWorks { login.failDeletes(with: nil) }
            _ = try? KS.silentPass(login, synced: synced, replaced: replaced)
            #expect(replaced.value("openai") == older,
                    "delete works \(deleteWorks): the old key's only copy was written over by the same key again: \(log.all)")
            #expect(synced.value("openai") == newer, "delete works \(deleteWorks): \(log.all)")
            let kept = [synced, login, replaced].compactMap { $0.value("openai") }
            #expect(kept.contains(older) && kept.contains(newer), "delete works \(deleteWorks): \(kept)")
        }
        #expect(!login.has("openai"), "the login copy of a moved key stayed once its delete worked: \(log.all)")
        let store = KS.routed(login: login, synced: synced, replaced: replaced, syncs: { true })
        #expect(store.read("openai") == newer)
    }

    @Test func s28_anIncompleteCopyBackRetriesOnlyTheAccountsLeft() throws {
        let log = KSLog()
        let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
        synced.seed("openai", "sk-test-synced-openai-0002", label: KS.openAILabel, modified: KS.t(300), saved: KS.t(300))
        synced.seed("gemini", "sk-test-synced-gemini-0002", modified: KS.t(300), saved: KS.t(300))
        synced.seed("anthropic", "sk-test-synced-claude-0002", modified: KS.t(300), saved: KS.t(300))
        login.seed("gemini", "sk-test-login-gemini-0001", modified: KS.t(100))
        login.seed("anthropic", "sk-test-login-claude-0001", modified: KS.t(100))
        login.needPassword(["gemini", "anthropic"])
        login.interactionAllowed = false
        let stores = KeySync.Stores(login: login.keychain, synced: synced.keychain, replaced: replaced.keychain,
                                    syncing: true)

        let off = try stores.turn(syncing: false)
        #expect(!off.isComplete && !stores.syncing, "\(log.all)")
        #expect(login.value("openai") == "sk-test-synced-openai-0002", "\(log.all)")
        let left = Set(off.waiting).union(off.mismatched)
        #expect(left == ["gemini", "anthropic"], "the accounts left aren't the marker's list: \(off)")

        try APIKeys.remove(account: "openai", in: stores.store)
        try APIKeys.remove(account: "anthropic", in: stores.store)
        #expect(!login.has("openai") && !login.has("anthropic"))
        #expect(synced.has("openai") && synced.has("anthropic"), "Remove… with key sync off touched iCloud Keychain")
        let list = left.subtracting(["anthropic"])
        synced.seed("openai", "sk-test-macB-changed-0003", label: KS.openAILabel, modified: KS.t(500), saved: KS.t(500))
        let toolAccount = "extension.com.example.tool.token"
        synced.seed(toolAccount, "tok-test-macB-new-0001", modified: KS.t(500), saved: KS.t(500))

        let mark = log.all.count
        let still = try stores.turn(syncing: false, only: list)
        #expect(!still.isComplete && Set(still.waiting).union(still.mismatched) == ["gemini"], "\(still)")
        login.needPassword(["anthropic"])
        let retry = try stores.turn(syncing: false, only: list)
        #expect(retry.isComplete, "the retry didn't complete: \(log.all)")
        #expect(login.value("gemini") == "sk-test-synced-gemini-0002", "\(log.all)")
        #expect([login, replaced].compactMap { $0.value("gemini") }.contains("sk-test-login-gemini-0001"),
                "the login keychain's older gemini key is nowhere: \(log.all)")

        let since = log.all.dropFirst(mark)
        let loginWrites = since.filter { $0.hasPrefix("login.write:") }
        #expect(loginWrites.allSatisfy { $0 == "login.write:gemini" }, "the retry copied other accounts: \(loginWrites)")
        let looked = since.filter { $0.hasPrefix("synced.read:") && $0 != "synced.read:gemini" }
        #expect(looked.isEmpty, "the retry read other accounts' synced keys: \(looked)")
        for account in ["openai", "anthropic", toolAccount] {
            #expect(!login.has(account), "\(account) came back into this Mac's login keychain: \(log.all)")
            #expect(stores.store.read(account) == nil && !APIKeys.hasKeychainKey(account: account, in: stores.store),
                    "\(account) readable on this Mac with key sync off")
        }
        #expect(synced.value("openai") == "sk-test-macB-changed-0003" && synced.value("anthropic") == "sk-test-synced-claude-0002")
        #expect(synced.writes.isEmpty && synced.deletes.isEmpty, "\(log.all)")
    }

    @Test func s29_aSyncedItemArrivingDuringTheFirstUseReadIsntOverwritten() throws {
        let keyA = "sk-test-macA-login-a111", keyB = "sk-test-macB-synced-b222"
        for aNewer in [false, true] {
            let which = aNewer ? "A's key newer" : "B's key newer"
            let log = KSLog()
            let login = KSStore(.login, "loginA", log: log), synced = KSStore(.synced, log: log)
            let replaced = KSStore(.replaced, "replacedA", log: log)
            login.seed("openai", keyA, label: KS.openAILabel, host: "api.openai.com", modified: KS.t(aNewer ? 400 : 100),
                       saved: KS.t(aNewer ? 400 : 100))
            login.needPassword(["openai"])
            login.whileAsking("openai") {
                synced.seed("openai", keyB, label: KS.openAILabel, host: "api.openai.com", modified: KS.t(300), saved: KS.t(300))
            }
            let macA = KS.routed(login: login, synced: synced, replaced: replaced, syncs: { true })

            let key = macA.read("openai")
            #expect(login.reads("openai") == 1, "\(which): the fake's prompt didn't run: \(log.all)")
            #expect(key == keyA || key == keyB, "\(which): \(String(describing: key))")
            #expect(synced.value("openai") == keyB, "\(which): the key that arrived during the prompt was written over: \(log.all)")
            #expect(synced.writes.isEmpty, "\(which): the first-use move wrote into a slot no longer empty: \(log.all)")
            #expect(login.value("openai") == keyA && login.deletes.isEmpty, "\(which): the login keychain's key is gone: \(log.all)")
            #expect(macA.read("openai") == keyB, "\(which): reads don't find the synced key first")

            login.needPassword([])
            _ = try KS.silentPass(login, synced: synced, replaced: replaced)
            let (winner, loser) = aNewer ? (keyA, keyB) : (keyB, keyA)
            #expect(synced.value("openai") == winner, "\(which): \(log.all)")
            #expect(replaced.value("openai") == loser, "\(which): the losing key is nowhere: \(log.all)")
            #expect(!login.has("openai"), "\(which): \(log.all)")
        }
    }

    @Test func s30_aCopyBackThatThrowsMidwayThenRemoveOfACopiedKeyDoesntBringItBack() throws {
        let log = KSLog()
        let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
        let keys = ["openai": "sk-test-synced-openai-0001", "gemini": "sk-test-synced-gemini-0001",
                    "anthropic": "sk-test-synced-claude-0001"]
        for (account, key) in keys { synced.seed(account, key, modified: KS.t(300), saved: KS.t(300)) }
        synced.seed("hosted", "token-test-hosted-0001", modified: KS.t(300), saved: KS.t(300))
        let stores = KeySync.Stores(login: login.keychain, synced: synced.keychain, replaced: replaced.keychain,
                                    syncing: true)
        let told = Locked<[String]>(initialState: [])
        stores.whenRemovedHere { account in told.withLock { $0.append(account) } }

        let mark = log.all.count
        var list = Set(stores.copyBackList())
        #expect(list == Set(keys.keys), "the copy-back's start list: \(list)")
        let touched = log.all.dropFirst(mark).filter { $0.contains(".read:") || $0.contains(".write:") || $0.contains(".delete:") }
        #expect(touched.isEmpty, "listing the accounts read or changed a key: \(touched)")

        login.failWrites(after: 1, with: -25308)
        let off = try? stores.turn(syncing: false)
        #expect(off?.isComplete != true, "a copy-back the login keychain refused counted as complete: \(log.all)")
        #expect(!stores.syncing)
        if let off { list = Set(off.remaining) }
        let copied = login.writes.map(\.account)
        #expect(copied.count == 1, "the fake didn't stop the copy-back after one key: \(log.all)")
        guard let first = copied.first else { return }
        #expect(login.value(first) == keys[first], "\(log.all)")
        if off == nil { #expect(list.contains(first), "a copy-back that threw left the start list: \(list)") }

        try APIKeys.remove(account: first, in: stores.store)
        #expect(!login.has(first) && !replaced.has(first), "\(log.all)")
        #expect(synced.value(first) == keys[first], "Remove… with key sync off touched iCloud Keychain")
        #expect(Set(told.withLock { $0 }) == [first], "the removal wasn't told: \(told.withLock { $0 })")
        list.subtract(told.withLock { $0 })

        login.failWrites(after: 0, with: nil)
        let retry = try stores.turn(syncing: false, only: list)
        #expect(retry.isComplete, "the retry didn't complete: \(log.all)")
        #expect(!login.has(first), "\(first), removed on this Mac with key sync off, came back: \(log.all)")
        #expect(stores.store.read(first) == nil && !APIKeys.hasKeychainKey(account: first, in: stores.store),
                "\(first) readable on this Mac after it was removed here")
        for (account, key) in keys where account != first {
            #expect(login.value(account) == key, "\(account) wasn't copied back: \(log.all)")
            #expect(stores.store.read(account) == key, "\(account)")
        }
        #expect(!login.has("hosted"), "a never-synced item was copied back: \(log.all)")
        #expect(synced.writes.isEmpty && synced.deletes.isEmpty, "\(log.all)")
        for (account, key) in keys { #expect(synced.value(account) == key, "\(account)") }
    }

    @Test func s31_aKeySavedHereWithKeySyncOffIsntOverwrittenByTheRetry() throws {
        let log = KSLog()
        let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
        synced.seed("openai", "sk-test-synced-openai-0002", label: KS.openAILabel, modified: KS.t(300), saved: KS.t(300))
        synced.seed("gemini", "sk-test-synced-gemini-0002", modified: KS.t(300), saved: KS.t(300))
        login.seed("openai", "sk-test-login-openai-0001", label: KS.openAILabel, modified: KS.t(100))
        login.seed("gemini", "sk-test-login-gemini-0001", modified: KS.t(100))
        login.needPassword(["openai", "gemini"])
        login.interactionAllowed = false
        let stores = KeySync.Stores(login: login.keychain, synced: synced.keychain, replaced: replaced.keychain,
                                    syncing: true)
        let told = Locked<[String]>(initialState: [])
        stores.whenRemovedHere { account in told.withLock { $0.append(account) } }

        var list = Set(stores.copyBackList())
        #expect(list == ["openai", "gemini"], "the copy-back's start list: \(list)")
        let off = try stores.turn(syncing: false)
        #expect(!off.isComplete && !stores.syncing, "\(log.all)")
        list = Set(off.remaining)
        #expect(list == ["openai", "gemini"], "the accounts left: \(off)")

        login.interactionAllowed = true
        let mine = "sk-test-saved-here-0003"
        try APIKeys.save(mine, account: "openai", label: KS.openAILabel, in: stores.store)
        #expect(login.value("openai") == mine && synced.writes.isEmpty, "\(log.all)")
        #expect(Set(told.withLock { $0 }) == ["openai"], "the save wasn't told: \(told.withLock { $0 })")
        list.subtract(told.withLock { $0 })
        #expect(list == ["gemini"])

        let later = Date().addingTimeInterval(60)
        synced.seed("openai", "sk-test-macB-changed-0004", label: KS.openAILabel, modified: later, saved: later)

        login.needPassword([])
        login.interactionAllowed = false
        let mark = log.all.count
        let retry = try stores.turn(syncing: false, only: list)
        #expect(retry.isComplete, "the retry didn't complete: \(log.all)")
        #expect(login.value("openai") == mine, "the key saved here was overwritten by the retry: \(log.all)")
        #expect(stores.store.read("openai") == mine)
        #expect(login.value("gemini") == "sk-test-synced-gemini-0002", "\(log.all)")
        let since = log.all.dropFirst(mark)
        #expect(!since.contains("login.write:openai") && !since.contains("synced.read:openai"),
                "the retry looked at openai: \(Array(since))")
        #expect(synced.value("openai") == "sk-test-macB-changed-0004" && synced.writes.isEmpty && synced.deletes.isEmpty)
    }

    @Test func s32_aNewConfigLeavesKeysUnsyncedAndTurningICloudSyncOnMovesNoKey() throws {
        let fresh = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
        #expect(fresh.iCloudSync.keys == false && fresh.iCloudSync.syncsKeys == false)
        var settings = fresh.iCloudSync
        settings.enabled = true
        #expect(settings.keys == false && settings.syncsKeys == false, "turning iCloud sync on turned key sync on")
        let encoded = String(decoding: try JSONEncoder().encode(settings), as: UTF8.self)
        #expect(!encoded.contains("\"keys\""), "the default was written: \(encoded)")
        let written = try JSONDecoder().decode(Config.self, from: Data(#"{"iCloudSync": {"enabled": true}}"#.utf8))
        #expect(written.iCloudSync.enabled && !written.iCloudSync.keys && !written.iCloudSync.syncsKeys)

        let log = KSLog()
        let login = KSStore(.login, log: log), synced = KSStore(.synced, log: log), replaced = KSStore(.replaced, log: log)
        login.seed("openai", "sk-test-login-openai-0001", label: KS.openAILabel, modified: KS.t(100), saved: KS.t(100))
        login.seed("gemini", "sk-test-login-gemini-0001", modified: KS.t(100), saved: KS.t(100))
        synced.seed("anthropic", "sk-test-macB-claude-0001", modified: KS.t(200), saved: KS.t(200))
        let applied = written.iCloudSync
        let stores = KeySync.Stores(login: login.keychain, synced: synced.keychain, replaced: replaced.keychain,
                                    syncing: applied.syncsKeys)
        #expect(!stores.syncing)

        #expect(stores.store.read("openai") == "sk-test-login-openai-0001")
        #expect(stores.store.read("anthropic") == nil, "another Mac's synced key was seen with the keys row off")
        try APIKeys.save("sk-test-login-gemini-0002", account: "gemini", label: "AllInOneIME: Gemini API", in: stores.store)
        #expect(login.value("gemini") == "sk-test-login-gemini-0002")
        let looked = log.all.filter { $0.hasPrefix("synced.") }
        #expect(looked.isEmpty, "with only iCloud sync on, the synced store was touched: \(looked)")
        #expect(login.value("openai") == "sk-test-login-openai-0001" && login.deletes.isEmpty, "a key moved: \(log.all)")
        #expect(!synced.has("openai") && !synced.has("gemini") && synced.writes.isEmpty)

        var row = applied
        row.keys = true
        #expect(row.syncsKeys)
        let on = try stores.turn(syncing: row.syncsKeys)
        #expect(on.isComplete, "\(log.all)")
        #expect(synced.value("openai") == "sk-test-login-openai-0001" && synced.value("gemini") == "sk-test-login-gemini-0002")
        #expect(!login.has("openai") && !login.has("gemini"), "\(log.all)")
        #expect(stores.store.read("anthropic") == "sk-test-macB-claude-0001")
    }
}

import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("Key sync turned off while the copy-back runs", .serialized)
struct KeySyncTurnOffRaceAcceptanceTests {
    static let account = "openai"
    static let oldKey = "sk-old-EXAMPLE", newKey = "sk-new-EXAMPLE"
    static let long = Date(timeIntervalSinceNow: -86_400), recent = Date(timeIntervalSinceNow: -60)

    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var armed = false
        private var writtenAccounts: [String] = []
        private var deletedAccounts: [String] = []
        let reached = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)

        var written: [String] { lock.withLock { writtenAccounts } }
        var deleted: [String] { lock.withLock { deletedAccounts } }
        func arm() { lock.withLock { armed = true } }

        func wrap(_ items: APIKeys.Keychain) -> APIKeys.Keychain {
            var store = items
            store.kind = .synced
            store.read = { [self] account in
                let key = items.read(account)
                let pause = lock.withLock { () -> Bool in
                    defer { armed = false }
                    return armed
                }
                if pause {
                    reached.signal()
                    _ = release.wait(timeout: .now() + 20)
                }
                return key
            }
            store.write = { [self] account, key, label, comment, ending, saved in
                lock.withLock { writtenAccounts.append(account) }
                return items.write(account, key, label, comment, ending, saved)
            }
            store.add = { [self] account, key, label, comment, ending, saved in
                lock.withLock { writtenAccounts.append(account) }
                return items.write(account, key, label, comment, ending, saved)
            }
            store.delete = { [self] account in
                lock.withLock { deletedAccounts.append(account) }
                return items.delete(account)
            }
            return store
        }
    }

    struct Setup {
        let login: APIKeys.Keychain, synced: APIKeys.Keychain, replaced: APIKeys.Keychain
        let items: APIKeys.Keychain
        let gate: Gate
        let stores: KeySync.Stores
    }

    static func make(loginKey: String? = nil) -> Setup {
        var login = APIKeys.Keychain.inMemory(), replaced = APIKeys.Keychain.inMemory()
        login.kind = .legacy
        replaced.kind = .legacy
        let items = APIKeys.Keychain.inMemory()
        _ = items.write(account, oldKey, "AllInOneIME: OpenAI", "api.openai.com", "MPLE", long)
        if let loginKey { _ = login.write(account, loginKey, "AllInOneIME: OpenAI", "api.openai.com", "MPLE", long.addingTimeInterval(-3600)) }
        let gate = Gate()
        let synced = gate.wrap(items)
        let stores = KeySync.Stores(login: login, synced: synced, replaced: replaced, syncing: true)
        return Setup(login: login, synced: synced, replaced: replaced, items: items, gate: gate, stores: stores)
    }

    @discardableResult
    static func turnOff(_ setup: Setup, during: () -> Void) -> Bool {
        setup.gate.arm()
        let done = DispatchSemaphore(value: 0)
        let thread = Thread { _ = try? setup.stores.turn(syncing: false); done.signal() }
        thread.start()
        let reached = setup.gate.reached.wait(timeout: .now() + 10) == .success
        during()
        setup.gate.release.signal()
        _ = done.wait(timeout: .now() + 20)
        return reached
    }

    @Test("A key removed while the copy-back runs is not copied back into the login keychain")
    func removedDuringCopyBackStaysRemoved() {
        let setup = Self.make()
        let reached = Self.turnOff(setup) {
            #expect(setup.stores.store.delete(Self.account) != .failed(-1))
        }
        #expect(reached, "the copy-back never paused inside its read of the synced key")
        #expect(setup.login.read(Self.account) == nil, "the removed key was copied back into the login keychain")
        #expect(setup.login.attributes(Self.account) == nil)
    }

    @Test("A key saved while the copy-back runs goes to the login keychain, never into the synced store")
    func savedDuringCopyBackGoesToLoginOnly() {
        let setup = Self.make()
        Self.turnOff(setup) {
            _ = setup.stores.store.write(Self.account, Self.newKey, "AllInOneIME: OpenAI", "api.openai.com", "MPLE", Self.recent)
        }
        #expect(setup.items.read(Self.account) == Self.oldKey, "the save went into iCloud Keychain")
        #expect(setup.gate.written.isEmpty, "the synced store was written to: \(setup.gate.written)")
        #expect(setup.login.read(Self.account) == Self.newKey, "the key saved here is not the one in the login keychain")
    }

    @Test("A key removed while the copy-back runs is never deleted from the synced store (the other Macs keep it)")
    func removedDuringCopyBackLeavesSyncedAlone() {
        let setup = Self.make(loginKey: Self.oldKey)
        Self.turnOff(setup) {
            _ = setup.stores.store.delete(Self.account)
        }
        #expect(setup.gate.deleted.isEmpty, "the synced store was deleted from: \(setup.gate.deleted)")
        #expect(setup.items.read(Self.account) == Self.oldKey, "Remove… deleted the key from iCloud Keychain")
    }

    @Test("Guard: turning off copies the synced key into the login keychain and leaves the synced one alone")
    func copyBackStillWorks() throws {
        let setup = Self.make()
        let moves = try setup.stores.turn(syncing: false)
        #expect(moves.isComplete)
        #expect(setup.login.read(Self.account) == Self.oldKey)
        #expect(setup.items.read(Self.account) == Self.oldKey)
        #expect(setup.gate.deleted.isEmpty)
        #expect(!setup.stores.syncing)
    }

    @Test("Guard: after key sync is off, Remove… and saves stay on this Mac")
    func afterOffStaysLocal() throws {
        let setup = Self.make()
        try setup.stores.turn(syncing: false)
        _ = setup.stores.store.write(Self.account, Self.newKey, "AllInOneIME: OpenAI", "api.openai.com", "MPLE", Self.recent)
        #expect(setup.login.read(Self.account) == Self.newKey)
        #expect(setup.items.read(Self.account) == Self.oldKey)
        _ = setup.stores.store.delete(Self.account)
        #expect(setup.login.read(Self.account) == nil)
        #expect(setup.items.read(Self.account) == Self.oldKey, "Remove… with sync off deleted the key on the other Macs")
    }

    @Test("Guard: while key sync is on, a save goes to the synced store and Remove… removes it everywhere")
    func whileOnSavesAndRemovesEverywhere() {
        let setup = Self.make()
        _ = setup.stores.store.write(Self.account, Self.newKey, "AllInOneIME: OpenAI", "api.openai.com", "MPLE", Self.recent)
        #expect(setup.items.read(Self.account) == Self.newKey)
        _ = setup.stores.store.delete(Self.account)
        #expect(setup.items.read(Self.account) == nil)
    }

    @Test("Guard: a copy-back with nothing removed meanwhile still copies a key of another account")
    func otherAccountStillCopiedBack() throws {
        let setup = Self.make()
        _ = setup.items.write("anthropic", "sk-ant-EXAMPLE", "AllInOneIME: Anthropic", "api.anthropic.com", "MPLE", Self.long)
        Self.turnOff(setup) { _ = setup.stores.store.delete(Self.account) }
        #expect(setup.login.read("anthropic") == "sk-ant-EXAMPLE")
        #expect(setup.login.read(Self.account) == nil)
    }
}

import AllInOneIMECore
import CRime
import Foundation

public final class RimeService {
    public enum DeploymentStatus: Sendable {
        case idle, deploying, succeeded, failed
    }

    public static let shared = RimeService()

    let api: UnsafeMutablePointer<RimeApi>
    public var isStarted: Bool { stateLock.withLock { started != nil } }
    private var started: Started?
    private let stateLock = NSLock()
    let startLock = NSRecursiveLock()
    static let trail = RimeStartTrail()
    public var sharedDataDir: URL? { stateLock.withLock { started?.sharedDataDir } }
    public var userDataDir: URL? { stateLock.withLock { started?.userDataDir } }
    public var openCCDir: URL? { stateLock.withLock { started?.openCCDir } }

    private init() {
        api = rime_get_api()
    }

    public var version: String {
        api.pointee.get_version().map { String(cString: $0) } ?? "?"
    }

    public var isReady: Bool {
        guard isStarted, !isShuttingDown, !redeployPending, !isSyncing else { return false }
        return api.pointee.is_maintenance_mode() == 0
    }

    public var deploymentStatus: DeploymentStatus {
        deploymentLock.lock(); defer { deploymentLock.unlock() }
        return lastDeploymentStatus
    }
    public var deploymentError: String? {
        deploymentLock.lock(); defer { deploymentLock.unlock() }
        return lastDeploymentError
    }
    private let deploymentLock = NSLock()
    private var lastDeploymentStatus: DeploymentStatus = .idle
    private var lastDeploymentError: String?
    private func setDeploymentStatus(_ value: DeploymentStatus, error: String? = nil) {
        deploymentLock.lock()
        lastDeploymentStatus = value
        lastDeploymentError = error
        deploymentLock.unlock()
    }

    private let syncLock = NSLock()
    private var syncing = false
    private var (redeployWanted, starting, invalidateSchemaWanted) = (false, false, false)
    private var redeployPoll: DispatchWorkItem?
    private let redeployLock = NSLock()
    private var deployedSince: Date?
    var beforeMaintenance: (() -> Void)?
    private var redeployPending: Bool {
        redeployLock.lock(); defer { redeployLock.unlock() }
        return redeployWanted || starting
    }
    public var isSyncing: Bool { syncLock.lock(); defer { syncLock.unlock() }; return syncing }
    private func setSyncing(_ on: Bool) { syncLock.lock(); syncing = on; syncLock.unlock() }

    public func start(sharedDataDir: URL, userDataDir: URL, logDir: URL?, fullCheck: Bool = false, openCCDir: URL? = nil) throws {
        startLock.lock(); defer { startLock.unlock() }
        guard !isStarted, !isShuttingDown else { return }
        try Self.prepareUserFolder(sharedDataDir: sharedDataDir, userDataDir: userDataDir, logDir: logDir, openCCDir: openCCDir)
        let trail = Self.trail
        trail.begin(in: logDir ?? userDataDir)

        var traits = RimeTraits()
        traits.data_size = Int32(MemoryLayout<RimeTraits>.size - MemoryLayout<Int32>.size)
        traits.shared_data_dir = sharedDataDir.path.cStringLivingForTheProcess
        traits.user_data_dir = userDataDir.path.cStringLivingForTheProcess
        traits.distribution_name = "AllInOneIME".cStringLivingForTheProcess
        traits.distribution_code_name = "AllInOneIME".cStringLivingForTheProcess
        traits.distribution_version = (
            Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0").cStringLivingForTheProcess
        traits.app_name = "rime.allinoneime".cStringLivingForTheProcess
        traits.min_log_level = 1
        traits.log_dir = (logDir?.path ?? "").cStringLivingForTheProcess
        trail.step("setup")
        api.pointee.setup(&traits)
        trail.step("notification handler")
        api.pointee.set_notification_handler({ context, _, type, value in
            guard let context, let type, let value, String(cString: type) == "deploy" else { return }
            let service = Unmanaged<RimeService>.fromOpaque(context).takeUnretainedValue()
            let status = String(cString: value)
            RimeService.trail.step("deploy " + status)
            switch status {
            case "start": RimeService.markDeploymentThread(); service.setDeploymentStatus(.deploying)
            case "success": service.setDeploymentStatus(.succeeded)
            case "failure": service.setDeploymentStatus(.failed)
            default: break
            }
        }, Unmanaged.passUnretained(self).toOpaque())
        trail.step("initialize")
        api.pointee.initialize(nil)
        _ = Self.endsAtExit
        let asked = Date()
        do { try PersonalDictionaryStore.datePatches(userDirectory: userDataDir, since: nil) }
        catch { Self.log.error("the Rime patches' times not set: \(type(of: error)), \(private: error.localizedDescription)") }
        deployedSince = asked
        trail.step("start maintenance")
        let deploying = api.pointee.start_maintenance(fullCheck ? 1 : 0) != 0
        let english = EnglishLoad(sharedDataDir)
        let done = Started(sharedDataDir: sharedDataDir, userDataDir: userDataDir, openCCDir: openCCDir, englishLoad: english)
        stateLock.withLock { started = done }
        Self.log.notice(deploying ? "librime started, deploying" : "librime started, no deployment started")
        trail.step("started")
    }

    static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "rime")

    public var englishDictionary: EnglishDictionary? { englishLoad?.dictionary }
    var englishLoad: EnglishLoad? { stateLock.withLock { started?.englishLoad } }

    final class EnglishLoad: @unchecked Sendable {
        private let lock = NSLock()
        let reading = DispatchGroup()
        private var loaded: EnglishDictionary?

        init(_ folder: URL, load: @escaping @Sendable (URL) -> EnglishDictionary? = { EnglishDictionary.load(rimeData: $0) }) {
            reading.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let dictionary = load(folder)
                self.lock.withLock { self.loaded = dictionary }
                self.reading.leave()
            }
        }

        var dictionary: EnglishDictionary? { lock.withLock { loaded } }
    }

    public func redeploy(invalidateGeneratedSchema: Bool = false) {
        guard isStarted, !isShuttingDown else { return }
        redeployLock.lock()
        redeployWanted = true
        invalidateSchemaWanted = invalidateSchemaWanted || invalidateGeneratedSchema
        redeployLock.unlock()
        startRequestedRedeploy()
    }

    private func startRequestedRedeploy() {
        redeployLock.lock()
        guard redeployWanted, !starting, !isSyncing else { return redeployLock.unlock() }
        guard api.pointee.is_maintenance_mode() == 0, sessionCalls == 0 else {
            if redeployPoll == nil {
                let poll = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.redeployLock.lock()
                    self.redeployPoll = nil
                    self.redeployLock.unlock()
                    self.startRequestedRedeploy()
                }
                redeployPoll = poll
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: poll)
            }
            return redeployLock.unlock()
        }
        (redeployWanted, starting) = (false, true)
        redeployPoll?.cancel()
        let invalidateSchema = invalidateSchemaWanted
        (redeployPoll, invalidateSchemaWanted) = (nil, false)
        redeployLock.unlock()
        defer {
            redeployLock.lock()
            starting = false
            let again = redeployWanted
            redeployLock.unlock()
            if again { startRequestedRedeploy() }
        }
        if let sharedDataDir, let userDataDir { Self.supplyLuaData(sharedDataDir: sharedDataDir, userDataDir: userDataDir) }
        if let openCCDir, let userDataDir { Self.supplyOpenCC(from: openCCDir, userDataDir: userDataDir) }
        let asked = Date()
        if let userDataDir {
            do { try PersonalDictionaryStore.datePatches(userDirectory: userDataDir, since: deployedSince, all: invalidateSchema) }
            catch {
                setDeploymentStatus(.failed, error: error.localizedDescription)
                return
            }
        }
        deployedSince = asked
        withLibrimeStartedAgain {
            setDeploymentStatus(.deploying)
            beforeMaintenance?()
            if api.pointee.start_maintenance(1) == 0, deploymentStatus == .deploying {
                setDeploymentStatus(.failed)
            }
        }
    }

    @discardableResult
    public func syncUserData(done: ((Bool) -> Void)? = nil) -> Bool {
        guard isReady else { return false }
        setSyncing(true)
        dropSessions()
        let api = self.api
        DispatchQueue.global(qos: .utility).async {
            let ok = api.pointee.run_task("installation_update") != 0 && api.pointee.run_task("user_dict_sync") != 0
            self.setSyncing(false)
            DispatchQueue.main.async {
                self.startRequestedRedeploy()
                done?(ok)
            }
        }
        return true
    }

    @discardableResult
    public func waitUntilReady(timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !isReady && Date() < deadline {
            startRequestedRedeploy()
            Thread.sleep(forTimeInterval: 0.05)
        }
        return isReady
    }

    let sessionState = Locked(initialState: SessionState())
    let sessionCreateLock = NSLock()
}

public final class RimeSession: PinyinEngine {
    let api: UnsafeMutablePointer<RimeApi>
    public let id: RimeSessionId
    let generation: Int

    init?(api: UnsafeMutablePointer<RimeApi>, generation: Int) {
        self.api = api
        self.generation = generation
        id = api.pointee.create_session()
        guard id != 0 else { return nil }
    }

    private func enter() -> Bool { RimeService.shared.enterSession(generation) }
    private func leave() { RimeService.shared.leaveSession() }

    deinit {
        guard enter() else { return }
        defer { leave() }
        _ = api.pointee.destroy_session(id)
    }

    public var isValid: Bool {
        guard enter() else { return false }
        defer { leave() }
        return api.pointee.find_session(id) != 0
    }

    public var schema: String? {
        guard enter() else { return nil }
        defer { leave() }
        var buffer = [CChar](repeating: 0, count: 256)
        guard api.pointee.get_current_schema(id, &buffer, buffer.count - 1) != 0 else { return nil }
        return String(cString: buffer)
    }

    public func selectSchema(_ id: String) -> Bool {
        guard enter() else { return false }
        defer { leave() }
        if schema == id { return true }
        guard Self.isDeployed(id, api: api), api.pointee.select_schema(self.id, id) != 0 else { return false }
        return schema == id
    }

    static func isDeployed(_ id: String, api: UnsafeMutablePointer<RimeApi>) -> Bool {
        var config = RimeConfig()
        guard api.pointee.schema_open(id, &config) != 0 else { return false }
        defer { _ = api.pointee.config_close(&config) }
        return api.pointee.config_get_cstring(&config, "schema/schema_id").map { String(cString: $0) } == id
    }

    private var typed: PinyinScheme? { schema.flatMap(PinyinScheme.init(rawValue:)) }
    private var zhuyin: Bool { schema == PinyinScheme.zhuyin.schema }

    public var learns = true {
        didSet {
            guard learns != oldValue, enter() else { return }
            defer { leave() }
            if !learns { autoCommits = api.pointee.get_option(id, "_auto_commit") != 0 }
            api.pointee.set_option(id, "_auto_commit", learns && autoCommits && !zhuyin ? 1 : 0)
        }
    }
    private var autoCommits = true

    private var unlearned = ""
    private var shiftTap = false

    public func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        guard enter() else { return false }
        defer { leave() }
        let shift = keycode == RimeKey.shiftL || keycode == RimeKey.shiftR
        if learns, shift, mask & RimeKey.releaseMask != 0, zhuyin {
            let latin = api.pointee.get_option(id, "ascii_mode") != 0
            let handled = api.pointee.process_key(id, keycode, mask) != 0
            if (api.pointee.get_option(id, "ascii_mode") != 0) != latin, composition() != nil {
                _ = api.pointee.commit_composition(id)
            }
            return handled
        }
        guard !learns else { return api.pointee.process_key(id, keycode, mask) != 0 }
        if mask & RimeKey.releaseMask != 0 {
            if shift, shiftTap, let before = composition(), before.picked || typed?.isPinyin == false {
                put(typed?.isPinyin == false ? before.preview : before.converted + before.lettersAfterThePick(input: rawInput, shuangpin: typed?.isShuangpin ?? false))
            }
            shiftTap = false
            return api.pointee.process_key(id, keycode, mask) != 0
        }
        shiftTap = shift
        if api.pointee.get_option(id, "_auto_commit") != 0 { api.pointee.set_option(id, "_auto_commit", 0) }
        let zhuyin = self.zhuyin
        let editing = Self.editingKeys.contains(keycode) || mask & RimeKey.controlMask != 0 || zhuyin && keycode == RimeKey.space
        if let before = composition() {
            if keycode == RimeKey.returnKey, mask & RimeKey.controlMask == 0, before.picked || zhuyin {
                put(zhuyin ? before.preview : before.converted + before.lettersAfterThePick(input: rawInput, shuangpin: typed?.isShuangpin ?? false))
                return true
            }
            if before.isConfirmed, !editing {
                put(before.preview)
                if keycode == RimeKey.space && mask == 0 { return true }
            }
        }
        let handled = api.pointee.process_key(id, keycode, mask) != 0
        if !editing, !zhuyin, let after = composition(), after.isConfirmed { put(after.preview) }
        return handled
    }

    static let editingKeys: Set<Int32> = [RimeKey.backSpace, RimeKey.delete, RimeKey.escape, RimeKey.left, RimeKey.right,
                                          RimeKey.up, RimeKey.down, RimeKey.home, RimeKey.end, RimeKey.pageUp,
                                          RimeKey.pageDown, RimeKey.tab, RimeKey.shiftL, RimeKey.shiftR]

    private func put(_ text: String) {
        unlearned += text
        api.pointee.clear_composition(id)
    }

    struct Composition {
        var preedit: [UInt8]
        var selection: Range<Int>
        var hasMenu: Bool
        var preview: String

        var picked: Bool { selection.lowerBound > 0 }
        var isConfirmed: Bool { !preedit.isEmpty && !hasMenu && selection.isEmpty && selection.lowerBound >= preedit.count }
        var converted: String { String(decoding: preedit[..<min(selection.lowerBound, preedit.count)], as: UTF8.self) }

        func lettersAfterThePick(input: String, shuangpin: Bool = false) -> String {
            let delimiters: Set<Character> = [" ", "'"]
            let shown = String(decoding: preedit[min(selection.lowerBound, preedit.count)...], as: UTF8.self)
            var count = shown.filter { !delimiters.contains($0) }.count
            if shuangpin {
                let syllables = shown.split(whereSeparator: delimiters.contains).count
                count = 2 * syllables - input.filter { !delimiters.contains($0) }.count % 2
            }
            var letters: [Character] = []
            for character in input.reversed() where count > 0 {
                letters.insert(character, at: 0)
                if !delimiters.contains(character) { count -= 1 }
            }
            return count == 0 ? String(letters).filter { !delimiters.contains($0) } : shown.filter { !delimiters.contains($0) }
        }
    }

    func composition() -> Composition? {
        guard enter() else { return nil }
        defer { leave() }
        var context = RimeContext()
        context.data_size = Int32(MemoryLayout<RimeContext>.size - MemoryLayout<Int32>.size)
        guard api.pointee.get_context(id, &context) != 0 else { return nil }
        defer { _ = api.pointee.free_context(&context) }
        guard let preedit = context.composition.preedit else { return nil }
        let bytes = Array(String(cString: preedit).utf8)
        let start = max(0, min(Int(context.composition.sel_start), bytes.count))
        let end = max(start, min(Int(context.composition.sel_end), bytes.count))
        let preview = context.commit_text_preview.map { String(cString: $0) } ?? String(decoding: bytes, as: UTF8.self)
        return Composition(preedit: bytes, selection: start..<end, hasMenu: context.menu.num_candidates > 0, preview: preview)
    }

    public func takeCommit() -> String? {
        guard enter() else { return nil }
        defer { leave() }
        let unlearned = self.unlearned
        self.unlearned = ""
        var commit = RimeCommit()
        commit.data_size = Int32(MemoryLayout<RimeCommit>.size - MemoryLayout<Int32>.size)
        guard api.pointee.get_commit(id, &commit) != 0 else { return unlearned.isEmpty ? nil : unlearned }
        defer { _ = api.pointee.free_commit(&commit) }
        let text = commit.text.map { String(cString: $0) }
        return unlearned.isEmpty ? text : unlearned + (text ?? "")
    }

    public func snapshot() -> EngineSnapshot {
        var snap = EngineSnapshot()
        guard enter() else { return snap }
        defer { leave() }
        var status = RimeStatus()
        status.data_size = Int32(MemoryLayout<RimeStatus>.size - MemoryLayout<Int32>.size)
        if api.pointee.get_status(id, &status) != 0 {
            snap.isComposing = status.is_composing != 0
            snap.isAsciiMode = status.is_ascii_mode != 0
            _ = api.pointee.free_status(&status)
        }
        var context = RimeContext()
        context.data_size = Int32(MemoryLayout<RimeContext>.size - MemoryLayout<Int32>.size)
        guard api.pointee.get_context(id, &context) != 0 else { return snap }
        defer { _ = api.pointee.free_context(&context) }

        if let preedit = context.composition.preedit {
            let text = String(cString: preedit)
            snap.preedit = text
            snap.cursor = Self.characterOffset(utf8: Int(context.composition.cursor_pos), in: text)
        }
        let menu = context.menu
        snap.highlighted = Int(menu.highlighted_candidate_index)
        snap.pageNumber = Int(menu.page_no)
        snap.isLastPage = menu.is_last_page != 0
        let selectKeys = menu.select_keys.map { Array(String(cString: $0)) } ?? []
        if let candidates = menu.candidates {
            for i in 0..<Int(max(menu.num_candidates, 0)) {
                let candidate = candidates[i]
                let label: String
                if let labels = context.select_labels, let l = labels[i] {
                    label = String(cString: l)
                } else if i < selectKeys.count {
                    label = String(selectKeys[i])
                } else {
                    label = String((i + 1) % 10)
                }
                snap.candidates.append(EngineCandidate(
                    label: label,
                    text: candidate.text.map { String(cString: $0) } ?? "",
                    comment: candidate.comment.map { String(cString: $0) } ?? ""))
            }
        }
        if !snap.preedit.isEmpty { snap.isComposing = true }
        return snap
    }

    public func selectCandidate(onPage index: Int) -> Bool {
        guard enter() else { return false }
        defer { leave() }
        let selected = api.pointee.select_candidate_on_current_page(id, index) != 0
        if !learns, !zhuyin, let after = composition(), after.isConfirmed { put(after.preview) }
        return selected
    }

    public func deleteCandidate(onPage index: Int) -> Bool {
        guard index >= 0, enter() else { return false }
        defer { leave() }
        guard !isDerived(onPage: index) else { return false }
        return api.pointee.delete_candidate_on_current_page(id, index) != 0
    }

    private func isDerived(onPage index: Int) -> Bool {
        api.pointee.set_property(id, RemovedCandidates.derivedProperty, "")
        api.pointee.set_property(id, RemovedCandidates.askedProperty, String(index))
        var answer = [CChar](repeating: 0, count: 8)
        if api.pointee.get_property(id, RemovedCandidates.derivedProperty, &answer, answer.count - 1) != 0 {
            return String(cString: answer) == "1"
        }
        let page = snapshot().candidates
        return page.indices.contains(index) && !RemovedCandidates.mayBeAWord(page[index].text)
    }

    private var removedProperty = ""

    public func setRemovedCandidates(_ texts: [String]) {
        let value = texts.filter { !$0.utf8.contains { $0 == 0x0A || $0 == 0 } }.joined(separator: "\n")
        guard value != removedProperty, enter() else { return }
        defer { leave() }
        removedProperty = value
        api.pointee.set_property(id, RemovedCandidates.property, value)
    }

    public func commitComposition() -> String? {
        guard enter() else { return nil }
        defer { leave() }
        if !learns {
            guard let composition = composition() else { return takeCommit() }
            put(composition.preview)
            return takeCommit()
        }
        guard api.pointee.commit_composition(id) != 0 else { return nil }
        return takeCommit()
    }

    public var rawInput: String {
        guard enter() else { return "" }
        defer { leave() }
        return api.pointee.get_input(id).map { String(cString: $0) } ?? ""
    }

    public func clearComposition() {
        guard enter() else { return }
        defer { leave() }
        api.pointee.clear_composition(id)
    }

    public func setAsciiMode(_ on: Bool) {
        guard enter() else { return }
        defer { leave() }
        api.pointee.set_option(id, "ascii_mode", on ? 1 : 0)
    }

    static func characterOffset(utf8 offset: Int, in text: String) -> Int {
        let bytes = Array(text.utf8)
        let clamped = max(0, min(offset, bytes.count))
        return String(decoding: bytes[..<clamped], as: UTF8.self).count
    }
}

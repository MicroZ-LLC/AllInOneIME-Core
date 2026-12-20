import AllInOneIMECore
import Foundation

public enum WireVersion {
    public static let current = 1
    public static let supported = [1]
}

public struct WireField: Codable, Equatable, Sendable {
    public var app: String
    public var process: String
    public var secure: Bool
    public var readOnly: Bool
    public var scopes: [Int]
    public var layout: String

    public init(app: String = "", process: String = "", secure: Bool = false, readOnly: Bool = false,
                scopes: [Int] = [], layout: String = "") {
        self.app = app
        self.process = process
        self.secure = secure
        self.readOnly = readOnly
        self.scopes = scopes
        self.layout = layout
    }

    enum CodingKeys: String, CodingKey { case app, process, secure, readOnly, scopes, layout }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        app = try c.decodeIfPresent(String.self, forKey: .app) ?? ""
        process = try c.decodeIfPresent(String.self, forKey: .process) ?? ""
        secure = try c.decodeIfPresent(Bool.self, forKey: .secure) ?? false
        readOnly = try c.decodeIfPresent(Bool.self, forKey: .readOnly) ?? false
        scopes = try c.decodeIfPresent([Int].self, forKey: .scopes) ?? []
        layout = try c.decodeIfPresent(String.self, forKey: .layout) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeUnlessDefault(app, forKey: .app)
        try c.encodeUnlessDefault(process, forKey: .process)
        try c.encodeUnlessDefault(secure, forKey: .secure)
        try c.encodeUnlessDefault(readOnly, forKey: .readOnly)
        try c.encodeUnlessDefault(scopes, forKey: .scopes)
        try c.encodeUnlessDefault(layout, forKey: .layout)
    }
}

extension WireField {
    public static let passwordScopes: Set<Int> = [31, 63, 64, 65, 66]
    public static let privateScope = 61

    public var keepsNothing: Bool {
        secure || scopes.contains { Self.passwordScopes.contains($0) || $0 == Self.privateScope }
    }
}

public struct WireContext: Codable, Equatable, Sendable {
    public var sel: [Int]?
    public var before: String
    public var selText: String
    public var selTruncated: Bool
    public var comp: Int?

    public init(sel: [Int]? = nil, before: String = "", selText: String = "", selTruncated: Bool = false, comp: Int? = nil) {
        self.sel = sel
        self.before = before
        self.selText = selText
        self.selTruncated = selTruncated
        self.comp = comp
    }

    public var selection: Range<Int>? {
        guard let sel, sel.count == 2, sel[0] >= 0, sel[1] >= sel[0] else { return nil }
        return sel[0]..<sel[1]
    }

    enum CodingKeys: String, CodingKey { case sel, before, selText, selTruncated, comp }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sel = try c.decodeIfPresent([Int].self, forKey: .sel)
        before = try c.decodeIfPresent(String.self, forKey: .before) ?? ""
        selText = try c.decodeIfPresent(String.self, forKey: .selText) ?? ""
        selTruncated = try c.decodeIfPresent(Bool.self, forKey: .selTruncated) ?? false
        comp = try c.decodeIfPresent(Int.self, forKey: .comp)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(sel, forKey: .sel)
        try c.encodeUnlessDefault(before, forKey: .before)
        try c.encodeUnlessDefault(selText, forKey: .selText)
        try c.encodeUnlessDefault(selTruncated, forKey: .selTruncated)
        if let comp, comp != 0 { try c.encode(comp, forKey: .comp) }
    }
}

public struct WireKey: Codable, Equatable, Sendable {
    public var vk: UInt16?
    public var scan: UInt16?
    public var extended: Bool
    public var text: String
    public var textIgnoringModifiers: String?
    public var isDeadKey: Bool
    public var isRepeat: Bool
    public var modifiers: Modifiers
    public var key: Key?
    public var usage: UInt16?

    public init(vk: UInt16? = nil, scan: UInt16? = nil, extended: Bool = false, text: String = "",
                textIgnoringModifiers: String? = nil, isDeadKey: Bool = false, isRepeat: Bool = false,
                modifiers: Modifiers = [], key: Key? = nil, usage: UInt16? = nil) {
        self.vk = vk
        self.scan = scan
        self.extended = extended
        self.text = text
        self.textIgnoringModifiers = textIgnoringModifiers
        self.isDeadKey = isDeadKey
        self.isRepeat = isRepeat
        self.modifiers = modifiers
        self.key = key
        self.usage = usage
    }

    enum CodingKeys: String, CodingKey {
        case vk, scan, extended, text, textIgnoringModifiers, isDeadKey, isRepeat, modifiers, key, usage
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vk = try c.decodeIfPresent(UInt16.self, forKey: .vk)
        scan = try c.decodeIfPresent(UInt16.self, forKey: .scan)
        extended = try c.decodeIfPresent(Bool.self, forKey: .extended) ?? false
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        textIgnoringModifiers = try c.decodeIfPresent(String.self, forKey: .textIgnoringModifiers)
        isDeadKey = try c.decodeIfPresent(Bool.self, forKey: .isDeadKey) ?? false
        isRepeat = try c.decodeIfPresent(Bool.self, forKey: .isRepeat) ?? false
        modifiers = try c.decodeIfPresent(Modifiers.self, forKey: .modifiers) ?? []
        key = try c.decodeIfPresent(Key.self, forKey: .key)
        usage = try c.decodeIfPresent(UInt16.self, forKey: .usage)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(vk, forKey: .vk)
        try c.encodeIfPresent(scan, forKey: .scan)
        try c.encodeUnlessDefault(extended, forKey: .extended)
        try c.encodeUnlessDefault(text, forKey: .text)
        if let textIgnoringModifiers, !textIgnoringModifiers.isEmpty {
            try c.encode(textIgnoringModifiers, forKey: .textIgnoringModifiers)
        }
        try c.encodeUnlessDefault(isDeadKey, forKey: .isDeadKey)
        try c.encodeUnlessDefault(isRepeat, forKey: .isRepeat)
        if !modifiers.isEmpty { try c.encode(modifiers, forKey: .modifiers) }
        try c.encodeIfPresent(key, forKey: .key)
        try c.encodeIfPresent(usage, forKey: .usage)
    }

    public static func isModifier(vk: UInt16) -> Bool {
        (0x10...0x12).contains(vk) || vk == 0x5B || vk == 0x5C || (0xA0...0xA5).contains(vk)
    }
}

public struct Segment: Codable, Equatable, Sendable {
    public var from: Int
    public var to: Int
    public var style: String

    public init(from: Int, to: Int, style: String) {
        self.from = from
        self.to = to
        self.style = style
    }

    public enum Style {
        public static let raw = "raw"
        public static let draft = "draft"
        public static let converted = "converted"
        public static let target = "target"
    }
}

public enum Output: Equatable, Sendable {
    case commit(text: String, deleteBefore: Int = 0, deleteAfter: Int = 0, afterKey: Bool = false)
    case composition(text: String, caret: Int = 0, segments: [Segment] = [], typed: String? = nil)
    case panel(shown: Bool)
    case allowForeground
    case unknown(op: String)

    public var op: String {
        switch self {
        case .commit: return "commit"
        case .composition: return "composition"
        case .panel: return "panel"
        case .allowForeground: return "allowForeground"
        case let .unknown(op): return op
        }
    }
}

extension Output: Codable {
    enum CodingKeys: String, CodingKey { case op, text, deleteBefore, deleteAfter, afterKey, caret, segments, typed, shown }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let op = try c.decode(String.self, forKey: .op)
        switch op {
        case "commit":
            self = .commit(text: try c.decode(String.self, forKey: .text),
                           deleteBefore: try c.decodeIfPresent(Int.self, forKey: .deleteBefore) ?? 0,
                           deleteAfter: try c.decodeIfPresent(Int.self, forKey: .deleteAfter) ?? 0,
                           afterKey: try c.decodeIfPresent(Bool.self, forKey: .afterKey) ?? false)
        case "composition":
            self = .composition(text: try c.decodeIfPresent(String.self, forKey: .text) ?? "",
                                caret: try c.decodeIfPresent(Int.self, forKey: .caret) ?? 0,
                                segments: try c.decodeIfPresent([Segment].self, forKey: .segments) ?? [],
                                typed: try c.decodeIfPresent(String.self, forKey: .typed))
        case "panel":
            self = .panel(shown: try c.decodeIfPresent(Bool.self, forKey: .shown) ?? false)
        case "allowForeground":
            self = .allowForeground
        default:
            self = .unknown(op: op)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(op, forKey: .op)
        switch self {
        case let .commit(text, deleteBefore, deleteAfter, afterKey):
            try c.encode(text, forKey: .text)
            try c.encodeUnlessDefault(deleteBefore, forKey: .deleteBefore)
            try c.encodeUnlessDefault(deleteAfter, forKey: .deleteAfter)
            try c.encodeUnlessDefault(afterKey, forKey: .afterKey)
        case let .composition(text, caret, segments, typed):
            try c.encode(text, forKey: .text)
            try c.encodeUnlessDefault(caret, forKey: .caret)
            try c.encodeUnlessDefault(segments, forKey: .segments)
            try c.encodeIfPresent(typed, forKey: .typed)
        case let .panel(shown):
            try c.encode(shown, forKey: .shown)
        case .allowForeground, .unknown:
            break
        }
    }
}

public struct WireErrorCode: RawRepresentable, Codable, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public var description: String { rawValue }

    public static let badFrame = WireErrorCode(rawValue: "badFrame")
    public static let tooLarge = WireErrorCode(rawValue: "tooLarge")
    public static let unsupportedVersion = WireErrorCode(rawValue: "unsupportedVersion")
    public static let unknownType = WireErrorCode(rawValue: "unknownType")
    public static let badMessage = WireErrorCode(rawValue: "badMessage")
    public static let noSession = WireErrorCode(rawValue: "noSession")
    public static let notFocused = WireErrorCode(rawValue: "notFocused")
    public static let limit = WireErrorCode(rawValue: "limit")
    public static let `internal` = WireErrorCode(rawValue: "internal")
    public static let notAllowed = WireErrorCode(rawValue: "notAllowed")

    public var isFatal: Bool { self == .badFrame || self == .tooLarge || self == .unsupportedVersion }
}

public struct Hello: Codable, Equatable, Sendable {
    public var versions: [Int]
    public var client: String
    public var platform: String
    public var arch: String
    public var pid: UInt32?
    public var tid: UInt32?
    public var capabilities: [String]

    public init(versions: [Int] = WireVersion.supported, client: String, platform: String = "win", arch: String = "x64",
                pid: UInt32? = nil, tid: UInt32? = nil, capabilities: [String] = []) {
        self.versions = versions
        self.client = client
        self.platform = platform
        self.arch = arch
        self.pid = pid
        self.tid = tid
        self.capabilities = capabilities
    }

    enum CodingKeys: String, CodingKey { case versions, client, platform, arch, pid, tid, capabilities }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        versions = try c.decode([Int].self, forKey: .versions)
        client = try c.decodeIfPresent(String.self, forKey: .client) ?? ""
        platform = try c.decodeIfPresent(String.self, forKey: .platform) ?? ""
        arch = try c.decodeIfPresent(String.self, forKey: .arch) ?? ""
        pid = try c.decodeIfPresent(UInt32.self, forKey: .pid)
        tid = try c.decodeIfPresent(UInt32.self, forKey: .tid)
        capabilities = try c.decodeIfPresent([String].self, forKey: .capabilities) ?? []
    }

    public static let allowForeground = "allowForeground"
    public static let settings = "settings"
}

public struct KeyFrame: Codable, Equatable, Sendable {
    public var sid: UInt32
    public var t: UInt64
    public var key: WireKey
    public var ctx: WireContext?

    public init(sid: UInt32, t: UInt64, key: WireKey, ctx: WireContext? = nil) {
        self.sid = sid
        self.t = t
        self.key = key
        self.ctx = ctx
    }
}

public enum ClientMessage: Equatable, Sendable {
    case hello(Hello)
    case open(sid: UInt32, field: WireField)
    case focus(sid: UInt32, focus: UInt32, field: WireField?)
    case blur(sid: UInt32)
    case close(sid: UInt32)
    case keyDown(KeyFrame)
    case keyUp(KeyFrame)
    case endComposition(sid: UInt32, reason: String)
    case ping
    case caret(sid: UInt32, rect: [Int], hwnd: UInt64?, exact: Bool)
    case applied(re: UInt32, ok: Bool, reason: String?, ctx: WireContext?)
    case settingsGet
    case settingsSet(field: String, value: AIConfig.JSONValue, revision: UInt64? = nil, shown: AIConfig.JSONValue? = nil)
    case settingsAction(SettingsAction)
    case unknown(type: String)

    public var type: String {
        switch self {
        case .hello: return "hello"
        case .open: return "open"
        case .focus: return "focus"
        case .blur: return "blur"
        case .close: return "close"
        case .keyDown: return "keyDown"
        case .keyUp: return "keyUp"
        case .endComposition: return "endComposition"
        case .ping: return "ping"
        case .caret: return "caret"
        case .applied: return "applied"
        case .settingsGet: return "settingsGet"
        case .settingsSet: return "settingsSet"
        case .settingsAction: return "settingsAction"
        case let .unknown(type): return type
        }
    }

    public var sid: UInt32? {
        switch self {
        case let .open(sid, _), let .focus(sid, _, _), let .blur(sid), let .close(sid), let .endComposition(sid, _),
             let .caret(sid, _, _, _):
            return sid
        case let .keyDown(frame), let .keyUp(frame):
            return frame.sid
        case .hello, .ping, .applied, .settingsGet, .settingsSet, .settingsAction, .unknown:
            return nil
        }
    }

    public var isSettings: Bool {
        switch self {
        case .settingsGet, .settingsSet, .settingsAction: return true
        default: return false
        }
    }

    public var isRequest: Bool {
        switch self {
        case .hello, .keyDown, .keyUp, .blur, .endComposition, .ping, .settingsGet, .settingsSet, .settingsAction: return true
        case .open, .focus, .close, .caret, .applied, .unknown: return false
        }
    }
}

public struct ClientFrame: Equatable, Sendable {
    public var v: Int
    public var id: UInt32
    public var message: ClientMessage

    public init(v: Int = WireVersion.current, id: UInt32, _ message: ClientMessage) {
        self.v = v
        self.id = id
        self.message = message
    }
}

extension ClientFrame: Codable {
    enum CodingKeys: String, CodingKey {
        case v, id, type, sid, re, field, focus, t, key, ctx, reason, rect, hwnd, exact, ok, value, action, item, revision, shown
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = try c.decodeIfPresent(Int.self, forKey: .v) ?? 0
        id = try c.decode(UInt32.self, forKey: .id)
        let type = try c.decode(String.self, forKey: .type)
        func sid() throws -> UInt32 { try c.decode(UInt32.self, forKey: .sid) }
        switch type {
        case "hello":
            message = .hello(try Hello(from: decoder))
        case "open":
            message = .open(sid: try sid(), field: try c.decodeIfPresent(WireField.self, forKey: .field) ?? WireField())
        case "focus":
            message = .focus(sid: try sid(), focus: try c.decodeIfPresent(UInt32.self, forKey: .focus) ?? 0,
                             field: try c.decodeIfPresent(WireField.self, forKey: .field))
        case "blur":
            message = .blur(sid: try sid())
        case "close":
            message = .close(sid: try sid())
        case "keyDown", "keyUp":
            let frame = KeyFrame(sid: try sid(), t: try c.decodeIfPresent(UInt64.self, forKey: .t) ?? 0,
                                 key: try c.decode(WireKey.self, forKey: .key),
                                 ctx: try c.decodeIfPresent(WireContext.self, forKey: .ctx))
            message = type == "keyDown" ? .keyDown(frame) : .keyUp(frame)
        case "endComposition":
            message = .endComposition(sid: try sid(), reason: try c.decodeIfPresent(String.self, forKey: .reason) ?? "")
        case "ping":
            message = .ping
        case "caret":
            message = .caret(sid: try sid(), rect: try c.decode([Int].self, forKey: .rect),
                             hwnd: try c.decodeIfPresent(UInt64.self, forKey: .hwnd),
                             exact: try c.decodeIfPresent(Bool.self, forKey: .exact) ?? true)
        case "applied":
            message = .applied(re: try c.decode(UInt32.self, forKey: .re), ok: try c.decode(Bool.self, forKey: .ok),
                               reason: try c.decodeIfPresent(String.self, forKey: .reason),
                               ctx: try c.decodeIfPresent(WireContext.self, forKey: .ctx))
        case "settingsGet":
            message = .settingsGet
        case "settingsSet":
            guard c.contains(.value) else {
                throw DecodingError.keyNotFound(CodingKeys.value, .init(codingPath: c.codingPath, debugDescription: "no value"))
            }
            let value = try c.decodeNil(forKey: .value) ? AIConfig.JSONValue.null : try c.decode(AIConfig.JSONValue.self, forKey: .value)
            message = .settingsSet(field: try c.decode(String.self, forKey: .field), value: value,
                                   revision: try c.decodeIfPresent(UInt64.self, forKey: .revision),
                                   shown: try c.decodeIfPresent(AIConfig.JSONValue.self, forKey: .shown))
        case "settingsAction":
            message = .settingsAction(SettingsAction(
                field: try c.decode(String.self, forKey: .field), name: try c.decode(String.self, forKey: .action),
                item: try c.decodeIfPresent(String.self, forKey: .item),
                value: try c.decodeIfPresent(AIConfig.JSONValue.self, forKey: .value),
                key: try c.decodeIfPresent(String.self, forKey: .key)))
        default:
            message = .unknown(type: type)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(v, forKey: .v)
        try c.encode(id, forKey: .id)
        try c.encode(message.type, forKey: .type)
        try c.encodeIfPresent(message.sid, forKey: .sid)
        switch message {
        case let .hello(hello):
            try hello.encode(to: encoder)
        case let .open(_, field):
            try c.encode(field, forKey: .field)
        case let .focus(_, focus, field):
            try c.encode(focus, forKey: .focus)
            try c.encodeIfPresent(field, forKey: .field)
        case let .keyDown(frame), let .keyUp(frame):
            try c.encode(frame.t, forKey: .t)
            try c.encode(frame.key, forKey: .key)
            try c.encodeIfPresent(frame.ctx, forKey: .ctx)
        case let .endComposition(_, reason):
            try c.encode(reason, forKey: .reason)
        case let .caret(_, rect, hwnd, exact):
            try c.encode(rect, forKey: .rect)
            try c.encodeIfPresent(hwnd, forKey: .hwnd)
            if !exact { try c.encode(false, forKey: .exact) }
        case let .applied(re, ok, reason, ctx):
            try c.encode(re, forKey: .re)
            try c.encode(ok, forKey: .ok)
            try c.encodeIfPresent(reason, forKey: .reason)
            try c.encodeIfPresent(ctx, forKey: .ctx)
        case let .settingsSet(field, value, revision, shown):
            try c.encode(field, forKey: .field)
            try c.encode(value, forKey: .value)
            try c.encodeIfPresent(revision, forKey: .revision)
            try c.encodeIfPresent(shown, forKey: .shown)
        case let .settingsAction(action):
            try c.encode(action.field, forKey: .field)
            try c.encode(action.name, forKey: .action)
            try c.encodeIfPresent(action.item, forKey: .item)
            try c.encodeIfPresent(action.value, forKey: .value)
            try c.encodeIfPresent(action.key, forKey: .key)
        case .blur, .close, .ping, .settingsGet, .unknown:
            break
        }
    }
}

public struct WireLimits: Codable, Equatable, Sendable {
    public var contextBefore: Int
    public var selection: Int

    public init(contextBefore: Int = 32, selection: Int = 10002) {
        self.contextBefore = contextBefore
        self.selection = selection
    }
}

public struct Welcome: Codable, Equatable, Sendable {
    public var version: Int
    public var engine: String
    public var enginePid: UInt32
    public var capabilities: [String]
    public var limits: WireLimits

    public init(version: Int = WireVersion.current, engine: String, enginePid: UInt32, capabilities: [String] = [],
                limits: WireLimits = WireLimits()) {
        self.version = version
        self.engine = engine
        self.enginePid = enginePid
        self.capabilities = capabilities
        self.limits = limits
    }

    public static let keyUps = "keyUps"
}

public enum EngineMessage: Equatable, Sendable {
    case welcome(re: UInt32, Welcome)
    case result(re: UInt32, handled: Bool = false, outputs: [Output] = [])
    case error(re: UInt32?, code: WireErrorCode, message: String, versions: [Int]? = nil)
    case pong(re: UInt32)
    case apply(sid: UInt32, focus: UInt32, outputs: [Output])
    case bye(reason: String, retryMs: Int)
    case settings(re: UInt32, SettingsAnswer)
    case settingsChanged(revision: UInt64)
    case unknown(type: String)

    public var re: UInt32? {
        switch self {
        case let .welcome(re, _), let .result(re, _, _), let .pong(re), let .settings(re, _): return re
        case let .error(re, _, _, _): return re
        case .apply, .bye, .settingsChanged, .unknown: return nil
        }
    }

    public var type: String {
        switch self {
        case .welcome: return "welcome"
        case .result: return "result"
        case .error: return "error"
        case .pong: return "pong"
        case .apply: return "apply"
        case .bye: return "bye"
        case .settings: return "settings"
        case .settingsChanged: return "settingsChanged"
        case let .unknown(type): return type
        }
    }
}

public struct EngineFrame: Equatable, Sendable {
    public var v: Int
    public var id: UInt32
    public var message: EngineMessage

    public init(v: Int = WireVersion.current, id: UInt32, _ message: EngineMessage) {
        self.v = v
        self.id = id
        self.message = message
    }
}

extension EngineFrame: Codable {
    enum CodingKeys: String, CodingKey {
        case v, id, re, type, sid, handled, outputs, code, message, versions, focus, reason, retryMs, revision, document, problem
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = try c.decodeIfPresent(Int.self, forKey: .v) ?? 0
        id = try c.decode(UInt32.self, forKey: .id)
        let type = try c.decode(String.self, forKey: .type)
        func re() throws -> UInt32 { try c.decode(UInt32.self, forKey: .re) }
        switch type {
        case "welcome":
            message = .welcome(re: try re(), try Welcome(from: decoder))
        case "result":
            message = .result(re: try re(), handled: try c.decodeIfPresent(Bool.self, forKey: .handled) ?? false,
                              outputs: try c.decodeIfPresent([Output].self, forKey: .outputs) ?? [])
        case "error":
            message = .error(re: try c.decodeIfPresent(UInt32.self, forKey: .re), code: try c.decode(WireErrorCode.self, forKey: .code),
                             message: try c.decodeIfPresent(String.self, forKey: .message) ?? "",
                             versions: try c.decodeIfPresent([Int].self, forKey: .versions))
        case "pong":
            message = .pong(re: try re())
        case "apply":
            message = .apply(sid: try c.decode(UInt32.self, forKey: .sid), focus: try c.decodeIfPresent(UInt32.self, forKey: .focus) ?? 0,
                             outputs: try c.decodeIfPresent([Output].self, forKey: .outputs) ?? [])
        case "bye":
            message = .bye(reason: try c.decodeIfPresent(String.self, forKey: .reason) ?? "",
                           retryMs: try c.decodeIfPresent(Int.self, forKey: .retryMs) ?? 0)
        case "settings":
            message = .settings(re: try re(), SettingsAnswer(
                revision: try c.decodeIfPresent(UInt64.self, forKey: .revision) ?? 0,
                document: try c.decodeIfPresent(SettingsDocument.self, forKey: .document),
                problem: try c.decodeIfPresent(SettingsProblem.self, forKey: .problem),
                message: try c.decodeIfPresent(String.self, forKey: .message)))
        case "settingsChanged":
            message = .settingsChanged(revision: try c.decodeIfPresent(UInt64.self, forKey: .revision) ?? 0)
        default:
            message = .unknown(type: type)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(v, forKey: .v)
        try c.encode(id, forKey: .id)
        try c.encode(message.type, forKey: .type)
        try c.encodeIfPresent(message.re, forKey: .re)
        switch message {
        case let .welcome(_, welcome):
            try welcome.encode(to: encoder)
        case let .result(_, handled, outputs):
            try c.encodeUnlessDefault(handled, forKey: .handled)
            try c.encodeUnlessDefault(outputs, forKey: .outputs)
        case let .error(_, code, message, versions):
            try c.encode(code, forKey: .code)
            try c.encode(message, forKey: .message)
            try c.encodeIfPresent(versions, forKey: .versions)
        case .pong:
            break
        case let .apply(sid, focus, outputs):
            try c.encode(sid, forKey: .sid)
            try c.encode(focus, forKey: .focus)
            try c.encode(outputs, forKey: .outputs)
        case let .bye(reason, retryMs):
            try c.encode(reason, forKey: .reason)
            try c.encodeUnlessDefault(retryMs, forKey: .retryMs)
        case let .settings(_, answer):
            try c.encode(answer.revision, forKey: .revision)
            try c.encodeIfPresent(answer.document, forKey: .document)
            try c.encodeIfPresent(answer.problem, forKey: .problem)
            try c.encodeIfPresent(answer.message, forKey: .message)
        case let .settingsChanged(revision):
            try c.encode(revision, forKey: .revision)
        case .unknown:
            break
        }
    }
}

public struct SettingsAnswer: Equatable, Sendable {
    public var revision: UInt64
    public var document: SettingsDocument?
    public var problem: SettingsProblem?
    public var message: String?

    public init(revision: UInt64, document: SettingsDocument? = nil, problem: SettingsProblem? = nil, message: String? = nil) {
        self.revision = revision
        self.document = document
        self.problem = problem
        self.message = message
    }
}

public enum WireJSON {
    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try OutsideJSON.decode(type, from: data)
    }
}

extension KeyedEncodingContainer {
    mutating func encodeUnlessDefault(_ value: Bool, forKey key: Key) throws {
        if value { try encode(value, forKey: key) }
    }

    mutating func encodeUnlessDefault(_ value: Int, forKey key: Key) throws {
        if value != 0 { try encode(value, forKey: key) }
    }

    mutating func encodeUnlessDefault(_ value: String, forKey key: Key) throws {
        if !value.isEmpty { try encode(value, forKey: key) }
    }

    mutating func encodeUnlessDefault<T: Encodable>(_ value: [T], forKey key: Key) throws {
        if !value.isEmpty { try encode(value, forKey: key) }
    }
}

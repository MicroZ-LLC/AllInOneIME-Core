import AllInOneIMECore

public enum ClientMessage: Equatable, Sendable {
    case hello(Hello)
    case open(sid: UInt32, field: WireField)
    case focus(sid: UInt32, focus: UInt32, field: WireField?)
    case blur(sid: UInt32, reason: String = "", ctx: WireContext? = nil)
    case close(sid: UInt32)
    case keyDown(KeyFrame)
    case keyUp(KeyFrame)
    case endComposition(sid: UInt32, reason: String)
    case secureField
    case ping
    case caret(sid: UInt32, rect: [Int], hwnd: UInt64?, exact: Bool, font: String? = nil)
    case applied(re: UInt32, ok: Bool, reason: String?, ctx: WireContext?)
    case settingsGet
    case settingsSet(field: String, value: AIConfig.JSONValue, revision: UInt64? = nil, shown: AIConfig.JSONValue? = nil)
    case settingsAction(SettingsAction)
    case panelGet
    case panelAction(PanelAction)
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
        case .secureField: return "secureField"
        case .ping: return "ping"
        case .caret: return "caret"
        case .applied: return "applied"
        case .settingsGet: return "settingsGet"
        case .settingsSet: return "settingsSet"
        case .settingsAction: return "settingsAction"
        case .panelGet: return "panelGet"
        case .panelAction: return "panelAction"
        case let .unknown(type): return type
        }
    }

    public var sid: UInt32? {
        switch self {
        case let .open(sid, _), let .focus(sid, _, _), let .blur(sid, _, _), let .close(sid), let .endComposition(sid, _),
            let .caret(sid, _, _, _, _):
            return sid
        case let .keyDown(frame), let .keyUp(frame):
            return frame.sid
        case .hello, .secureField, .ping, .applied, .settingsGet, .settingsSet, .settingsAction, .panelGet, .panelAction, .unknown:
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
        case .hello, .keyDown, .keyUp, .blur, .endComposition, .ping, .settingsGet, .settingsSet, .settingsAction, .panelGet, .panelAction:
            return true
        case .open, .focus, .close, .secureField, .caret, .applied, .unknown: return false
        }
    }

    var reason: String? {
        switch self {
        case let .endComposition(_, reason), let .blur(_, reason, _): reason.isEmpty ? nil : reason
        case let .applied(_, _, reason, _): reason
        default: nil
        }
    }

    var ctx: WireContext? {
        switch self {
        case let .keyDown(frame), let .keyUp(frame): frame.ctx
        case let .blur(_, _, ctx), let .applied(_, _, _, ctx): ctx
        default: nil
        }
    }
}

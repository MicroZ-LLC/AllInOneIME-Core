import Foundation

public enum SettingsPlatform: String, Codable, CaseIterable, Sendable {
    case mac
    case windows
}

public struct SettingsDocument: Codable, Equatable, Sendable {
    public var language: String
    public var platform: SettingsPlatform
    public var loadError: String?
    public var saveError: String?
    public var sections: [Section]
    public var strings: [String: String]?

    public init(
        language: String, platform: SettingsPlatform, loadError: String? = nil, saveError: String? = nil,
        sections: [Section], strings: [String: String]? = nil
    ) {
        self.language = language
        self.platform = platform
        self.loadError = loadError
        self.saveError = saveError
        self.sections = sections
        self.strings = strings
    }

    public func field(_ id: String) -> Field? {
        for section in sections {
            if let field = Self.field(id, in: section.fields) { return field }
        }
        return nil
    }

    static func field(_ id: String, in fields: [Field]) -> Field? {
        for field in fields {
            if field.id == id { return field }
            for item in field.items ?? [] {
                if let found = Self.field(id, in: item.fields ?? []) { return found }
            }
        }
        return nil
    }

    public struct Section: Codable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var footer: String?
        public var fields: [Field]

        public init(id: String, title: String, footer: String? = nil, fields: [Field]) {
            self.id = id
            self.title = title
            self.footer = footer
            self.fields = fields
        }
    }

    public enum Kind: String, Codable, Sendable {
        case toggle
        case integer
        case number
        case text
        case choice
        case choices
        case words
        case secret
        case items
        case info
        case button
    }

    public struct Field: Codable, Equatable, Sendable {
        public var id: String
        public var kind: Kind
        public var label: String
        public var help: String?
        public var value: AIConfig.JSONValue?
        public var placeholder: String?
        public var choices: [Choice]?
        public var ordered: Bool?
        public var minCount: Int?
        public var maxCount: Int?
        public var min: Double?
        public var max: Double?
        public var step: Double?
        public var optional: Bool?
        public var readOnly: Bool?
        public var platforms: [SettingsPlatform]?
        public var status: String?
        public var isSet: Bool?
        public var actions: [String]?
        public var items: [Item]?
        public var running: Bool?
        public var text: String?
        public var multiline: Bool?
        public var picker: Picker?
        public var textActions: [String]?
        public var schema: [Field]?
        public var when: [String: [AIConfig.JSONValue]]?
        public var records: Bool?

        public init(id: String, kind: Kind, label: String, help: String? = nil, value: AIConfig.JSONValue? = nil) {
            self.id = id
            self.kind = kind
            self.label = label
            self.help = help
            self.value = value
        }
    }

    public enum Picker: String, Codable, Sendable {
        case file
        case folder
    }

    public struct Choice: Codable, Equatable, Sendable {
        public var value: AIConfig.JSONValue
        public var label: String
        public var note: String?
        public var disabled: Bool?

        public init(value: AIConfig.JSONValue, label: String, note: String? = nil, disabled: Bool? = nil) {
            self.value = value
            self.label = label
            self.note = note
            self.disabled = disabled
        }

        public init(_ value: String?, _ label: String, note: String? = nil) {
            self.init(value: value.map(AIConfig.JSONValue.string) ?? .null, label: label, note: note)
        }
    }

    public struct Item: Codable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var detail: String?
        public var value: AIConfig.JSONValue?
        public var actions: [String]?
        public var running: Bool?
        public var fields: [Field]?

        public init(
            id: String, title: String, detail: String? = nil, value: AIConfig.JSONValue? = nil, actions: [String]? = nil,
            fields: [Field]? = nil
        ) {
            self.id = id
            self.title = title
            self.detail = detail
            self.value = value
            self.actions = actions
            self.fields = fields
        }
    }
}

public struct SettingsProblem: Error, Codable, Equatable, Sendable {
    public enum Code: String, Codable, Sendable {
        case unknownField
        case badValue
        case notChangeable
        case configBroken
        case failed
        case cancelled
        case confirm
        case stale
    }

    public var code: Code
    public var field: String?
    public var message: String

    public init(_ code: Code, field: String?, message: String) {
        self.code = code
        self.field = field
        self.message = message
    }
}

public struct SettingsAction: Equatable, Sendable {
    public var field: String
    public var name: String
    public var item: String?
    public var value: AIConfig.JSONValue?
    public var key: String?

    public init(field: String, name: String, item: String? = nil, value: AIConfig.JSONValue? = nil, key: String? = nil) {
        self.field = field
        self.name = name
        self.item = item
        self.value = value
        self.key = key
    }

    public static let setKey = "setKey"
    public static let removeKey = "removeKey"
    public static let test = "test"
    public static let browse = "browse"
    public static let install = "install"
    public static let check = "check"
    public static let update = "update"
    public static let remove = "remove"
    public static let save = "save"
    public static let delete = "delete"
    public static let add = "add"
    public static let reload = "reload"
    public static let retry = "retry"
    public static let removePack = "removePack"
    public static let open = "open"
    public static let new = "new"
    public static let openInTerminal = "openInTerminal"
    public static let restore = "restore"
    public static let hide = "hide"
    public static let show = "show"
    public static let cancel = "cancel"
    public static let typeExample = "start.type"
    public static let sendReport = "report.send"
    public static let postReport = "report.post"
    public static let copyReport = "report.copy"
}

public struct SettingsActionOutcome: Equatable, Sendable {
    public var message: String?

    public init(message: String? = nil) { self.message = message }
}

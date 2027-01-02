import AllInOneIMECore
import Foundation

extension ClientFrame {
    static func settingsMessage(_ type: String, _ c: KeyedDecodingContainer<CodingKeys>) throws -> ClientMessage? {
        switch type {
        case "settingsGet":
            return .settingsGet
        case "settingsSet":
            guard c.contains(.value) else {
                throw DecodingError.keyNotFound(CodingKeys.value, .init(codingPath: c.codingPath, debugDescription: "no value"))
            }
            let value = try c.decodeNil(forKey: .value) ? AIConfig.JSONValue.null : try c.decode(AIConfig.JSONValue.self, forKey: .value)
            return .settingsSet(
                field: try c.decode(String.self, forKey: .field), value: value,
                revision: try c.decodeIfPresent(UInt64.self, forKey: .revision),
                shown: try c.decodeIfPresent(AIConfig.JSONValue.self, forKey: .shown))
        case "settingsAction":
            return .settingsAction(
                SettingsAction(
                    field: try c.decode(String.self, forKey: .field), name: try c.decode(String.self, forKey: .action),
                    item: try c.decodeIfPresent(String.self, forKey: .item),
                    value: try c.decodeIfPresent(AIConfig.JSONValue.self, forKey: .value),
                    key: try c.decodeIfPresent(String.self, forKey: .key)))
        case "panelGet":
            return .panelGet
        case "panelAction":
            return .panelAction(
                PanelAction(
                    try c.decode(String.self, forKey: .action), item: try c.decodeIfPresent(String.self, forKey: .item),
                    value: try c.decodeIfPresent(AIConfig.JSONValue.self, forKey: .value)))
        default:
            return nil
        }
    }
}

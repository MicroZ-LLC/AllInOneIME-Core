import Foundation

extension CustomCommand {
    struct Entry: Decodable {
        var command: CustomCommand?
        var unread: AIConfig.JSONValue?
        var refused: Refused?

        init(from decoder: Decoder) throws {
            do {
                command = try CustomCommand(from: decoder)
            } catch {
                guard let json = try? AIConfig.JSONValue(from: decoder) else { throw error }
                if Self.name(json) != nil { unread = json } else { refused = Refused(json) }
            }
        }

        static func name(_ json: AIConfig.JSONValue) -> String? {
            guard case let .object(fields) = json, case let .string(type)? = fields["type"], CommandType(rawValue: type) == nil,
                case let .string(name)? = fields["name"]
            else { return nil }
            return name
        }
    }
}

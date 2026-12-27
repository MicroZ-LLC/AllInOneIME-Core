import Foundation

extension AIConfig {
    public struct AWSProfile: Equatable, Sendable {
        public var name: String
        public var region: String?

        public init(name: String, region: String? = nil) {
            self.name = name
            self.region = region
        }
    }

    public static func awsProfiles(environment: [String: String] = AWSCredentialContext.live.environment()) -> [AWSProfile] {
        let files = AWSFileLocations(environment: environment)
        return awsProfiles(
            config: try? String(contentsOf: files.config, encoding: .utf8),
            credentials: try? String(contentsOf: files.credentials, encoding: .utf8))
    }

    public static func awsProfiles(config: String?, credentials: String?) -> [AWSProfile] {
        var regions: [String: String?] = [:]
        var order: [String] = []
        func read(_ text: String?, isConfig: Bool) {
            guard let text else { return }
            var section: String?
            for raw in text.split(whereSeparator: \.isNewline) {
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("[") && line.hasSuffix("]") {
                    var name = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                    if isConfig {
                        if name.hasPrefix("profile ") {
                            name = String(name.dropFirst("profile ".count)).trimmingCharacters(in: .whitespaces)
                        } else if name != "default" {
                            section = nil
                            continue
                        }
                    }
                    section = name.isEmpty ? nil : name
                    if let section, regions[section] == nil {
                        regions[section] = .some(nil)
                        order.append(section)
                    }
                    continue
                }
                guard let section, raw.first?.isWhitespace != true, !line.hasPrefix("#"), !line.hasPrefix(";"),
                    let equals = line.firstIndex(of: "=")
                else { continue }
                guard line[..<equals].trimmingCharacters(in: .whitespaces).lowercased() == "region" else { continue }
                let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
                if !value.isEmpty, isConfig || (regions[section] ?? nil) == nil { regions[section] = .some(value) }
            }
        }
        read(credentials, isConfig: false)
        read(config, isConfig: true)
        let names = order.sorted { a, b in a == "default" ? b != "default" : b == "default" ? false : a < b }
        return names.map { AWSProfile(name: $0, region: regions[$0] ?? nil) }
    }

    public static func namesAWSAccount(_ modelId: String) -> Bool {
        modelId.lowercased().hasPrefix("arn:") || modelId.range(of: #"(?<![0-9])[0-9]{12}(?![0-9])"#, options: .regularExpression) != nil
    }

    public struct AWSAccounts: Equatable, Sendable {
        public private(set) var ids: [String] = []

        public init(_ names: [String]) {
            for name in names {
                for id in Self.ids(in: name) where !ids.contains(id) { ids.append(id) }
            }
        }

        public func hiding(_ name: String) -> String {
            var shown = ""
            for (run, isID) in Self.runs(name) {
                shown += isID ? ids.firstIndex(of: run).map { "[account \($0 + 1)]" } ?? run : run
            }
            return shown
        }

        public func restoring(_ text: String) -> String {
            ids.enumerated().reduce(text) { $0.replacingOccurrences(of: "[account \($1.offset + 1)]", with: $1.element) }
        }

        static func ids(in name: String) -> [String] { runs(name).filter(\.isID).map(\.text) }

        private static func runs(_ name: String) -> [(text: String, isID: Bool)] {
            var runs: [(text: String, isID: Bool)] = []
            var current = "", digits = false
            func flush() {
                if !current.isEmpty { runs.append((current, digits && current.count == 12)) }
                current = ""
            }
            for character in name {
                let digit = character.isASCII && character.isNumber
                if digit != digits { flush() }
                digits = digit
                current.append(character)
            }
            flush()
            return runs
        }
    }

    public static func mentionsAWS(_ text: String) -> Bool {
        let words = AIConfigFit.Words(text)
        return ["aws", "bedrock", "amazon", "profile", "亚马逊", "亞馬遜", "アマゾン", "아마존"].contains(where: words.contains)
    }
}

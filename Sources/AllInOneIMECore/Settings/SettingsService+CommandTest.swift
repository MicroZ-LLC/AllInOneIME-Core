import Foundation

extension SettingsService {
    private struct CommandTest {
        var sample = ""
        var confirmed = false
        var definition: AIConfig.JSONValue?

        init?(_ value: AIConfig.JSONValue?) {
            switch value {
            case nil: break
            case let .string(text)?: sample = text
            case let .object(keys)? where keys["sample"].map { $0.string != nil } ?? true:
                (sample, confirmed, definition) = (keys["sample"]?.string ?? "", keys["confirmed"]?.bool == true, keys["definition"])
            default: return nil
            }
        }
    }

    func definition(_ value: AIConfig.JSONValue?, _ field: String) -> Result<CustomCommand, SettingsProblem> {
        var definition = value
        if case var .object(keys)? = definition, case let .string(line)? = keys["argv"] {
            guard let argv = CustomCommand.arguments(fromCommandLine: line, rules: .init(platform)) else {
                return .failure(SettingsProblem(.badValue, field: field, message: UIText.describe(.unbalancedQuote)))
            }
            keys["argv"] = argv.isEmpty ? nil : .array(argv.map(AIConfig.JSONValue.string))
            definition = .object(keys)
        }
        guard let definition, let data = try? JSONEncoder().encode(definition),
            let command = try? JSONDecoder().decode(CustomCommand.self, from: data)
        else {
            return .failure(Self.problem(.badValue, field))
        }
        return .success(command)
    }

    private func command(toTest action: SettingsAction, _ test: CommandTest, config: Config) -> Result<CustomCommand, SettingsProblem> {
        if let unsaved = test.definition { return definition(unsaved, action.field) }
        let saved = config.customCommands.first { $0.name.lowercased() == action.item?.lowercased() }
        return saved.map { .success($0) } ?? .failure(Self.problem(.badValue, action.field))
    }

    func commandTest(_ action: SettingsAction, config: Config) async -> Result<SettingsActionOutcome, SettingsProblem> {
        guard !Task.isCancelled else { return .failure(Self.cancelled(action.field)) }
        guard let test = CommandTest(action.value) else { return .failure(Self.problem(.badValue, action.field)) }
        let command: CustomCommand
        switch self.command(toTest: action, test, config: config) {
        case let .success(found) where CommandTrial.offered(found.type): command = found
        case .success: return .failure(Self.problem(.badValue, action.field))
        case let .failure(problem): return .failure(problem)
        }
        if CommandTrial.asks(command.type), !test.confirmed {
            return .failure(SettingsProblem(.confirm, field: action.field, message: CommandTrial.confirmation(config)))
        }
        let ask = commandTestAI ?? { command, sample in try await CommandTrial.ask(command, sample: sample, config: config) }
        let status: SettingsStore.TestStatus
        do {
            status = .passed(try await CommandTrial.run(command, sample: test.sample, ask: ask))
        } catch {
            status = .failed(UIText.describe(error))
        }
        guard keeps(status, of: command, test.definition == nil, action.field) else { return .failure(Self.cancelled(action.field)) }
        return Self.answer(status, action.field)
    }

    private func keeps(_ status: SettingsStore.TestStatus, of command: CustomCommand, _ isSaved: Bool, _ field: String) -> Bool {
        guard !Task.isCancelled, isSaved else { return !Task.isCancelled }
        return locked { () -> Bool in
            guard store.config.customCommands.first(where: { $0.name.lowercased() == command.name.lowercased() }) == command else {
                return false
            }
            tests[SettingsSchema.testKey(field, item: command.name)] = status
            return true
        }
    }
}

import Foundation

extension Autocomplete {
    public struct Words: Sendable {
        let words: InterfaceWords

        public init(language: String) { words = InterfaceWords(language: language) }

        public func model(_ config: Config, onDeviceAvailable: @autoclosure () -> Bool = true) -> String {
            guard case let .cloud(provider) = route(config) else {
                return words.tr("本机 Apple Intelligence", "Apple Intelligence on this Mac") + (onDeviceAvailable() ? "" : words.tr("，不可用", ", not available"))
            }
            let model = (provider == .bedrock ? config.modelId : config.settings(for: provider).model ?? "")
                .trimmingCharacters(in: .whitespaces)
            return model.isEmpty ? provider.displayName : provider.displayName + " · " + model
        }

        public func destination(_ config: Config) -> String? {
            switch route(config) {
            case .cloud:
                let name = model(config)
                return config.redaction.enabled
                    ? words.tr("每次停顿会把光标所在行和它前面同一语言的最多 200 字（和光标后 200 字）发给 \(name)，先去掉隐藏词",
                               "Each pause sends the caret's line and up to 200 characters before it in the same language (and 200 after) to \(name), hidden words removed")
                    : words.tr("每次停顿会把光标所在行和它前面同一语言的最多 200 字（和光标后 200 字）发给 \(name)",
                               "Each pause sends the caret's line and up to 200 characters before it in the same language (and 200 after) to \(name)")
            case .onDevice:
                guard config.provider == .hosted else { return nil }
                return words.tr("用的是 Apple Intelligence；设置自己的 AI 服务，灰字来得更快",
                                "Uses Apple Intelligence; set your own AI provider for faster suggestions")
            }
        }
    }
}

extension Autocomplete.Words {
    public func destinationLines(_ config: Config) -> [String] {
        destination(config).map { [$0] } ?? []
    }
}

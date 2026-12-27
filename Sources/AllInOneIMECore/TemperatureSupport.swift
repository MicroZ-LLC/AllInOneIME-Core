import Foundation

public final class TemperatureSupport: Sendable {
    public static let shared = TemperatureSupport(file: CorePaths.cacheDir.appendingPathComponent("unsupported-temperature.json"))

    let file: URL?
    private let refused = Locked<Set<String>?>(initialState: nil)

    public init(file: URL?) {
        self.file = file
    }

    func omits(_ provider: Provider, model: String) -> Bool {
        refused.withLock { refused in
            let known = refused ?? Self.read(file)
            refused = known
            return known.contains(Self.key(provider, model))
        }
    }

    func remember(_ provider: Provider, model: String) {
        refused.withLock { refused in
            var known = refused ?? Self.read(file)
            guard known.insert(Self.key(provider, model)).inserted else { return }
            known.formUnion(Self.read(file))
            refused = known
            let encoder = JSONEncoder()
            encoder.outputFormatting = .withoutEscapingSlashes
            guard let file, let data = try? encoder.encode(known.sorted()) else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }

    public var models: [String] {
        refused.withLock { refused in
            let known = (refused ?? []).union(Self.read(file))
            refused = known
            return known.sorted()
        }
    }

    public func forget() {
        refused.withLock { refused in
            refused = []
            if let file { try? FileManager.default.removeItem(at: file) }
        }
    }

    public func forget(_ provider: Provider, model: String) {
        refused.withLock { refused in
            var known = (refused ?? []).union(Self.read(file))
            guard known.remove(Self.key(provider, model)) != nil else { return }
            refused = known
            guard let file else { return }
            let encoder = JSONEncoder()
            encoder.outputFormatting = .withoutEscapingSlashes
            if known.isEmpty {
                try? FileManager.default.removeItem(at: file)
            } else if let data = try? encoder.encode(known.sorted()) {
                try? data.write(to: file, options: .atomic)
            }
        }
    }

    private static func key(_ provider: Provider, _ model: String) -> String { provider.rawValue + ":" + model }

    private static func read(_ file: URL?) -> Set<String> {
        guard let file, let data = try? Data(contentsOf: file), let names = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return Set(names)
    }

    func adapting(
        _ provider: Provider, model: String, key: String? = nil,
        _ send: @escaping @Sendable (_ withoutTemperature: Bool) -> AsyncThrowingStream<BedrockStreamEvent, Error>
    )
        -> AsyncThrowingStream<BedrockStreamEvent, Error>
    {
        if omits(provider, model: model) { return send(true) }
        return AsyncThrowingStream { continuation in
            let task = Task {
                var without = false
                while true {
                    var answered = false
                    do {
                        for try await event in send(without) {
                            if without, !answered { self.remember(provider, model: model) }
                            answered = true
                            continuation.yield(event)
                        }
                        if without, !answered { self.remember(provider, model: model) }
                        continuation.finish()
                        return
                    } catch {
                        guard !without, !answered, !Task.isCancelled, Self.refuses(error, key: key) else {
                            continuation.finish(throwing: error)
                            return
                        }
                        without = true
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func refuses(_ error: Error, key: String? = nil) -> Bool {
        let status: Int?, type: String?, message: String
        if case let .http(code, kind, text)? = error as? BedrockError {
            (status, type, message) = (code, kind, text)
        } else if case let .stream(kind, text)? = error as? BedrockError {
            (status, type, message) = (nil, kind, text)
        } else if case let .http(_, code, kind, text)? = error as? ProviderError {
            (status, type, message) = (code, kind, text)
        } else if case let .stream(_, kind, text)? = error as? ProviderError {
            (status, type, message) = (nil, kind, text)
        } else {
            return false
        }
        guard names(in: message, outside: key) else { return false }
        if let status { return status == 400 || status == 422 }
        let kind = (type ?? "").lowercased()
        return ["validation", "invalid", "bad_request", "badrequest"].contains(where: kind.contains)
    }

    private static func names(in message: String, outside key: String?) -> Bool {
        var echoes: [Range<String.Index>] = []
        if let key, !key.isEmpty {
            var from = message.startIndex
            while let echo = message.range(of: key, range: from..<message.endIndex) {
                echoes.append(echo)
                from = message.index(after: echo.lowerBound)
            }
        }
        let words = message.split { !($0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_")) }.compactMap {
            (word: Substring) -> Substring? in
            guard let start = word.firstIndex(where: { $0 != "_" }), let last = word.lastIndex(where: { $0 != "_" }) else { return nil }
            return word[start...last]
        }
        let named: [Range<String.Index>] = words.indices.compactMap { index in
            let word = words[index], lower = word.lowercased()
            if ["temperature", "top_p", "topp"].contains(lower) { return word.startIndex..<word.endIndex }
            guard lower == "top", index + 1 < words.count, case let next = words[index + 1], next.lowercased() == "p",
                message[word.endIndex...].hasPrefix("-"), message.index(after: word.endIndex) == next.startIndex
            else { return nil }
            return word.startIndex..<next.endIndex
        }
        return named.contains { name in
            !echoes.contains { echo in
                echo.contains(name.lowerBound) && name.upperBound <= echo.upperBound
                    && message[echo].count > message[name].count
            }
        }
    }
}

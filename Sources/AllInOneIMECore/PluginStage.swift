import Foundation

public struct PluginStage: Equatable, Sendable {
    public enum Mode: Equatable, Sendable { case demo, trial, linkPreview }
    public enum Effect: Equatable, Sendable { case none, cancel, runAfter(TimeInterval, String, ticket: Int), run(String, ticket: Int) }
    public struct Failure: Error, Equatable, Sendable {
        public var message: String
        public init(message: String) { self.message = message }
    }

    static let debounce: TimeInterval = 0.2

    public private(set) var item: PluginShelf.Item
    public private(set) var mode: Mode
    public private(set) var typed = ""
    public private(set) var result: String?
    public private(set) var error: String?
    public private(set) var running = false
    private var ticket = 0

    public init(_ item: PluginShelf.Item) {
        self.item = item
        mode = Self.mode(of: item)
    }

    public mutating func choose(_ item: PluginShelf.Item) -> Effect {
        let same = item.id == self.item.id && item.version == self.item.version && Self.mode(of: item) == mode
        self.item = item
        if same { return .none }
        mode = Self.mode(of: item)
        typed = ""
        return discard()
    }

    public mutating func type(_ text: String) -> Effect {
        guard mode != .demo, text != typed else { return .none }
        typed = text
        let stopped = discard()
        guard mode == .trial, item.type == .script, item.hosts.isEmpty, !isBlank else { return stopped }
        running = true
        return .runAfter(Self.debounce, typed, ticket: ticket)
    }

    public mutating func submit() -> Effect {
        guard mode == .trial, !isBlank else { return .none }
        _ = discard()
        running = true
        return .run(typed, ticket: ticket)
    }

    public mutating func finished(ticket: Int, _ outcome: Result<String, Failure>) {
        guard running, ticket == self.ticket else { return }
        running = false
        switch outcome {
        case let .success(text): result = text
        case let .failure(failure): error = failure.message
        }
    }

    private var isBlank: Bool { typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private mutating func discard() -> Effect {
        let wasRunning = running
        ticket += 1
        running = false
        result = nil
        error = nil
        return wasRunning ? .cancel : .none
    }

    private static func mode(of item: PluginShelf.Item) -> Mode {
        switch item.state {
        case .available, .unsupported: return .demo
        case .installed, .update, .local: return item.type == .link ? .linkPreview : .trial
        }
    }
}

extension PluginStage {
    private static let secondsPerCharacter = 0.08
    private static let secondsBeforeResult = 0.4
    private static let secondsShown = 2.0

    public static func demoFrame(_ samples: [PluginSample], at seconds: TimeInterval,
                                 reduceMotion: Bool) -> (sample: Int, typed: String, result: String?) {
        guard let first = samples.first else { return (0, "", nil) }
        if reduceMotion { return (0, first.typed, first.result) }
        let typing = samples.map { Double($0.typed.count) * secondsPerCharacter }
        let lengths = typing.map { $0 + secondsBeforeResult + secondsShown }
        var left = max(0, seconds).truncatingRemainder(dividingBy: lengths.reduce(0, +))
        var index = 0
        while index < samples.count - 1, left >= lengths[index] {
            left -= lengths[index]
            index += 1
        }
        let sample = samples[index]
        if left < typing[index] { return (index, String(sample.typed.prefix(Int(left / secondsPerCharacter))), nil) }
        return (index, sample.typed, left < typing[index] + secondsBeforeResult ? nil : sample.result)
    }
}

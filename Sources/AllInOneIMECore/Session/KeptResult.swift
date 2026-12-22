import Foundation

public struct FieldTicket: Equatable, Sendable {
    public var element: Int?
    public var caret: Range<Int>?

    public init(element: Int? = nil, caret: Range<Int>? = nil) {
        self.element = element
        self.caret = caret
    }

    public func isSameField(as asked: FieldTicket, sameSession: Bool) -> Bool { false }
}

public struct KeptResult: Equatable, Sendable {
    public struct Summary: Equatable, Sendable {
        public var command: Command
        public var count: Int
        public var isAnswer: Bool

        public init(command: Command, count: Int, isAnswer: Bool = false) {
            self.command = command
            self.count = count
            self.isAnswer = isAnswer
        }
    }

    public let summary: Summary
}

public final class KeptResultStore: @unchecked Sendable {
    public static let life: TimeInterval = 600

    public init(schedule: @escaping (TimeInterval, @escaping @Sendable () -> Void) -> Void = KeptResultStore.onMain) {}

    public static func onMain(_ delay: TimeInterval, _ work: @escaping @Sendable () -> Void) {}

    public var isEmpty: Bool { true }

    public func clear() {}
}

import Foundation

public struct RecentProblems: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case hang, exception, crash
    }

    public struct Problem: Equatable, Sendable {
        public var kind: Kind
        public var name: String?
        public var time: Date
        public var frames: [String]

        public init(kind: Kind, name: String? = nil, time: Date, frames: [String]) {
            self.kind = kind
            self.name = name
            self.time = time
            self.frames = frames
        }
    }

    public static let window: TimeInterval = 24 * 60 * 60
    public static let limit = 50, listed = 5, framesKept = 3
    public static let ownImages: Set<String> = ["AllInOneIME", "AllInOneIMECore", "AllInOneIMEMac", "AllInOneIMEText",
                                                "AllInOneIMEWire", "AllInOneIMERime"]

    public static let shared = Locked(initialState: RecentProblems())

    public private(set) var problems: [Problem] = []

    public init() {}

    public mutating func record(_ kind: Kind, name: String? = nil, stack: [String], at time: Date) {
        let name = name.flatMap { Self.isIdentifier($0, limit: 80) ? $0 : nil }
        problems.append(Problem(kind: kind, name: name, time: time, frames: Self.ownFrames(stack)))
        if problems.count > Self.limit { problems.removeFirst(problems.count - Self.limit) }
    }

    public func lines(now: Date) -> [String] {
        let recent = problems.filter { now.timeIntervalSince($0.time) <= Self.window && $0.time <= now.addingTimeInterval(60) }
        guard !recent.isEmpty else { return [] }
        let counts = [Kind.hang, .exception, .crash].compactMap { kind -> String? in
            let count = recent.filter { $0.kind == kind }.count
            return count == 0 ? nil : "\(count) \(kind.rawValue)\(count == 1 ? "" : kind == .crash ? "es" : "s")"
        }
        var lines = ["Recent problems (24 h): " + counts.joined(separator: ", ")]
        for problem in recent.suffix(Self.listed).reversed() {
            let kind = problem.kind.rawValue + (problem.name.map { " " + $0 } ?? "")
            let frames = problem.frames.isEmpty ? "" : ": " + problem.frames.joined(separator: " ← ")
            lines.append("\(kind) \(Self.ago(now.timeIntervalSince(problem.time)))\(frames)")
        }
        return lines
    }

    static func ago(_ seconds: TimeInterval) -> String {
        let seconds = max(0, seconds)
        if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
        return String(format: "%.1f h ago", seconds / 3600)
    }

    public static func ownFrames(_ stack: [String], images: Set<String> = ownImages, limit: Int = framesKept) -> [String] {
        var kept: [String] = []
        for frame in stack where kept.count < limit {
            guard let symbol = ownSymbol(frame, images: images), kept.last != symbol else { continue }
            kept.append(symbol)
        }
        return kept
    }

    static func ownSymbol(_ frame: String, images: Set<String>) -> String? {
        var parts = frame.split(whereSeparator: \.isWhitespace).map(String.init)
        if let first = parts.first, first.allSatisfy(\.isNumber) { parts.removeFirst() }
        guard parts.count >= 2, images.contains(parts[0]) else { return nil }
        parts.removeFirst()
        if parts.first?.hasPrefix("0x") == true { parts.removeFirst() }
        guard let symbol = parts.first, !symbol.hasPrefix("0x"), isIdentifier(symbol, limit: 300) else { return nil }
        return symbol
    }

    static func isIdentifier(_ text: String, limit: Int) -> Bool {
        !text.isEmpty && text.count <= limit && text.unicodeScalars.allSatisfy {
            $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "_$.:".unicodeScalars.contains($0))
        }
    }
}

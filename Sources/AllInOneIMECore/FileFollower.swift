import Foundation

public final class FileFollower<Value: Sendable>: Sendable {
    private struct Taken {
        let url: URL, date: Date?, value: Value, id: Int
    }

    private struct State {
        var current: (url: URL, date: Date?, value: Value)?
        var taken: Taken?
        var takes = 0
        var following: URL?
        var lastLook = Date.distantPast
        var looking = false

        mutating func follow(_ url: URL) {
            if following != url { (following, lastLook) = (url, .distantPast) }
        }
    }

    private let interval: TimeInterval
    private let date: @Sendable (URL) -> Date?
    private let read: @Sendable (URL) -> Value
    private let state = Locked(initialState: State())

    public init(
        every interval: TimeInterval, date: @escaping @Sendable (URL) -> Date? = FileFollower.modificationDate,
        read: @escaping @Sendable (URL) -> Value
    ) {
        self.interval = interval
        self.date = date
        self.read = read
    }

    @Sendable public static func modificationDate(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    public func value(_ url: URL) -> Value? {
        let (value, look) = state.withLock { state -> (Value?, Bool) in
            state.follow(url)
            let look = !state.looking && Date().timeIntervalSince(state.lastLook) >= interval
            return (state.current.flatMap { $0.url == url ? $0.value : nil }, look)
        }
        if look { self.look(url) }
        return value
    }

    public func take(_ url: URL, date: Date?, value: Value) {
        let look = state.withLock { state -> Bool in
            state.takes += 1
            state.taken = Taken(url: url, date: date, value: value, id: state.takes)
            state.follow(url)
            return !state.looking
        }
        if look { self.look(url) }
    }

    private func look(_ url: URL) {
        let (known, taken) = state.withLock { state -> ((date: Date?, has: Bool), Taken?) in
            (state.looking, state.lastLook) = (true, Date())
            let known = state.current.flatMap { $0.url == url ? (date: $0.date, has: true) : nil } ?? (nil, false)
            return (known, state.taken.flatMap { $0.url == url ? $0 : nil })
        }
        let (read, dateOf) = (self.read, self.date)
        DispatchQueue.global(qos: .utility).async {
            let date = dateOf(url)
            var found: (date: Date?, value: Value)?
            if let taken, taken.date == date {
                found = (date, taken.value)
            } else if !known.has || known.date != date {
                found = (date, read(url))
            }
            self.state.withLock { state in
                state.looking = false
                if let id = taken?.id, state.taken?.id == id { state.taken = nil }
                if let found { state.current = (url, found.date, found.value) }
                if state.following != url || state.taken != nil { state.lastLook = .distantPast }
            }
        }
    }
}

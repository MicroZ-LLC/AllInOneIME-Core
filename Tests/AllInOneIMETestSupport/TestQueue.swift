import AllInOneIMECore

public final class TestQueue: Sendable {
    private let jobs = Locked<[@Sendable () -> Void]>(initialState: [])

    public init() {}

    public func add(_ job: @escaping @Sendable () -> Void) { jobs.withLock { $0.append(job) } }

    public func drain() {
        while let job = jobs.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) { job() }
    }
}

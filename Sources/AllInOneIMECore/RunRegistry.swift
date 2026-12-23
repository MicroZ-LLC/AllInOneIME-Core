final class RunRegistry: @unchecked Sendable {
    private let runs = Locked(initialState: [ObjectIdentifier: [String]]())

    func add(_ run: AnyObject, argv: [String]) {
        runs.withLock { $0[ObjectIdentifier(run)] = argv }
    }

    func remove(_ run: AnyObject) {
        runs.withLock { $0[ObjectIdentifier(run)] = nil }
    }

    func count(argvContaining token: String) -> Int {
        runs.withLock { $0.values.filter { $0.contains { $0.contains(token) } }.count }
    }
}

enum WireThread: Hashable, Sendable {
    case unknown
    case connection(ConnectionID)
    case system(UInt32)
}

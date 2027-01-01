import AllInOneIMECore
import Foundation

public struct WireEnvironment: Sendable {
    public var host: WireHost
    public var clock: WireClock
    public var makeQueue: @Sendable (_ label: String) -> WireQueue
    public var makeComposer: @Sendable (_ field: WireField, _ peer: WirePeer) -> Composer
    public var keepsComposers: Bool
    public var log: @Sendable (String) -> Void
    let drafts = DraftKeeper()

    public init(
        host: WireHost, clock: WireClock = SystemClock(),
        makeQueue: @escaping @Sendable (String) -> WireQueue = { DispatchWireQueue(label: $0) },
        makeComposer: @escaping @Sendable (WireField, WirePeer) -> Composer = WireEnvironment.latinComposer,
        keepsComposers: Bool = true,
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.host = host
        self.clock = clock
        self.makeQueue = makeQueue
        self.makeComposer = makeComposer
        self.keepsComposers = keepsComposers
        self.log = log
    }

    public static let latinComposer: @Sendable (WireField, WirePeer) -> Composer = { _, _ in
        let composer = Composer(engine: LatinEngine())
        composer.setInputMode(.english)
        return composer
    }
}

import Foundation

extension Composer {
    public var lastResult: () -> KeptResult.Summary? {
        get { { nil } }
        set {}
    }

    public var showsReopenedResult: Bool { false }
}

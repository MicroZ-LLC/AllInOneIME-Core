import Foundation

public enum WindowsAppNames {
    private static let lookup = Locked<(@Sendable (String) -> String?)?>(initialState: nil)

    public static func use(_ name: (@Sendable (String) -> String?)?) { lookup.withLock { $0 = name } }

    static func name(of app: String) -> String? {
        let name = lookup.withLock { $0 }?(app)
        return name?.isEmpty == false ? name : nil
    }
}

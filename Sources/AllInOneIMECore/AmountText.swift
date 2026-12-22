import Foundation

public enum AmountText {
    public static func cents(_ text: String) -> Int64? { nil }

    public static func capitals(_ cents: Int64, traditional: Bool = false) -> String { "" }

    public static func grouped(_ cents: Int64) -> String { "" }
}

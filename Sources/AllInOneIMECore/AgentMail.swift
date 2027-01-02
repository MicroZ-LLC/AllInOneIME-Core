import Foundation

public struct AgentMailText: Equatable, Sendable {
    private let asked: [Unicode.Scalar]

    public init(_ text: String) { asked = Array(text.unicodeScalars) }

    public func added(in now: String) -> String? {
        let text = Array(now.unicodeScalars)
        guard text.count >= asked.count else { return nil }
        let before = zip(asked, text).prefix { $0 == $1 }.count
        let after = zip(asked[before...].reversed(), text.reversed()).prefix { $0 == $1 }.count
        guard before + after == asked.count else { return nil }
        return String(String.UnicodeScalarView(text[before..<(text.count - after)]))
    }

    public func told(_ now: String) -> String? {
        if let added = added(in: now) { return added }
        return AgentField.isEmpty(now) ? nil : now
    }
}

extension AgentPlace {
    static let mailAppsItGoesBackTo: Set<String> = ["com.microsoft.outlook"]

    public static func isMail(_ app: String?) -> Bool { mailAppsItGoesBackTo.contains(app?.lowercased() ?? "") }

    public var isMail: Bool { Self.isMail(app) }

    static let requestInMail = """
        This was asked from the body of an email. Your last message is put into that email as a draft, where the caret was, \
        for the person to read and send themselves; you never send it. What is already in the email, such as a signature or \
        the message replied to, stays there. So make your last message the text to add and nothing else: plain text without \
        Markdown, in the language of the email, with no subject line, no introduction and no remarks about it.
        """
}

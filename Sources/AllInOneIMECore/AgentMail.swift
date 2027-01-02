import Foundation

public struct AgentMailText: Equatable, Sendable {
    private let asked: [Unicode.Scalar]
    private let caret: Range<Int>?

    public init?(_ text: String, selected caret: Range<Int>?) {
        guard caret?.isEmpty != false else { return nil }
        asked = Array(text.unicodeScalars)
        self.caret = caret
    }

    public func told(_ now: String, selected: Range<Int>?) -> String {
        let added = added(in: now)
        guard added?.isEmpty != true || selected != caret else { return "" }
        let changed = added ?? now
        return AgentField.isEmpty(changed) ? Self.noLongerThere : changed
    }

    private static let noLongerThere = String(AgentBoxContent.image)

    func added(in now: String) -> String? {
        let text = Array(now.unicodeScalars)
        guard text.count >= asked.count else { return nil }
        let before = zip(asked, text).prefix { $0 == $1 }.count
        let after = zip(asked[before...].reversed(), text.reversed()).prefix { $0 == $1 }.count
        guard before + after == asked.count else { return nil }
        return String(String.UnicodeScalarView(text[before..<(text.count - after)]))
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
        Markdown, in the language of the email, with no subject line, no introduction and no remarks about it. The email may \
        already have a greeting and a sign-off: write those only when asked for a whole email or a whole reply.
        """
}

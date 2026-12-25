public enum Features {
    public static var voiceInput: Bool { voiceInputInTests ?? voiceInputShipped }

    static let voiceInputShipped = true

    @TaskLocal static var voiceInputInTests: Bool?

    public static var frontContext: Bool { frontContextInTests ?? frontContextShipped }

    static let frontContextShipped = true

    @TaskLocal static var frontContextInTests: Bool?

    public static var sentenceModel: Bool { sentenceModelInTests ?? sentenceModelShipped }

    static let sentenceModelShipped = false

    @TaskLocal static var sentenceModelInTests: Bool?
}

extension UIText {
    public static var pageContextSwitch: String {
        Features.frontContext
            ? tr("@ 读眼前的窗口和 Chrome 的网页", "@ reads the window in front and the Chrome page")
            : tr("@agent 和 @reply 带上 Chrome 里的网页", "@agent and @reply take the Chrome page along")
    }
}

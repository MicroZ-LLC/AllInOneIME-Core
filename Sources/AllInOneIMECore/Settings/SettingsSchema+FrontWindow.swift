import Foundation

extension SettingsSchema {
    mutating func frontWindow(_ fields: inout [Field]) {
        let store = store
        add(
            toggle(
                "agentPageContext", triggered(UIText.pageContextSwitch(on: terms.device)), frontWindowNote,
                config.agentPageContext), to: &fields
        ) { store.config.agentPageContext = Self.bool($0) }
        var name = text(
            "yourName", tr("你的名字", "Your name"),
            tr(
                "读眼前的内容时用来分清哪些消息是你发的，回复和总结才不会弄反。只随带上眼前内容的请求发送；不填就不发。",
                "Tells the AI which messages in the window are yours. Sent only with a request that takes the window; empty sends nothing."),
            value: config.yourName, placeholder: tr("例如：张伟, zhangwei", "e.g. Alex Chen, alexc"))
        name.platforms = [.windows]
        add(name, to: &fields) { store.config.yourName = $0.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    }

    private var frontWindowNote: String? {
        guard platform == .windows, Features.frontContext else { return nil }
        return triggered(
            tr(
                "打 @ 以后，这台电脑会读你打字的那个窗口里看得到的文字（不读密码框）。微信这类读不到文字的聊天软件，会在本机识别它窗口的画面，画面不保存、不发送。只有带上它的请求才把文字发出去。",
                "After @, this PC reads the text you can see in the window you type in (never a password field). A chat app that gives no text, such as WeChat, is read from a picture of its window, on this PC: the picture is neither kept nor sent. The text leaves the PC only with a request that takes it."
            ))
    }
}

extension UIText {
    static func pageContextSwitch(on device: PlatformTerms.Device) -> String {
        device == .mac || !Features.frontContext
            ? pageContextSwitch : tr("@ 读眼前的窗口和网页", "@ reads the window in front and web pages")
    }
}

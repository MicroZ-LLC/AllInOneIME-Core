import AllInOneIMECore

extension RimeSession {
    static let editingKeys: Set<Int32> = [
        RimeKey.backSpace, RimeKey.delete, RimeKey.escape, RimeKey.left, RimeKey.right,
        RimeKey.up, RimeKey.down, RimeKey.home, RimeKey.end, RimeKey.pageUp,
        RimeKey.pageDown, RimeKey.tab, RimeKey.shiftL, RimeKey.shiftR,
    ]
    static let digitKeys: ClosedRange<Int32> = 0x30...0x39
    private static let printableKeys: ClosedRange<Int32> = 0x20...0x7E

    public func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        let handled = process(keyKeepingARepeatedPick(keycode, mask: mask), mask: mask)
        if !handled, mask == 0 {
            switch keycode {
            case Self.digitKeys: typedDigit = true
            case RimeKey.backSpace, RimeKey.returnKey, Self.printableKeys: typedDigit = false
            default: break
            }
        }
        return handled
    }

    public func setAsciiMode(_ on: Bool) {
        typesLetters = on
        guard enter() else { return }
        defer { leave() }
        api.pointee.set_option(id, "ascii_mode", on ? 1 : 0)
    }

    public func forgetTypedDigit() {
        guard typedDigit, enter() else { return }
        defer { leave() }
        typedDigit = false
        _ = api.pointee.process_key(id, RimeKey.returnKey, 0)
    }

    public func type(_ letters: String) {
        repeatedPick.typedOn()
        guard enter() else { return }
        defer { leave() }
        _ = letters.withCString { api.pointee.set_input(id, $0) }
    }
}

import AllInOneIMECore

extension RimeSession {
    static let editingKeys: Set<Int32> = [RimeKey.backSpace, RimeKey.delete, RimeKey.escape, RimeKey.left, RimeKey.right,
                                          RimeKey.up, RimeKey.down, RimeKey.home, RimeKey.end, RimeKey.pageUp,
                                          RimeKey.pageDown, RimeKey.tab, RimeKey.shiftL, RimeKey.shiftR]
    static let modifierKeys: ClosedRange<Int32> = RimeKey.shiftL...0xFFEE
    static let digitKeys: ClosedRange<Int32> = 0x30...0x39

    public func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        let handled = process(keycode, mask: mask)
        if mask & RimeKey.releaseMask == 0, !Self.modifierKeys.contains(keycode) {
            typedDigit = !handled && mask == 0 && Self.digitKeys.contains(keycode)
        }
        return handled
    }

    public func forgetTypedDigit() {
        guard typedDigit, enter() else { return }
        defer { leave() }
        typedDigit = false
        _ = api.pointee.process_key(id, RimeKey.returnKey, 0)
    }
}

extension String {
    var cStringLivingForTheProcess: UnsafePointer<CChar> {
        let bytes = Array(utf8CString)
        let copy = UnsafeMutablePointer<CChar>.allocate(capacity: bytes.count)
        copy.initialize(from: bytes, count: bytes.count)
        return UnsafePointer(copy)
    }
}

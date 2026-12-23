import AllInOneIMECore

extension PinyinScheme {
    var trialKeys: String {
        switch self {
        case .zhuyin: "su3"
        case .wubi: "g"
        case .quick: "a"
        default: "ni"
        }
    }
}

extension RimeService {
    public func types(_ scheme: PinyinScheme) -> Bool? {
        guard let session = makeSession() else { return nil }
        var found = false
        if session.selectSchema(scheme.schema) {
            session.learns = false
            for key in scheme.trialKeys.unicodeScalars { _ = session.processKey(Int32(key.value), mask: 0) }
            found = session.snapshot().candidates.contains { $0.text.containsHan }
        }
        let valid = session.isValid
        handBack(session)
        return found || valid ? found : nil
    }
}

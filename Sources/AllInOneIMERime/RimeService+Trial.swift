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
        session.learns = false
        var found = false
        if session.selectSchema(scheme.schema) {
            for key in scheme.trialKeys.unicodeScalars { _ = session.processKey(Int32(key.value), mask: 0) }
            found = !session.snapshot().candidates.isEmpty
        }
        let valid = session.isValid
        handBack(session)
        return found || valid ? found : nil
    }
}

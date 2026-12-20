import AllInOneIMECore
import Foundation

extension RimeService {
    public func englishDictionary(waitingUpTo timeout: TimeInterval) -> EnglishDictionary? {
        guard let englishLoad else { return nil }
        _ = englishLoad.reading.wait(timeout: .now() + timeout)
        return englishLoad.dictionary
    }
}

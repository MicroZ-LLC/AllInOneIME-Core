import Foundation

extension SessionTasks {
    static let longestWait: Double = 86_400

    static func wait(_ seconds: Double) async {
        let seconds = seconds > 0 ? min(seconds, longestWait) : 0
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

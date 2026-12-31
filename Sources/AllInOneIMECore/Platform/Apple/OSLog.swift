#if canImport(Darwin)
import Foundation
import os

extension CoreLog {
    static func writer(subsystem: String, category: String) -> @Sendable (Level, Message) -> Void {
        let logger = Logger(subsystem: subsystem, category: category)
        return { level, message in
            let type: OSLogType =
                switch level {
                case .debug: .debug
                case .info: .info
                case .notice: .default
                case .error: .error
                }
            let runs = message.runs
            guard runs.count > 1 else { return logger.log(level: type, "\(runs[0], privacy: .public)") }
            guard runs.count > 3 else {
                return logger.log(level: type, "\(runs[0], privacy: .public)\(runs[1], privacy: .private)\(runs[2], privacy: .public)")
            }
            let rest = runs[3...].joined()
            logger.log(
                level: type,
                "\(runs[0], privacy: .public)\(runs[1], privacy: .private)\(runs[2], privacy: .public)\(rest, privacy: .private)")
        }
    }
}
#endif

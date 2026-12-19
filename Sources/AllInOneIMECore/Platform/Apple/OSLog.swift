#if canImport(Darwin)  // not canImport(os): the Linux tests' shim of os (Tests/LinuxShims) would count
import Foundation
import os

extension CoreLog {
    /// `os.Logger`: a message's private parts `privacy: .private`, the rest public. (An `OSLogMessage` is fixed when
    /// compiled: past one private part, all from the second on is one private part.)
    static func writer(subsystem: String, category: String) -> @Sendable (Level, Message) -> Void {
        let logger = Logger(subsystem: subsystem, category: category)
        return { level, message in
            let type: OSLogType = switch level {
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
            logger.log(level: type, "\(runs[0], privacy: .public)\(runs[1], privacy: .private)\(runs[2], privacy: .public)\(rest, privacy: .private)")
        }
    }
}
#endif

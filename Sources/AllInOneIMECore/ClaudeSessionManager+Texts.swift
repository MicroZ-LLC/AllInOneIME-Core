import Foundation

extension ClaudeSessionManager {
    static func texts(_ replies: AsyncThrowingStream<SessionReply, Error>) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var last: String?
                    for try await reply in replies where reply.text != last {
                        last = reply.text
                        continuation.yield(reply.text)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public static func terminalCommand(_ arguments: [String], lock: URL) -> [String] {
        let script = #"lock="$1"; shift; if [ -x /usr/bin/lockf ]; then exec /usr/bin/lockf -k -t 10 "$lock" "$@"; fi; exec "$@""#
        return ["/bin/sh", "-c", script, "sh", lock.path] + arguments
    }
}

import Foundation

extension SessionTasks {
    public func sendReport(_ message: ReportMessage, id: Int, with send: @escaping ReportDelivery.Send) {
        start(nil) { post in
            do {
                try await send(message)
                post(.reportAnswered(sent: true, request: id))
            } catch {
                post(.reportAnswered(sent: false, request: id))
            }
        }
    }
}

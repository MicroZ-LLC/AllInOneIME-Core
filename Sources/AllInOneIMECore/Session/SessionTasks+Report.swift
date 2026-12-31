import Foundation

extension SessionTasks {
    func sendReport(_ report: IssueReport, id: Int, keepingUnsentIn unsent: UnsentReport, with send: @escaping ReportDelivery.Send) {
        start(nil) { post in
            post(.reportAnswered(await ReportDelivery.deliver(report, keepingUnsentIn: unsent, with: send), request: id))
        }
    }
}

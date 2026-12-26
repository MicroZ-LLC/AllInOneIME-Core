import Foundation

extension SessionTasks {
    func sendReport(_ report: IssueReport, id: Int, keepingUnsentIn unsent: UnsentReport, with send: @escaping ReportDelivery.Send) {
        start(nil) { post in
            let outcome = await ReportDelivery.outcome(of: report.message, with: send)
            if outcome == .sent {
                unsent.drop(report)
            } else {
                unsent.keep(report)
            }
            post(.reportAnswered(outcome, request: id))
        }
    }
}

import Foundation
import Testing
import AllInOneIMECore

struct WindowsHostScenarioTests {
    @Test(arguments: HostScenarioFiles.all(), WindowsApp.allCases)
    func scenario(_ file: URL, _ app: WindowsApp) throws {
        let scenario = try HostScenarioFiles.read(file)
        guard let profile = app.profile(in: scenario) else { return }
        let failures = UIText.$scopedInterface.withValue(UIText.ScopedInterface(choice: "en", commandTrigger: "@")) {
            WindowsHostRun(scenario, app: app, profile: profile).run()
        }
        for failure in failures {
            Issue.record(Comment(rawValue: "\(scenario.name) [\(app)]: \(failure.message)"),
                         sourceLocation: HostScenarioRun(file: file, profile: profile).location(line: failure.line))
        }
    }

    @Test func everyScenarioRunsInSomeApp() throws {
        for file in HostScenarioFiles.all() {
            let scenario = try HostScenarioFiles.read(file)
            #expect(WindowsApp.allCases.contains { $0.profile(in: scenario) != nil }, "\(file.lastPathComponent)")
        }
    }
}

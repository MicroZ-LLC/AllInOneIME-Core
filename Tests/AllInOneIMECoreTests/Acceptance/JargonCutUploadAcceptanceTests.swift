import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct JargonCutUploadAcceptanceTests {
    enum Start: String, CaseIterable, Sendable { case newMac, listMadeLater, iCloudsFilesDeleted, laterUpload }
    enum Next: String, CaseIterable, Sendable { case unchanged, changed, undone }

    private func group(_ start: Start) throws -> JargonGroup {
        let group = JargonGroup(["A", "B"])
        switch start {
        case .newMac: break
        case .listMadeLater: for name in ["A", "B", "A"] { try group.sync(name) }
        case .iCloudsFilesDeleted:
            try group.start("one\n", first: "A")
            group.deleteICloudsFiles()
        case .laterUpload: try group.start("one\n", first: "A")
        }
        return group
    }

    struct Plan: Sendable, CustomTestStringConvertible {
        let start: Start, next: Next
        var testDescription: String { "\(start.rawValue), then \(next.rawValue)" }
    }

    static let plans = Start.allCases.flatMap { start in Next.allCases.map { Plan(start: start, next: $0) } }

    @Test(arguments: plans, [JargonCrash.beforeTheListsUpload, .beforeTheEntrysUpload])
    func theNextRunOfTheSameMacFinishesAnUploadCutShort(_ plan: Plan, _ crash: JargonCrash) throws {
        let group = try group(plan.start)
        group.save("one\ntwo\n", on: "A")
        group["A"].runStopped(crash, at: group.next())
        switch plan.next {
        case .unchanged: break
        case .changed: group.save("one\ntwo\nthree\n", on: "A")
        case .undone: group.save("one\n", on: "A")
        }
        let list = group["A"].text.items
        try group.sync("A")
        #expect(JargonCloudFile.allCases.allSatisfy(group.iCloudHas), "iCloud has both files after the next run")
        try group.sync("B")
        #expect(group["B"].text.items == list, "the other Mac gets the list, not \(group["B"].text.items)")
        group.add("b", on: "B")
        try group.settle()
        try group.expectAgreed(on: list + ["b"])
    }
}

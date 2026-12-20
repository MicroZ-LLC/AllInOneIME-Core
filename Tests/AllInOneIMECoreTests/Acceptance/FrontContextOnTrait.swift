import Testing
@testable import AllInOneIMECore

struct FrontContextOn: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> FrontContextOn? {
        testCase == nil ? nil : self
    }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        try await Features.$frontContextInTests.withValue(true) { try await function() }
    }
}

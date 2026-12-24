import Foundation
import Testing
@testable import AllInOneIMECore

struct MacTerms: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> MacTerms? {
        testCase == nil ? nil : self
    }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        var platform = Platform.current
        platform.terms = .mac
        try await Platform.$override.withValue(platform) { try await function() }
    }
}

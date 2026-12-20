import Foundation
import PackagePlugin

@main
struct Strings: CommandPlugin {
    struct Failed: Error, CustomStringConvertible {
        var description: String
    }

    func performCommand(context: PluginContext, arguments: [String]) async throws {
        var arguments = arguments
        if let core = Self.core(of: context.package), core.id != context.package.id {
            arguments += ["--sources", "Sources", "--sources", core.directoryURL.appendingPathComponent("Sources").path,
                          "--base", core.directoryURL.appendingPathComponent("Resources/Localizable.xcstrings").path]
            if case .local = core.origin { arguments.append("--move-to-base") }
        }
        let process = Process()
        process.executableURL = try context.tool(named: "strings-tool").url
        process.arguments = arguments
        process.currentDirectoryURL = context.package.directoryURL
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failed(description: "strings failed (exit \(process.terminationStatus))") }
    }

    static func core(of package: Package) -> Package? {
        if package.targets.contains(where: { $0.name == "AllInOneIMECore" }) { return package }
        for dependency in package.dependencies {
            if let found = core(of: dependency.package) { return found }
        }
        return nil
    }
}

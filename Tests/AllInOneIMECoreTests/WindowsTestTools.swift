#if os(Windows)
import Foundation
@testable import AllInOneIMECore

enum WindowsTestTools {
    static var systemFolder: String { WindowsPrograms.systemProgram("") }

    static func systemProgram(_ name: String) -> String { WindowsPrograms.systemProgram(name) }

    static var gitTools: String? {
        WindowsPrograms.gitRoot(nil).map { WindowsPrograms.windowsPath($0.appendingPathComponent("usr/bin", isDirectory: true)) }
    }
}
#endif

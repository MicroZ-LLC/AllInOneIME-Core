import Foundation

public enum CodeEditors {
    static let apps = [
        "com.apple.dt.xcode", "com.microsoft.vscode", "com.vscodium", "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf",
        "dev.zed.zed", "com.panic.nova", "com.sublimetext.", "com.jetbrains.", "com.google.android.studio", "com.barebones.bbedit",
        "com.macromates.textmate", "org.vim.macvim", "org.gnu.emacs",
    ]
    static let programs: Set<String> = [
        "code.exe", "code - insiders.exe", "vscodium.exe", "cursor.exe", "windsurf.exe", "zed.exe", "sublime_text.exe", "devenv.exe",
        "idea64.exe", "pycharm64.exe", "webstorm64.exe", "goland64.exe", "clion64.exe", "rider64.exe", "phpstorm64.exe",
        "rubymine64.exe", "datagrip64.exe", "studio64.exe", "notepad++.exe",
    ]

    public static func contains(_ app: String?) -> Bool {
        guard let app = app?.lowercased() else { return false }
        if app.hasPrefix("win:") { return programs.contains(String(app.dropFirst(4))) }
        return apps.contains { app.hasPrefix($0) }
    }
}

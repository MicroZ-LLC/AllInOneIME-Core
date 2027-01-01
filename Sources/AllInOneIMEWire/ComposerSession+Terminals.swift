extension ComposerSession {
    static let terminals: Set<String> = [
        "windowsterminal.exe", "wt.exe", "openconsole.exe", "conhost.exe", "cmd.exe", "powershell.exe", "pwsh.exe",
        "mintty.exe", "alacritty.exe", "wezterm-gui.exe", "putty.exe", "kitty.exe", "tabby.exe", "hyper.exe",
        "conemu.exe", "conemu64.exe", "windterm.exe", "mobaxterm.exe", "warp.exe", "ghostty.exe", "rio.exe", "wave.exe",
        "waveterm.exe", "contour.exe", "xshell.exe", "xshellcore.exe", "securecrt.exe", "finalshell.exe", "electerm.exe",
        "termius.exe", "terminus.exe", "fluentterminal.app.exe", "cmder.exe",
    ]

    public static func isTerminal(_ process: String) -> Bool { terminals.contains(process.lowercased()) }
}

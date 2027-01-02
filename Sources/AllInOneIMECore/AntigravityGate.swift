import Foundation

struct AntigravityGate {
    var file: String
    var content: String
    var earlier: [String] = []
    var command: @Sendable (_ path: String) -> String

    static var current: AntigravityGate {
        #if os(Windows)
        return windows
        #else
        return shell
        #endif
    }

    static let shell = AntigravityGate(
        file: AntigravityBackend.gateFile, content: AntigravityBackend.gate, earlier: AntigravityBackend.earlierGates,
        command: { "/bin/sh '" + $0.replacingOccurrences(of: "'", with: #"'\''"#) + "'" })

    static let windows = AntigravityGate(
        file: "allinoneime-web-only.ps1", content: script,
        command: { #"powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "\#($0)""# })

    private static let script = """
        # AllInOneIME's own Antigravity session may search the web, nothing else (agy acp in this folder, with
        # \(AntigravityBackend.sessionVariable) set); when set to \(AntigravityBackend.offlineSessionValue), no tool is allowed at all.
        # In a terminal (agy as you set it up) this decides nothing: "allow" hands the call on to agy's own rules.
        $name = ''
        try { $name = ([Console]::In.ReadToEnd() | ConvertFrom-Json).toolCall.name } catch { }
        if (-not $env:\(AntigravityBackend.sessionVariable)) {
          '{"decision":"allow"}'
        } elseif ($env:\(AntigravityBackend.sessionVariable) -eq '\(AntigravityBackend.offlineSessionValue)') {
          '{"decision":"deny","reason":"In this session no tools are allowed."}'
        } elseif ($name -ceq 'search_web') {
          '{"decision":"allow"}'
        } else {
          '{"decision":"deny","reason":"In this session only searching the web is allowed."}'
        }

        """
}

import Foundation

extension Composer {
    public enum VoiceEnd: String, Sendable {
        case esc
        case anotherKey = "another key"
        case pointer
        case focusLost = "focus lost"
        case away
        case silence
        case limit
        case nextRecording = "next recording"
        case app
        case secureInput = "secure input"
        case other
    }

    enum VoiceHeard: String {
        case dropped = "cancelled"
        case putIn = "finished"
        case toCome = "stopped"
    }

    private static let voiceLog = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "ime")

    @discardableResult
    func voiceEnds(_ reason: VoiceEnd, heard: VoiceHeard = .dropped) -> Int? {
        guard let id = voice.id else { return nil }
        let count = voice.text.trimmingCharacters(in: .whitespacesAndNewlines).count
        Self.voiceLog.notice("voice \(id) \(heard.rawValue) (\(reason.rawValue), \(count) chars)")
        return id
    }

    func cancelVoice(_ id: Int, refresh: Bool = true, because reason: VoiceEnd, heard: VoiceHeard = .dropped) -> [Effect] {
        voiceEnds(reason, heard: heard)
        voice = .off
        actsAfterVoice = false
        guard refresh else { return [.cancelVoice(id: id)] }
        setLevelOnePhase()
        return [.cancelVoice(id: id), .updateMarkedText, wantsPanel ? .showPanel : .hidePanel]
    }
}

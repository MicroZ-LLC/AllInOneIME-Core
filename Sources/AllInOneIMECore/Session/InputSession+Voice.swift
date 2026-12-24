import Foundation

extension InputSession {
    func voiceStarts(id: Int, language: Language) {
        suggestionsBoundary()
        suggestionsUpdate()
        emit(.platform(.startVoice(id: id, language: language)))
        guard composer.listensHandsFree, composer.voice.id == id else { return }
        voiceHeardAt = services.uptime()
        emit(.startTimer(.voiceSilence(id), after: Composer.voiceSilenceLimit))
        emit(.startTimer(.voiceLimit(id), after: services.loadSettings().voiceLimit))
    }

    func voiceHeard(_ update: VoiceUpdate) {
        switch update {
        case let .text(text, id):
            if composer.listensHandsFree, composer.voice.id == id, text != composer.voice.text { voiceHeardAt = services.uptime() }
            perform(composer.voiceText(text, id: id))
        case let .finished(text, id): perform(composer.voiceFinished(text, id: id))
        case let .failed(message, id): perform(composer.voiceFailed(message, id: id))
        }
    }

    func voiceSilenceElapsed(_ id: Int) {
        guard composer.listensHandsFree, composer.voice.id == id else { return }
        let rest = voiceHeardAt + Composer.voiceSilenceLimit - services.uptime()
        if rest > 0 { emit(.startTimer(.voiceSilence(id), after: rest)) } else { perform(composer.voiceSilent(id: id)) }
    }

    func voiceLimitReached(_ id: Int) {
        guard composer.listensHandsFree, composer.voice.id == id else { return }
        perform(composer.voiceLimitReached(id: id))
    }

    public func userAway() -> [SessionOutput] {
        collect {
            composer.dropAheadPending()
            guard composer.voice.isListening else { return }
            log.notice("away from the device: the recording stops, nothing of it goes in")
            perform(composer.leftWhileListening(.away))
        }
    }
}

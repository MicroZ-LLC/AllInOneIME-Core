import Foundation

extension Composer {
    public var aiSeesImages: () -> Bool {
        get { replyState.seesImages }
        set { replyState.seesImages = newValue }
    }

    public var followUpAttachment: Attachment? { replyState.followUp }

    var asksWithScreenshot: Bool { draftCommand == .question || (draftCommand == nil && oneAt != nil && aiAllowed()) }

    var sendsScreenshotImage: Bool { asksWithScreenshot && replyState.image != nil && aiSeesImages() }

    var followUpScreenshotReady: Bool {
        guard isQuestionChat, case .screenshot(.ready)? = replyState.followUp else { return false }
        return true
    }

    var sendsFollowUpImage: Bool { replyState.followUpImage != nil && aiSeesImages() }

    var hasQuestionScreenshot: Bool { !(questionConversation?.attachments.isEmpty ?? true) }

    func questionAttachments(_ command: Command) -> [Int: QuestionConversation.Attachment] {
        guard command == .question, let text = screenshotText(for: command) else { return [:] }
        return [0: QuestionConversation.Attachment(text: text, image: replyState.image, undatedChat: attachedUndatedChat)]
    }

    func withFollowUpAttachment(_ conversation: QuestionConversation) -> QuestionConversation {
        guard case let .screenshot(.ready(text))? = replyState.followUp else { return conversation }
        var conversation = conversation
        if case .open = conversation.web { conversation.web = .only([]) }
        conversation.attachments[refinements.count] = QuestionConversation.Attachment(
            text: text.text, image: replyState.followUpImage, undatedChat: text.isUndatedChat)
        let sent = (text, replyState.followUpImage)
        replyState.followUpEnded()
        replyState.sentFollowUp = sent
        return conversation
    }

    func popRound(failed: Bool = false) -> Refinement.Turn? {
        guard let turn = refinements.popLast() else { return nil }
        let removed = questionConversation?.attachments.removeValue(forKey: refinements.count + 1)
        if failed, removed != nil, replyState.followUp == nil, let sent = replyState.sentFollowUp {
            (replyState.followUp, replyState.followUpImage) = (.screenshot(.ready(sent.text)), sent.image)
        }
        replyState.sentFollowUp = nil
        return turn
    }

    func followUpPasteKey(_ event: KeyEvent) -> Response? {
        guard typesRefine, !showsHandoff, event.charactersIgnoringModifiers.lowercased() == "v" else { return nil }
        let modifiers = event.modifiers.subtracting(.capsLock), roles = modifierRoles, primary = Modifiers.kind(roles.primary)
        let paste =
            roles.pasteAnywhere.map { modifiers == Modifiers.kind($0) } ?? false
            || modifiers == primary && (pastesIntoDraft || isQuestionChat)
        guard paste else { return nil }
        return followUpPaste()
    }

    public var takesFollowUpPaste: Bool { isQuestionChat && typesRefine && !showsHandoff }

    func followUpPaste() -> Response {
        .consumed(finishFollowUpWord() + [.showPanel, requestClipboard()])
    }

    func finishFollowUpWord() -> [Effect] {
        let effects = finishSyllable()
        guard let engine, engine.snapshot().isComposing else { return effects }
        return effects + convertComposition(engine)
    }

    func followUpPasted(_ content: ClipboardContent) -> [Effect] {
        guard isQuestionChat, typesRefine else { return [] }
        switch content {
        case let .text(text):
            if text.utf16.count > Self.maxPasteLength * 8 { return [.notice(messages.pasteTooLong)] }
            let line = Self.oneLine(text)
            guard !line.isEmpty else { return [.notice(messages.nothingToPaste)] }
            let kept = refineText.count - (refineEditor.selection?.count ?? 0)
            guard kept + line.count <= Self.maxPasteLength else { return [.notice(messages.pasteTooLong)] }
            refineEditor.insert(line, as: .other)
            replyState.pastedSites.formUnion(SessionWeb.addresses(in: line).compactMap { $0.host?.lowercased() })
            replyState.linePasted = true
            (highlightOverride, chatTextSelection) = (nil, nil)
            return [.showPanel]
        case let .image(image):
            guard image.count <= Self.maxImageBytes else { return [.notice(messages.reply.imageTooLarge), .showPanel] }
            replyState.counter += 1
            replyState.followUpRecognition = replyState.counter
            replyState.followUp = .screenshot(.recognizing)
            replyState.followUpImage = nil
            return [.showPanel, .recognizeText(image: image, id: replyState.counter)]
        case .none:
            return [.notice(messages.nothingToPaste), .showPanel]
        }
    }

    func followUpWeb(_ instruction: String, web: SessionWeb, fresh: Bool) -> SessionWeb {
        let untyped = fresh || replyState.linePasted
        (replyState.linePasted, replyState.sentLinePasted) = (false, untyped)
        return untyped ? web : web.allowing(instruction, except: replyState.pastedSites)
    }

    func followUpScreenshotRead(_ text: ScreenText?, image: PromptImage?) -> [Effect] {
        replyState.followUpRecognition = nil
        guard case .screenshot(.recognizing)? = replyState.followUp else { return [] }
        let imageAlone = image != nil && aiSeesImages()
        guard let text = text ?? (imageAlone ? ScreenText(lines: []) : nil), !text.text.isEmpty || imageAlone else {
            replyState.followUpEnded()
            return [.notice(messages.reply.noText), .showPanel]
        }
        replyState.followUp = .screenshot(.ready(text))
        replyState.followUpImage = image
        return [.showPanel]
    }

    func followUpRecognitionFailed(_ message: String) -> [Effect] {
        guard replyState.followUp != nil else { return [] }
        replyState.followUpEnded()
        return [.notice(message), .showPanel]
    }

    func followUpAttachmentKey(_ event: KeyEvent) -> Response? {
        guard replyState.followUp != nil, event.modifiers.subtracting(.capsLock).isEmpty else { return nil }
        if event.key == .enter || event.key == .keypadEnter, case .screenshot(.recognizing)? = replyState.followUp {
            return .consumed([.notice(messages.reply.reading), .showPanel])
        }
        if event.key == .backspace, refineText.isEmpty, !composesLine {
            replyState.followUpEnded()
            return .consumed([.showPanel])
        }
        return nil
    }

    func pasteAttachedScreenshot(for command: Command) -> [Effect] {
        guard !isLevelTwo, case let .screenshot(.ready(text))? = attachment, Self.pastesScreenshot(command), !text.text.isEmpty
        else { return [] }
        (attachment, replyState.image) = (nil, nil)
        return insertPasted(text.text)
    }

    func screenshotFirst(_ rows: [OneAt.Action]) -> [OneAt.Action] {
        guard attachmentPutsAskFirst, let ask = rows.firstIndex(where: { if case .write(.question) = $0 { true } else { false } })
        else { return rows }
        var rows = rows
        rows.insert(rows.remove(at: ask), at: 0)
        return rows
    }
}

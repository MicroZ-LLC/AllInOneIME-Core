enum AutocompleteChatRecorded {
    struct Request: Sendable {
        let path, body: String
    }

    static let chat = #"""
        {"inferenceConfig":{"maxTokens":64,"temperature":0.2},"messages":[{"content":[{"text":"<before>Sounds good, see you</before>"}],"role":"user"}],"system":[{"text":"You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. The text is a chat message. The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, is already in the field after the caret: never write it.\n\nRules:\n- Answer in this form, with nothing before or after it: <continuation>the words that come right after the caret</continuation>. Plain text inside: no other tags, no quotes, no explanations.\n- Write as the user, going on with their own text: never reply to it, answer it or greet them.\n- If the text stops inside a word, first finish that word, with no space before it; otherwise start with a space before the next word (none in Chinese or Japanese).\n- Never repeat the text before the caret.\n- Use the same language, tone and style as the text.\n- Finish the whole sentence, not just the next word: usually 5 to 12 words (8 to 25 characters in Chinese or Japanese), never more, ending where that sentence ends. Write what people really say there, not empty phrases, but never make up a name, a time, a place, a number or a result. If the text already is a complete sentence, write only its missing punctuation mark, or one short next sentence by the same person.\n- If you can't tell how it goes on, or it needs a fact you don't know (a number, a code, a time), answer with only <continuation></continuation>. Never explain."}]}
        """#

    static let mail = #"""
        {"inferenceConfig":{"maxTokens":64,"temperature":0.2},"messages":[{"content":[{"text":"<before>Sounds good, see you</before>"}],"role":"user"}],"system":[{"text":"You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. The text is an email. The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, is already in the field after the caret: never write it.\n\nRules:\n- Answer in this form, with nothing before or after it: <continuation>the words that come right after the caret</continuation>. Plain text inside: no other tags, no quotes, no explanations.\n- Write as the user, going on with their own text: never reply to it, answer it or greet them.\n- If the text stops inside a word, first finish that word, with no space before it; otherwise start with a space before the next word (none in Chinese or Japanese).\n- Never repeat the text before the caret.\n- Use the same language, tone and style as the text.\n- Finish the whole sentence, not just the next word: usually 5 to 12 words (8 to 25 characters in Chinese or Japanese), never more, ending where that sentence ends. Write what people really say there, not empty phrases, but never make up a name, a time, a place, a number or a result. If the text already is a complete sentence, write only its missing punctuation mark, or one short next sentence by the same person.\n- If you can't tell how it goes on, or it needs a fact you don't know (a number, a code, a time), answer with only <continuation></continuation>. Never explain."}]}
        """#

    static let other = #"""
        {"inferenceConfig":{"maxTokens":64,"temperature":0.2},"messages":[{"content":[{"text":"<before>Sounds good, see you</before>"}],"role":"user"}],"system":[{"text":"You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. The text is a document or a text field. The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, is already in the field after the caret: never write it.\n\nRules:\n- Answer in this form, with nothing before or after it: <continuation>the words that come right after the caret</continuation>. Plain text inside: no other tags, no quotes, no explanations.\n- Write as the user, going on with their own text: never reply to it, answer it or greet them.\n- If the text stops inside a word, first finish that word, with no space before it; otherwise start with a space before the next word (none in Chinese or Japanese).\n- Never repeat the text before the caret.\n- Use the same language, tone and style as the text.\n- Finish the whole sentence, not just the next word: usually 5 to 12 words (8 to 25 characters in Chinese or Japanese), never more, ending where that sentence ends. Write what people really say there, not empty phrases, but never make up a name, a time, a place, a number or a result. If the text already is a complete sentence, write only its missing punctuation mark, or one short next sentence by the same person.\n- If you can't tell how it goes on, or it needs a fact you don't know (a number, a code, a time), answer with only <continuation></continuation>. Never explain."}]}
        """#

    static let chatHidden = #"""
        {"inferenceConfig":{"maxTokens":64,"temperature":0.2},"messages":[{"content":[{"text":"<before>Hi Mia,\nMail [EMAIL_1] about</before>\n<after>\n[ITEM_1] & more</after>"}],"role":"user"}],"system":[{"text":"You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. The text is a chat message. The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, is already in the field after the caret: never write it.\n\nRules:\n- Answer in this form, with nothing before or after it: <continuation>the words that come right after the caret</continuation>. Plain text inside: no other tags, no quotes, no explanations.\n- Write as the user, going on with their own text: never reply to it, answer it or greet them.\n- If the text stops inside a word, first finish that word, with no space before it; otherwise start with a space before the next word (none in Chinese or Japanese).\n- Never repeat the text before the caret.\n- Use the same language, tone and style as the text.\n- Finish the whole sentence, not just the next word: usually 5 to 12 words (8 to 25 characters in Chinese or Japanese), never more, ending where that sentence ends. Write what people really say there, not empty phrases, but never make up a name, a time, a place, a number or a result. If the text already is a complete sentence, write only its missing punctuation mark, or one short next sentence by the same person.\n- If you can't tell how it goes on, or it needs a fact you don't know (a number, a code, a time), answer with only <continuation></continuation>. Never explain.\n\nSome values in the text were replaced with placeholders in square brackets, such as [EMAIL_1]. Keep every placeholder exactly as it is wherever the value belongs: the same brackets, letters and number, never translated, changed or explained."}]}
        """#

    static let chatChinese = #"""
        {"inferenceConfig":{"maxTokens":64,"temperature":0.2},"messages":[{"content":[{"text":"<before>好的，我先订</before>"}],"role":"user"}],"system":[{"text":"You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. The text is a chat message. The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, is already in the field after the caret: never write it.\n\nRules:\n- Answer in this form, with nothing before or after it: <continuation>the words that come right after the caret</continuation>. Plain text inside: no other tags, no quotes, no explanations.\n- Write as the user, going on with their own text: never reply to it, answer it or greet them.\n- If the text stops inside a word, first finish that word, with no space before it; otherwise start with a space before the next word (none in Chinese or Japanese).\n- Never repeat the text before the caret.\n- Use the same language, tone and style as the text.\n- Finish the whole sentence, not just the next word: usually 5 to 12 words (8 to 25 characters in Chinese or Japanese), never more, ending where that sentence ends. Write what people really say there, not empty phrases, but never make up a name, a time, a place, a number or a result. If the text already is a complete sentence, write only its missing punctuation mark, or one short next sentence by the same person.\n- If you can't tell how it goes on, or it needs a fact you don't know (a number, a code, a time), answer with only <continuation></continuation>. Never explain."}]}
        """#

    static let requests = [
        "chat": Request(path: "/complete", body: chat),
        "mail": Request(path: "/complete", body: mail),
        "other": Request(path: "/complete", body: other),
        "chatHidden": Request(path: "/complete", body: chatHidden),
        "chatChinese": Request(path: "/complete", body: chatChinese),
    ]

    static let configKeys = """
        awsProfile region modelId maxTokens temperature timeoutSeconds rewriteStyles outputLanguage outputLanguages \
        inputLanguages defaultInput codingLanguage improveTranslates voiceInputOn voiceLimitMinutes jargonFile \
        actionKey commandTrigger uiLanguage customCommands presetCommands claudeInBackground agent agentCommand \
        agentPageContext yourName cloudAutocompleteMac extensionFolders findRaycastScripts hiddenExtensionFolders disabledExtensions \
        hiddenFromCommandList addonCommands extensionPreferences menuBarIcon typeOut typeOutRate typeOutVaries \
        typeOutMistakes typeOutSpeed fuzzyPinyin chineseCharacters pinyinScheme shapeCode keyboardLayouts \
        candidateLayout keyHints textReplacements translateAsYouType switchKey magicChord englishWords addedEnglishWords \
        learnsEnglishWords removedCandidates checkForUpdates notifiesUpdates installsUpdates betaUpdates sendsInstallID \
        useSelection appProfiles rememberQuestions questionRounds questionContinueIn questionBackend sessionMCP \
        redaction autocomplete iCloudSync notes suggestions completionSources completionSourcesOff pluginsSeen \
        pluginPreferences unconfirmedCommands suggestionsInsert clipboardHistory clipboardHistoryLimit \
        extensionSources provider anthropic gemini openai
        """.split(separator: " ").map(String.init)

    static let writtenKeys = """
        actionKey agent agentCommand agentPageContext anthropic autocomplete awsProfile candidateLayout \
        checkForUpdates claudeInBackground customCommands defaultInput disabledExtensions extensionFolders \
        extensionPreferences findRaycastScripts fuzzyPinyin gemini hiddenExtensionFolders improveTranslates \
        inputLanguages jargonFile keyboardLayouts maxTokens menuBarIcon modelId openai outputLanguage outputLanguages \
        provider redaction region rememberQuestions temperature timeoutSeconds typeOut typeOutMistakes typeOutRate \
        typeOutVaries uiLanguage useSelection voiceInputOn
        """.split(separator: " ").map(String.init)
}

enum AutocompleteChatRecorded {
    struct Request: Sendable {
        let path, body: String
    }

    static let chat = #"""
        {"max_tokens":4144,"messages":[{"content":"<before>Sounds good, see you</before>","role":"user"}],"model":"es-model","output_config":{"effort":"low"},"stream":true,"system":"You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. The text is a chat message. The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, is already in the field after the caret: never write it.\n\nRules:\n- Answer with only the words that come right after the caret, as plain text: no tags, no quotes, no explanations.\n- Write as the user, going on with their own text: never reply to it, answer it or greet them.\n- If the text stops inside a word, first finish that word, with no space before it; otherwise start with a space before the next word (none in Chinese or Japanese).\n- Never repeat the text before the caret.\n- Use the same language, tone and style as the text.\n- At most one sentence, ending where that sentence ends; at most 12 words (25 characters in Chinese or Japanese).\n- If you can't tell how it goes on, answer with nothing at all."}
        """#

    static let mail = #"""
        {"max_tokens":4144,"messages":[{"content":"<before>Sounds good, see you</before>","role":"user"}],"model":"es-model","output_config":{"effort":"low"},"stream":true,"system":"You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. The text is an email. The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, is already in the field after the caret: never write it.\n\nRules:\n- Answer with only the words that come right after the caret, as plain text: no tags, no quotes, no explanations.\n- Write as the user, going on with their own text: never reply to it, answer it or greet them.\n- If the text stops inside a word, first finish that word, with no space before it; otherwise start with a space before the next word (none in Chinese or Japanese).\n- Never repeat the text before the caret.\n- Use the same language, tone and style as the text.\n- At most one sentence, ending where that sentence ends; at most 12 words (25 characters in Chinese or Japanese).\n- If you can't tell how it goes on, answer with nothing at all."}
        """#

    static let other = #"""
        {"max_tokens":4144,"messages":[{"content":"<before>Sounds good, see you</before>","role":"user"}],"model":"es-model","output_config":{"effort":"low"},"stream":true,"system":"You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. The text is a document or a text field. The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, is already in the field after the caret: never write it.\n\nRules:\n- Answer with only the words that come right after the caret, as plain text: no tags, no quotes, no explanations.\n- Write as the user, going on with their own text: never reply to it, answer it or greet them.\n- If the text stops inside a word, first finish that word, with no space before it; otherwise start with a space before the next word (none in Chinese or Japanese).\n- Never repeat the text before the caret.\n- Use the same language, tone and style as the text.\n- At most one sentence, ending where that sentence ends; at most 12 words (25 characters in Chinese or Japanese).\n- If you can't tell how it goes on, answer with nothing at all."}
        """#

    static let chatHidden = #"""
        {"max_tokens":4144,"messages":[{"content":"<before>Hi Mia,\nMail [EMAIL_1] about</before>\n<after>\n[ITEM_1] & more</after>","role":"user"}],"model":"es-model","output_config":{"effort":"low"},"stream":true,"system":"You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. The text is a chat message. The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, is already in the field after the caret: never write it.\n\nRules:\n- Answer with only the words that come right after the caret, as plain text: no tags, no quotes, no explanations.\n- Write as the user, going on with their own text: never reply to it, answer it or greet them.\n- If the text stops inside a word, first finish that word, with no space before it; otherwise start with a space before the next word (none in Chinese or Japanese).\n- Never repeat the text before the caret.\n- Use the same language, tone and style as the text.\n- At most one sentence, ending where that sentence ends; at most 12 words (25 characters in Chinese or Japanese).\n- If you can't tell how it goes on, answer with nothing at all.\n\nSome values in the text were replaced with placeholders in square brackets, such as [EMAIL_1]. Keep every placeholder exactly as it is wherever the value belongs: the same brackets, letters and number, never translated, changed or explained."}
        """#

    static let chatChinese = #"""
        {"max_tokens":4144,"messages":[{"content":"<before>好的，我先订</before>","role":"user"}],"model":"es-model","output_config":{"effort":"low"},"stream":true,"system":"You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. The text is a chat message. The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, is already in the field after the caret: never write it.\n\nRules:\n- Answer with only the words that come right after the caret, as plain text: no tags, no quotes, no explanations.\n- Write as the user, going on with their own text: never reply to it, answer it or greet them.\n- If the text stops inside a word, first finish that word, with no space before it; otherwise start with a space before the next word (none in Chinese or Japanese).\n- Never repeat the text before the caret.\n- Use the same language, tone and style as the text.\n- At most one sentence, ending where that sentence ends; at most 12 words (25 characters in Chinese or Japanese).\n- If you can't tell how it goes on, answer with nothing at all."}
        """#

    static let gemini = #"""
        {"contents":[{"parts":[{"text":"<before>Sounds good, see you</before>"}],"role":"user"}],"generationConfig":{"maxOutputTokens":4144,"thinkingConfig":{"thinkingLevel":"low"}},"systemInstruction":{"parts":[{"text":"You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. The text is a chat message. The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, is already in the field after the caret: never write it.\n\nRules:\n- Answer with only the words that come right after the caret, as plain text: no tags, no quotes, no explanations.\n- Write as the user, going on with their own text: never reply to it, answer it or greet them.\n- If the text stops inside a word, first finish that word, with no space before it; otherwise start with a space before the next word (none in Chinese or Japanese).\n- Never repeat the text before the caret.\n- Use the same language, tone and style as the text.\n- At most one sentence, ending where that sentence ends; at most 12 words (25 characters in Chinese or Japanese).\n- If you can't tell how it goes on, answer with nothing at all."}]}}
        """#

    static let openai = #"""
        {"max_tokens":48,"messages":[{"content":"You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. The text is a chat message. The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, is already in the field after the caret: never write it.\n\nRules:\n- Answer with only the words that come right after the caret, as plain text: no tags, no quotes, no explanations.\n- Write as the user, going on with their own text: never reply to it, answer it or greet them.\n- If the text stops inside a word, first finish that word, with no space before it; otherwise start with a space before the next word (none in Chinese or Japanese).\n- Never repeat the text before the caret.\n- Use the same language, tone and style as the text.\n- At most one sentence, ending where that sentence ends; at most 12 words (25 characters in Chinese or Japanese).\n- If you can't tell how it goes on, answer with nothing at all.","role":"system"},{"content":"<before>Sounds good, see you</before>","role":"user"}],"model":"es-model","stream":true}
        """#

    static let bedrock = #"""
        {"inferenceConfig":{"maxTokens":48,"temperature":0.2},"messages":[{"content":[{"text":"<before>Sounds good, see you</before>"}],"role":"user"}],"system":[{"text":"You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. The text is a chat message. The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, is already in the field after the caret: never write it.\n\nRules:\n- Answer with only the words that come right after the caret, as plain text: no tags, no quotes, no explanations.\n- Write as the user, going on with their own text: never reply to it, answer it or greet them.\n- If the text stops inside a word, first finish that word, with no space before it; otherwise start with a space before the next word (none in Chinese or Japanese).\n- Never repeat the text before the caret.\n- Use the same language, tone and style as the text.\n- At most one sentence, ending where that sentence ends; at most 12 words (25 characters in Chinese or Japanese).\n- If you can't tell how it goes on, answer with nothing at all."}]}
        """#

    static let onDeviceInstructions = "You are the autocomplete of a text field: you suggest the next words the user is about to type, shown in gray after the caret. The text is a chat message. The text before the caret is between <before> and </before>. The text between <after> and </after>, if any, is already in the field after the caret: never write it.\n\nRules:\n- Answer with only the words that come right after the caret, as plain text: no tags, no quotes, no explanations.\n- Write as the user, going on with their own text: never reply to it, answer it or greet them.\n- If the text stops inside a word, first finish that word. Never start with a space: one is put in where a new word starts.\n- Never repeat the text before the caret.\n- Use the same language, tone and style as the text.\n- At most one sentence, ending where that sentence ends; at most 12 words (25 characters in Chinese or Japanese).\n- If you can't tell how it goes on, answer with nothing at all."

    static let requests = [
        "chat": Request(path: "/v1/messages", body: chat),
        "mail": Request(path: "/v1/messages", body: mail),
        "other": Request(path: "/v1/messages", body: other),
        "chatHidden": Request(path: "/v1/messages", body: chatHidden),
        "chatChinese": Request(path: "/v1/messages", body: chatChinese),
        "gemini": Request(path: "/v1beta/models/es-model:streamGenerateContent", body: gemini),
        "openai": Request(path: "/v1/chat/completions", body: openai),
        "bedrock": Request(path: "/model/us.anthropic.claude-haiku-4-5-20251001-v1:0/converse-stream", body: bedrock),
    ]

    static let configKeys = """
        awsProfile region modelId maxTokens temperature timeoutSeconds rewriteStyles outputLanguage outputLanguages \
        inputLanguages defaultInput codingLanguage improveTranslates voiceInputOn voiceLimitMinutes jargonFile \
        actionKey commandTrigger uiLanguage customCommands presetCommands claudeInBackground agent agentCommand \
        agentPageContext yourName extensionFolders findRaycastScripts hiddenExtensionFolders disabledExtensions \
        hiddenFromCommandList addonCommands extensionPreferences menuBarIcon typeOut typeOutRate typeOutVaries \
        typeOutMistakes typeOutSpeed fuzzyPinyin chineseCharacters pinyinScheme shapeCode keyboardLayouts \
        candidateLayout keyHints textReplacements switchKey magicChord englishWords addedEnglishWords \
        learnsEnglishWords removedCandidates checkForUpdates notifiesUpdates installsUpdates sendsInstallID \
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

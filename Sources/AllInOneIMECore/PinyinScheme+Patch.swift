import Foundation

extension PinyinScheme {
    func ownPatch(characters: ChineseCharacters, schemaText: String) -> String? {
        guard !isPinyin, !schemaText.isEmpty else { return nil }
        let head = FuzzyPinyin.marker + "\npatch:\n"
        if self == .zhuyin {
            return head + Self.zhuyinTranslators + Self.zhuyinMarks + Self.shiftCommitsText + (characters.patch(schema: schemaText) ?? "")
        }
        if self == .quick { return head + Self.quickAsWubi + Self.shiftCommitsText + (characters.patch(schema: schemaText) ?? "") }
        return head + Self.wubiFromRimeIce + Self.shiftCommitsText + (characters.addedSwitchPatch ?? "")
    }

    private static let zhuyinTranslators =
        "  # Without rime-ice's custom phrases (custom_phrase.txt: pinyin letters, which would be Zhuyin keys here).\n"
        + "  engine/translators: [ punct_translator, reverse_lookup_translator, script_translator ]\n"

    private static let zhuyinMarks = """
          # ⇧1, ⇧6 to ⇧0 type their marks (！……＆＊（）) after a word too; ⇧2 to ⇧5 pick (rime-bopomofo's: ten picks).
          menu/alternative_select_labels: [ "", "⇧2", "⇧3", "⇧4", "⇧5", "", "", "", "", "" ]
          key_binder/bindings:
            - { when: has_menu, accept: comma, send: comma }
            - { when: has_menu, accept: period, send: period }
            - { when: has_menu, accept: minus, send: minus }
            - { when: paging, accept: minus, send: Page_Up }
            - { when: has_menu, accept: equal, send: Page_Down }
            - { when: has_menu, accept: Shift+at, send: KP_2 }
            - { when: has_menu, accept: Shift+numbersign, send: KP_3 }
            - { when: has_menu, accept: Shift+dollar, send: KP_4 }
            - { when: has_menu, accept: Shift+percent, send: KP_5 }
            - { when: always, accept: Control+Shift+4, toggle: zh_hans }
            - { when: always, accept: Control+Shift+dollar, toggle: zh_hans }

        """

    private static let shiftCommitsText =
        "  # A tap of Shift commits what is composed, converted (rime-ice's: the keys typed).\n"
        + "  ascii_composer/switch_key: { Caps_Lock: clear, Shift_L: commit_text, Shift_R: commit_text, Control_L: noop, Control_R: noop }\n"

    private static let wubiFromRimeIce = """
          # rime-ice's punctuation, as with pinyin (rime-wubi's is rime-prelude's symbols.yaml, which the app hasn't).
          punctuator/import_preset: default
          # "z" then pinyin: looked up in rime-ice's dictionary (rime-wubi's: rime-pinyin-simp's, which the app hasn't).
          reverse_lookup/dictionary: rime_ice
          # ";" is punctuation after a code too, as with pinyin; a code left with one candidate waits for a pick.
          speller/delimiter: " '"
          speller/auto_select: false

        """

    private static let quickAsWubi = """
          # "`" then pinyin: looked up in rime-ice's dictionary (rime-quick's: rime-luna-pinyin's, which the app hasn't),
          # and only after "`" (rime-quick tags every code for it too, which would mix pinyin into the codes' candidates).
          reverse_lookup/dictionary: rime_ice
          reverse_lookup/prism: rime_ice
          abc_segmentor/extra_tags: []
          # The letters typed in the line, as Wubi's (rime-quick's: Cangjie's radicals).
          translator/preedit_format: []
          # ";" is punctuation after a code too, as with pinyin; a code left with one candidate waits for a pick.
          speller/delimiter: " '"
          speller/auto_select: false

        """
}

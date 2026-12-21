import Foundation

enum MagicKeyRoundTenCatalogData {
    static let rows: [MagicKeyCatalogRow] = [
        MagicKeyCatalogRow(
            key: "%@ uses %@. Change it there, or pick another.",
            chinese: "%@占用了 %@。请在该 App 里改掉，或换一个。",
            translations: [
                "zh-Hant": "%1$@佔用了 %2$@。請在該 App 裡改掉，或換一個。",
                "de": "%1$@ nutzt %2$@. Ändere es dort oder wähle eine andere.",
                "es": "%1$@ usa %2$@. Cámbiala allí o elige otra.",
                "fr": "%1$@ utilise %2$@. Changez-la là-bas ou prenez une autre.",
                "ja": "%2$@ は %1$@ が使用中。その App で変えるか、別のキーに。",
                "ko": "%1$@에서 %2$@ 키를 씁니다. 거기서 바꾸거나 다른 키를 고르세요.",
                "pt-BR": "%1$@ usa %2$@. Altere-a lá ou escolha outra.",
            ]),
        MagicKeyCatalogRow(
            key: "Saved. %@ still uses %@; turn it off in System Settings.",
            chinese: "已保存。%@仍在用 %@，请在系统设置里关掉它。",
            translations: [
                "zh-Hant": "已儲存。%1$@仍在用 %2$@，請在系統設定裡關掉它。",
                "de": "Gespeichert. %1$@ nutzt %2$@ noch; in Systemeinstellungen aus.",
                "es": "Guardado. %1$@ aún usa %2$@; apágalo en Ajustes del Sistema.",
                "fr": "Enregistré. %1$@ utilise encore %2$@\u{00A0}: coupez-le dans Réglages.",
                "ja": "保存しました。%1$@ がまだ %2$@ を使用中。システム設定でオフに。",
                "ko": "저장했습니다. %1$@에서 아직 %2$@ 키를 씁니다. 시스템 설정에서 끄세요.",
                "pt-BR": "Salvo. %1$@ ainda usa %2$@; desative-o nos Ajustes do Sistema.",
            ]),
        MagicKeyCatalogRow(
            key: "That key combination didn't arrive. macOS or another app may use it.",
            chinese: "没有收到这个组合键。可能被 macOS 或别的 App 占用了。",
            translations: [
                "zh-Hant": "沒有收到這個組合鍵。可能被 macOS 或別的 App 佔用了。",
                "de": "Die Kombination kam nicht an. Evtl. nutzt sie macOS oder eine App.",
                "es": "La combinación no llegó. Puede que macOS u otra app la use.",
                "fr": "Combinaison non reçue. macOS ou une autre app l’utilise peut-être.",
                "ja": "組み合わせが届きません。macOS か別の App が使用中かもしれません。",
                "ko": "키 조합이 전달되지 않았습니다. macOS나 다른 앱이 쓰고 있을 수 있습니다.",
                "pt-BR": "A combinação não chegou. Talvez o macOS ou outro app a use.",
            ]),
    ]

    static let appTaken = rows[0]
    static let turnOffFailed = rows[1]
    static let nothingArrived = rows[2]

    static let deletedKeys = [
        "%@ uses %@. Change it in %@, or pick another.",
        "Saved. Turn off %@'s %@ in System Settings.",
        "That key combination didn't arrive. Another app may be using it.",
    ]

    static let controlReasonKey = "%@ edits text and controls terminals."
    static let controlReasonComment = "%@ 是文本编辑和终端的快捷键。"

    static func filled(_ template: String, _ first: String, _ second: String) -> String {
        template.replacingOccurrences(of: "%1$@", with: first).replacingOccurrences(of: "%2$@", with: second)
            .replacingOccurrences(of: "%@", with: first)
    }
}

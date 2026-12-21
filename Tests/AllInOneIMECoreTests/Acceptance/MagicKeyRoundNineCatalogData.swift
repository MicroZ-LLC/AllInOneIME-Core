import Foundation

enum MagicKeyRoundNineCatalogData {
    static let rows: [MagicKeyCatalogRow] = [
        MagicKeyCatalogRow(key: "That key combination didn't arrive. Another app may be using it.", chinese: "没有收到这个组合键。可能被别的 App 占用了。", translations: ["zh-Hant": "沒有收到這個組合鍵。可能被別的 App 佔用了。", "de": "Die Kombination kam nicht an. Eine andere App nutzt sie vielleicht.", "es": "La combinación de teclas no llegó. Puede que otra app la use.", "fr": "La combinaison n’est pas arrivée. Une autre app l’utilise peut-être.", "ja": "組み合わせが届きませんでした。別の App が使っているかもしれません。", "ko": "키 조합이 전달되지 않았습니다. 다른 앱이 쓰고 있을 수 있습니다.", "pt-BR": "A combinação de teclas não chegou. Outro app pode estar usando-a."]),
        MagicKeyCatalogRow(key: "Saved. Turn off %@'s %@ in System Settings.", chinese: "已保存。请在系统设置里关掉%@的 %@。", translations: ["zh-Hant": "已儲存。請在系統設定裡關掉%1$@的 %2$@。", "de": "Gespeichert. Schalte %1$@ %2$@ in den Systemeinstellungen aus.", "es": "Guardado. Desactiva %2$@ de %1$@ en Ajustes del Sistema.", "fr": "Enregistré. Désactivez %2$@ de %1$@ dans Réglages Système.", "ja": "保存しました。システム設定で %1$@ の %2$@ をオフにしてください。", "ko": "저장했습니다. 시스템 설정에서 %1$@의 %2$@ 키를 끄세요.", "pt-BR": "Salvo. Desative %2$@ de %1$@ nos Ajustes do Sistema."]),
    ]

    static let changedRows: [MagicKeyCatalogRow] = [
        MagicKeyCatalogRow(key: "%@ at line start works too", chinese: "也可在行首输入 %@", translations: ["zh-Hant": "也可在行首輸入 %@"]),
        MagicKeyCatalogRow(key: "At line start, %@ still works.", chinese: "仍可在行首输入 %@。", translations: ["zh-Hant": "仍可在行首輸入 %@。"]),
        MagicKeyCatalogRow(key: "%@ uses %@.", chinese: nil, translations: ["zh-Hant": "%1$@佔用了 %2$@。"]),
        MagicKeyCatalogRow(key: "%@ uses %@. Change it in %@, or pick another.", chinese: nil, translations: ["zh-Hant": "%1$@佔用了 %2$@。請在%3$@裡改掉，或換一個。"]),
        MagicKeyCatalogRow(key: "%@ uses %@, so the magic key doesn't work. Click Change.", chinese: nil, translations: ["zh-Hant": "%1$@佔用了 %2$@，魔法鍵現在不能用。請點「更換」。"]),
    ]

    static let deletedKeys = [
        "Try %@.",
        "Nothing arrived: another app took that %@ combination first.",
        "Saved, but %@ still uses %@.",
        "Saved. %@ works once %@ lets go of it: in %@, %@.",
        "Saved. Turn it off in System Settings → Keyboard → Keyboard Shortcuts, and %@ works.",
        "Saved. %@ works once the app that takes it lets go of it.",
    ]
}

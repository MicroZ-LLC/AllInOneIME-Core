import Foundation

enum MagicKeyRoundEightCatalogData {
    static let rows: [MagicKeyCatalogRow] = [
        MagicKeyCatalogRow(key: "%@ edits text and controls terminals.", chinese: "%@ 是文本编辑和终端的快捷键。", translations: ["zh-Hant": "%@ 用於編輯文字和終端機。", "de": "%@ bearbeitet Text und steuert Terminals.", "es": "%@ edita texto y controla terminales.", "fr": "%@ édite du texte et pilote les terminaux.", "ja": "%@ はテキスト編集とターミナルに使います。", "ko": "%@ 키는 텍스트 편집과 터미널 제어에 쓰입니다.", "pt-BR": "%@ edita texto e controla terminais."]),
        MagicKeyCatalogRow(key: "%@ uses %@.", chinese: "%@占用了 %@。", translations: ["zh-Hant": "%1$@佔用了 %2$@。", "de": "%1$@ nutzt %2$@.", "es": "%1$@ usa %2$@.", "fr": "%1$@ utilise %2$@.", "ja": "%1$@ が %2$@ を使用中。", "ko": "%1$@에서 %2$@ 키를 사용합니다.", "pt-BR": "%1$@ usa %2$@."]),
        MagicKeyCatalogRow(key: "“Use anyway” turns that shortcut off.", chinese: "选「仍然使用」会关闭该快捷键。", translations: ["zh-Hant": "選「仍然使用」會關閉該快速鍵。", "de": "„Trotzdem verwenden“ schaltet das ab.", "es": "«Usar igualmente» desactiva ese atajo.", "fr": "«\u{00A0}Utiliser quand même\u{00A0}» désactive ce raccourci.", "ja": "「このまま使う」でオフになります。", "ko": "‘그래도 사용’을 누르면 이 단축키가 꺼집니다.", "pt-BR": "“Usar mesmo assim” desativa esse atalho."]),
        MagicKeyCatalogRow(key: "%@ uses %@, so the magic key doesn't work. Click Change.", chinese: "%@占用了 %@，魔法键现在不能用。请点「更换」。", translations: ["zh-Hant": "%1$@佔用了 %2$@，魔法鍵現在不能用。請點「更換」。", "de": "%1$@ nutzt %2$@, so geht die Taste nicht. Klicke „Ändern“.", "es": "%1$@ usa %2$@ y la tecla mágica no funciona. Pulsa «Cambiar».", "fr": "%1$@ utilise %2$@\u{00A0}: touche inactive. Cliquez «\u{00A0}Changer\u{00A0}».", "ja": "%1$@ が %2$@ を使用中のため使えません。「変更」で直せます。", "ko": "%1$@에서 %2$@ 키를 써서 매직 키가 안 됩니다. ‘변경’을 누르세요.", "pt-BR": "%1$@ usa %2$@ e a tecla não funciona. Clique em “Alterar”."]),
        MagicKeyCatalogRow(key: "At line start, %@ still works.", chinese: "仍可在行首输入 %@。", translations: ["zh-Hant": "仍可在行首輸入 %@。", "de": "Am Zeilenanfang geht %@ weiterhin.", "es": "Al inicio de la línea, %@ sigue funcionando.", "fr": "En début de ligne, %@ fonctionne toujours.", "ja": "行頭の %@ は引き続き使えます。", "ko": "줄 시작의 %@ 키는 계속 쓸 수 있습니다.", "pt-BR": "No início da linha, %@ continua funcionando."]),
        MagicKeyCatalogRow(key: "%@, %@ or %@", chinese: "%@、%@ 或 %@", translations: ["zh-Hant": "%1$@、%2$@ 或 %3$@", "de": "%1$@, %2$@ oder %3$@", "es": "%1$@, %2$@ o %3$@", "fr": "%1$@, %2$@ ou %3$@", "ja": "%1$@、%2$@、%3$@", "ko": "%1$@, %2$@ 또는 %3$@", "pt-BR": "%1$@, %2$@ ou %3$@"]),
        MagicKeyCatalogRow(key: "“%@” can't be used. Type a symbol, for example %@.", chinese: "「%@」不能用。请输入符号，如 %@。", translations: ["zh-Hant": "「%1$@」不能用。請輸入符號，如 %2$@。", "de": "„%1$@“ geht nicht. Tippe ein Symbol, etwa %2$@.", "es": "«%1$@» no se puede usar. Escribe un símbolo, como %2$@.", "fr": "«\u{00A0}%1$@\u{00A0}» ne peut pas servir. Tapez un symbole, comme %2$@.", "ja": "「%1$@」は使えません。記号を入力してください（例：%2$@）。", "ko": "“%1$@”은(는) 쓸 수 없습니다. 기호를 입력하세요. 예: %2$@", "pt-BR": "“%1$@” não pode ser usado. Digite um símbolo, como %2$@."]),
        MagicKeyCatalogRow(key: "“%@” is needed for typing. Type another symbol, for example %@.", chinese: "「%@」打字时要用。请输入别的符号，如 %@。", translations: ["zh-Hant": "「%1$@」打字時要用。請輸入別的符號，如 %2$@。", "de": "„%1$@“ dient zum Tippen. Tippe ein anderes Symbol, etwa %2$@.", "es": "«%1$@» se necesita para escribir. Escribe otro símbolo, como %2$@.", "fr": "«\u{00A0}%1$@\u{00A0}» sert à la saisie. Tapez un autre symbole, comme %2$@.", "ja": "「%1$@」は入力に使います。別の記号を入力してください（例：%2$@）。", "ko": "“%1$@”은(는) 입력에 필요합니다. 다른 기호를 입력하세요. 예: %2$@", "pt-BR": "“%1$@” é necessário para digitar. Digite outro símbolo, como %2$@."]),
        MagicKeyCatalogRow(key: "“%@” can't be used any more. Type another symbol, for example %@.", chinese: "「%@」不能再用了。请输入别的符号，如 %@。", translations: ["zh-Hant": "「%1$@」不能再用了。請輸入別的符號，如 %2$@。", "de": "„%1$@“ geht nicht mehr. Tippe ein anderes Symbol, etwa %2$@.", "es": "«%1$@» ya no se puede usar. Escribe otro símbolo, como %2$@.", "fr": "«\u{00A0}%1$@\u{00A0}» ne peut plus servir. Tapez un autre symbole, comme %2$@.", "ja": "「%1$@」はもう使えません。別の記号を入力してください（例：%2$@）。", "ko": "“%1$@”은(는) 더 이상 쓸 수 없습니다. 다른 기호를 입력하세요. 예: %2$@", "pt-BR": "“%1$@” não pode mais ser usado. Digite outro símbolo, como %2$@."]),
        MagicKeyCatalogRow(key: "A single key can't be used: add a modifier.", chinese: "单个键不能用，要加修饰键。", translations: ["zh-Hant": "單個鍵不能用，要加修飾鍵。", "de": "Eine Taste allein geht nicht: Nimm eine Sondertaste dazu.", "es": "Una sola tecla no sirve: añade una tecla modificadora.", "fr": "Une touche seule ne suffit pas\u{00A0}: ajoutez un modificateur.", "ja": "修飾キーなしでは使えません。", "ko": "키 하나만으로는 쓸 수 없습니다. 보조 키를 더하세요.", "pt-BR": "Uma tecla só não serve: adicione um modificador."]),
        MagicKeyCatalogRow(key: "Hold one modifier and press one key.", chinese: "要按住一个修饰键再按一个键。", translations: ["zh-Hant": "要按住一個修飾鍵再按一個鍵。", "de": "Halte eine Sondertaste gedrückt und drücke eine Taste.", "es": "Mantén una tecla modificadora y pulsa otra.", "fr": "Maintenez une touche de modification, puis une autre.", "ja": "修飾キーを押しながら、キーを1つ押します。", "ko": "보조 키 하나를 누른 채 키 하나를 누르세요.", "pt-BR": "Segure uma tecla modificadora e pressione outra."]),
        MagicKeyCatalogRow(key: "%@ has more than one modifier: use one.", chinese: "%@ 的修饰键多了，只能用一个。", translations: ["zh-Hant": "%@ 的修飾鍵多了，只能用一個。", "de": "%@ hat mehr als eine Sondertaste: Nimm nur eine.", "es": "%@ tiene demasiados modificadores: usa solo uno.", "fr": "%@ a trop de modificateurs\u{00A0}: gardez-en un.", "ja": "%@ は修飾キーを1つだけにしてください。", "ko": "%@에는 보조 키가 너무 많습니다. 하나만 쓰세요.", "pt-BR": "%@ tem modificadores demais: use só um."]),
    ]

    static let servedKeys: Set<String> = Set(rows.map(\.key)).union(MagicKeyRoundSevenCatalogData.rows.map(\.key)).union(MagicKeyRoundTenCatalogData.rows.map(\.key))
        .union([hintKey])

    static let hintKey = "%@ may use %@."

    static func hint(_ name: String, language: String, shown: String = "⌥␣") -> String {
        let template = CatalogLookupForTests.tables[language]?[hintKey] ?? ""
        return MagicKeyRoundTenCatalogData.filled(template, name, shown)
    }

    static let replacedKeys = [
        "%@ is used in text fields and terminals.",
        "Use anyway turns that %@ shortcut off.",
        "Change it in %@, or pick another.",
        "%@ still works at line start.",
        "Click Change.",
        "Nothing reached AllInOneIME: if you pressed a key with %@, another app takes that combination first.",
        "Saved, but %@'s %@ couldn't be turned off: turn it off in System Settings → Keyboard → Keyboard Shortcuts.",
        "Try %@.",
        "%@ uses %@. Change it in %@, or pick another.",
        "Nothing arrived: another app took that %@ combination first.",
        "Saved, but %@ still uses %@.",
    ]
}

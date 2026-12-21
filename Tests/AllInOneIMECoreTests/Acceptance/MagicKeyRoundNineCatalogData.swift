import Foundation

enum MagicKeyRoundNineCatalogData {
    static let changedRows: [MagicKeyCatalogRow] = [
        MagicKeyCatalogRow(key: "%@ at line start works too", chinese: "也可在行首输入 %@", translations: ["zh-Hant": "也可在行首輸入 %@"]),
        MagicKeyCatalogRow(key: "At line start, %@ still works.", chinese: "仍可在行首输入 %@。", translations: ["zh-Hant": "仍可在行首輸入 %@。"]),
        MagicKeyCatalogRow(key: "%@ uses %@.", chinese: nil, translations: ["zh-Hant": "%1$@佔用了 %2$@。"]),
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

import Foundation

enum MagicKeyRoundNineCatalogData {
    static let changedRows: [MagicKeyCatalogRow] = [
        MagicKeyCatalogRow(key: "%@ uses %@.", chinese: nil, translations: ["zh-Hant": "%1$@佔用了 %2$@。"]),
        MagicKeyCatalogRow(key: "%@ uses %@, so the magic key doesn't work. Click Change.", chinese: nil, translations: ["zh-Hant": "%1$@佔用了 %2$@，魔法鍵現在不能用。請點「更換」。"]),
    ]

    static let deletedKeys = [
        "%@ at line start works too",
        "At line start, %@ still works.",
        "Try %@.",
        "Nothing arrived: another app took that %@ combination first.",
        "Saved, but %@ still uses %@.",
        "Saved. %@ works once %@ lets go of it: in %@, %@.",
        "Saved. Turn it off in System Settings → Keyboard → Keyboard Shortcuts, and %@ works.",
        "Saved. %@ works once the app that takes it lets go of it.",
    ]
}

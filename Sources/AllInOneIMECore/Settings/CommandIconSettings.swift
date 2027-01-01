import Foundation

public typealias CommandGlyph = @Sendable (_ symbol: String) -> String?

extension SettingsSchema {
    static func commandSchema(_ terms: PlatformTerms, icon glyph: CommandGlyph?) -> [Field] {
        let fields = commandSchema(terms), about = fields.prefix { $0.id != "prompt" }
        return about + commandIconFields(glyph) + fields.dropFirst(about.count)
    }

    static func commandIconFields(_ glyph: CommandGlyph?) -> [Field] {
        let byDefault = Choice(value: .null, label: tr("默认", "Default", key: "choice.default"))
        var icon = Field(
            id: "icon", kind: .text, label: tr("图标", "Icon", key: "commandIcon.icon"),
            help: glyph == nil
                ? tr(
                    "SF Symbols 里的名字（比如 terminal、globe），或者一个 emoji；不填就是这类命令的图标。",
                    "An SF Symbols name (terminal, globe …) or one emoji; empty, the icon of its kind.") : nil)
        (icon.optional, icon.platforms) = (true, glyph == nil ? [.mac] : nil)
        icon.choices = [byDefault] + (glyph.map(drawn) ?? IconToken.commandSymbols.map { Choice(value: .string($0), label: $0) })
        if glyph != nil { icon.placeholder = tr("或者一个 emoji", "or one emoji") }
        var color = Field(id: "color", kind: .choice, label: tr("颜色", "Color", key: "commandIcon.color"))
        (color.optional, color.platforms) = (true, glyph == nil ? [.mac] : nil)
        color.choices =
            [byDefault]
            + IconToken.Color.names.compactMap { name in
                IconToken.Color.named(name).map { Choice(value: .string(name), label: UIText.name($0)) }
            }
        return [icon, color]
    }

    private static func drawn(by glyph: CommandGlyph) -> [Choice] {
        var drawn: Set<String> = []
        return IconToken.commandSymbols.compactMap { name in
            guard let picture = glyph(name), drawn.insert(picture).inserted else { return nil }
            return Choice(value: .string(name), label: name.replacingOccurrences(of: ".", with: " "), note: picture)
        }
    }
}

extension SettingsService {
    public var commandGlyph: CommandGlyph? {
        get { hooks.withLock { $0.commandGlyph } }
        set { hooks.withLock { $0.commandGlyph = newValue } }
    }
}

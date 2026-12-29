import Foundation

public struct IconToken: Equatable, Sendable {
    public enum Builtin: String, CaseIterable, Sendable {
        case improve, translate, question, reply, agent, open, note, reminder, javascript, tasks
        case settings, message, reportIssue, stats, lockKeyboard, command
        case plugin, link, prompt, run, terminal, snippet
        case scriptInsert, scriptShow, scriptList, scriptSilent, scriptBackground, scriptStatus
        case done, working, needsYou
        case image

        public var appleSymbol: String {
            switch self {
            case .improve: return "wand.and.stars"
            case .translate: return "translate"
            case .question: return "questionmark.bubble.fill"
            case .reply: return "arrowshape.turn.up.left.fill"
            case .agent: return "sparkles"
            case .open: return "magnifyingglass"
            case .note: return "note.text"
            case .reminder: return "bell.fill"
            case .run: return "chevron.left.forwardslash.chevron.right"
            case .javascript: return "curlybraces"
            case .tasks: return "checklist"
            case .settings: return "gearshape.fill"
            case .message: return "message.fill"
            case .reportIssue: return "exclamationmark.bubble.fill"
            case .stats: return "chart.bar.fill"
            case .lockKeyboard: return "keyboard.fill"
            case .command: return "command"
            case .plugin: return "puzzlepiece.extension.fill"
            case .link: return "link"
            case .prompt: return "text.bubble.fill"
            case .terminal: return "apple.terminal.fill"
            case .snippet: return "text.insert"
            case .image: return "photo"
            case .scriptInsert: return "text.cursor"
            case .scriptShow: return "text.alignleft"
            case .scriptList: return "list.bullet"
            case .scriptSilent: return "bolt.fill"
            case .scriptBackground: return "clock.arrow.circlepath"
            case .scriptStatus: return "gauge.with.dots.needle.33percent"
            case .done: return "checkmark"
            case .working: return "hourglass"
            case .needsYou: return "exclamationmark"
            }
        }
    }

    public enum Glyph: Equatable, Sendable {
        case builtin(Builtin)
        case symbol(String, fallback: Builtin)
        case emoji(String, fallback: Builtin)
        case image(path: String, fallback: Builtin)
        case item(path: String, fallback: Builtin)
    }

    public enum Color: Equatable, Sendable {
        case red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown, gray
        case grayscale(Double)
        case rgb(red: UInt8, green: UInt8, blue: UInt8)

        public static func named(_ name: String?) -> Color? {
            guard let name = name?.trimmingCharacters(in: .whitespaces).lowercased(), !name.isEmpty else { return nil }
            if name.hasPrefix("#"), name.count == 7, let value = Int(name.dropFirst(), radix: 16) {
                return .rgb(red: UInt8((value >> 16) & 0xFF), green: UInt8((value >> 8) & 0xFF), blue: UInt8(value & 0xFF))
            }
            return byName[name.hasPrefix("system") ? String(name.dropFirst(6)) : name]
        }

        public static let names = [
            "red", "orange", "yellow", "green", "mint", "teal", "cyan", "blue", "indigo", "purple", "pink",
            "brown", "gray",
        ]

        private static let byName: [String: Color] = [
            "red": .red, "orange": .orange, "yellow": .yellow, "green": .green,
            "mint": .mint, "teal": .teal, "cyan": .cyan, "blue": .blue,
            "indigo": .indigo, "purple": .purple, "pink": .pink, "brown": .brown,
            "gray": .gray, "grey": .gray, "black": .grayscale(0.15),
        ]
    }

    public var glyph: Glyph
    public var color: Color

    public init(_ glyph: Glyph, color: Color) {
        self.glyph = glyph
        self.color = color
    }

    public init(_ builtin: Builtin, color: Color) { self.init(.builtin(builtin), color: color) }

    public var fallback: Builtin {
        switch glyph {
        case let .builtin(builtin): return builtin
        case let .symbol(_, fallback), let .emoji(_, fallback), let .image(_, fallback), let .item(_, fallback): return fallback
        }
    }
}

extension IconToken {
    public static func command(_ command: Command) -> IconToken {
        if let plugin = command.plugin { return Self.plugin(plugin) }
        if let custom = command.custom { return Self.custom(custom) }
        if let script = command.script { return Self.script(script) }
        if let preset = command.preset {
            return preset == .improve ? IconToken(.improve, color: .purple) : IconToken(.translate, color: .blue)
        }
        switch command {
        case .question: return IconToken(.question, color: .blue)
        case .reply: return IconToken(.reply, color: .green)
        case .agent: return IconToken(.agent, color: .orange)
        case .open: return IconToken(.open, color: .gray)
        case .note: return IconToken(.note, color: .yellow)
        case .reminder: return IconToken(.reminder, color: .red)
        case .js: return IconToken(.javascript, color: .yellow)
        case .tasks: return IconToken(.tasks, color: .green)
        case .settings: return IconToken(.settings, color: .gray)
        case .imessage: return IconToken(.message, color: .green)
        case .reportIssue: return IconToken(.reportIssue, color: .orange)
        case .stats: return IconToken(.stats, color: .orange)
        case .lockKeyboard: return IconToken(.lockKeyboard, color: .teal)
        default: return IconToken(.command, color: .gray)
        }
    }

    public static func item(_ result: SearchResult) -> IconToken? {
        result.webURL != nil ? nil : IconToken(.item(path: result.path, fallback: .open), color: .gray)
    }

    public static func plugin(_ plugin: InstalledPlugin) -> IconToken {
        let kind: Builtin = plugin.manifest.type == .link ? .link : .plugin
        return IconToken(
            plugin.manifest.icon.map { .symbol($0, fallback: kind) } ?? .builtin(kind),
            color: Color.named(plugin.manifest.color) ?? .pink)
    }

    public static func script(_ script: ScriptCommand) -> IconToken {
        let color: Color = script.source == .raycast ? .red : .teal
        let kind: Builtin =
            script.background
            ? .scriptBackground
            : script.status != nil
                ? .scriptStatus
                : {
                    switch script.output {
                    case .insert: return .scriptInsert
                    case .show: return .scriptShow
                    case .list: return .scriptList
                    case .silent: return .scriptSilent
                    }
                }()
        switch script.icon {
        case let .emoji(emoji)?: return IconToken(.emoji(emoji, fallback: kind), color: color)
        case let .image(url)?: return IconToken(.image(path: url.path, fallback: kind), color: color)
        case let .symbol(name)?: return IconToken(.symbol(name, fallback: kind), color: color)
        case nil: return IconToken(kind, color: color)
        }
    }

    public static let commandSymbols = [
        "terminal", "doc.text", "globe", "link", "bolt", "star", "envelope", "calendar", "checklist", "magnifyingglass",
        "wand.and.stars", "text.bubble",
        "sparkles", "lightbulb", "book", "bookmark", "tag", "flag", "bell", "pin", "paperclip", "folder", "tray", "archivebox",
        "doc", "doc.on.clipboard", "list.bullet", "note.text", "pencil", "highlighter", "scissors", "quote.bubble",
        "bubble.left", "message", "phone", "video", "person", "person.2", "house", "building.2", "briefcase", "cart",
        "creditcard", "dollarsign.circle", "chart.bar", "chart.pie", "clock", "timer", "alarm", "hourglass", "map",
        "location", "airplane", "car", "tram", "cloud", "sun.max", "moon", "flame", "leaf", "heart", "hand.thumbsup",
        "face.smiling", "gift", "graduationcap", "camera", "photo", "music.note", "mic", "speaker.wave.2", "film", "gamecontroller",
        "paintbrush", "paintpalette", "hammer", "wrench.and.screwdriver", "gearshape", "slider.horizontal.3", "cpu", "memorychip",
        "desktopcomputer", "laptopcomputer", "keyboard", "printer", "network", "server.rack", "externaldrive", "lock",
        "key", "shield", "eye", "number", "textformat", "character.book.closed", "translate", "function", "sum",
        "percent", "plus.forwardslash.minus", "curlybraces", "chevron.left.forwardslash.chevron.right", "command",
        "arrow.right", "arrow.triangle.2.circlepath", "arrow.up.right.square", "square.and.arrow.up", "paperplane",
        "tray.and.arrow.down", "trash", "checkmark.circle", "xmark.circle", "exclamationmark.triangle", "questionmark.circle",
        "info.circle", "ant", "ladybug", "puzzlepiece", "cube", "shippingbox", "atom", "brain", "stethoscope", "pills",
        "cross.case", "fork.knife", "cup.and.saucer", "pawprint", "tortoise", "hare", "dice", "die.face.5",
    ]

    public static func isEmoji(_ icon: String) -> Bool {
        guard icon.count == 1, let first = icon.unicodeScalars.first else { return false }
        let scalars = icon.unicodeScalars
        return scalars.contains { $0.properties.isEmojiPresentation }
            || (first.properties.isEmoji && (!first.isASCII || scalars.contains("\u{FE0F}")))
    }

    public static func custom(_ custom: CustomCommand) -> IconToken {
        let (kind, fallback): (Builtin, Color)
        switch custom.type {
        case .prompt: (kind, fallback) = (.prompt, .indigo)
        case .run: (kind, fallback) = (.run, .brown)
        case .terminal: (kind, fallback) = (.terminal, .grayscale(0.25))
        case .link: (kind, fallback) = (.link, .blue)
        case .snippet: (kind, fallback) = (.snippet, .mint)
        case .suggestions: (kind, fallback) = (.scriptList, .orange)
        }
        let glyph: Glyph = custom.icon.map { isEmoji($0) ? .emoji($0, fallback: kind) : .symbol($0, fallback: kind) } ?? .builtin(kind)
        return IconToken(glyph, color: Color.named(custom.color) ?? fallback)
    }

    public static let cutShort = IconToken(.symbol("xmark", fallback: .needsYou), color: .red)

    public static func progress(_ progress: AgentSession.Progress) -> IconToken {
        switch progress {
        case .done: return IconToken(.done, color: .green)
        case .working: return IconToken(.working, color: .orange)
        case .needsYou: return IconToken(.needsYou, color: .yellow)
        }
    }
}

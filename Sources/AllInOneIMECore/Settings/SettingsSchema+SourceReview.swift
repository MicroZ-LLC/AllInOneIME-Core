import Foundation

extension SettingsSchema {
    mutating func draftField(_ fields: inout [Field], _ sources: SourceSettings) {
        guard let draft = sources.draft else { return }
        let url = draft.source.url, id = Self.sourceDraftField
        var field = Field(id: id, kind: .items, label: url)
        switch draft.step {
        case .cloning:
            field.kind = .button
            field.label = tr("正在用你的 git 克隆 \(url)…", "Cloning \(url) with your git…")
            (field.running, field.actions) = (true, [SettingsAction.cancel])
        case let .failed(error):
            field.help = [SourceText.gitHint(url), draft.source.authHint].compactMap { $0 }.joined(separator: "\n")
            (field.status, field.actions, field.items) = (SourceText.describe(error), [SettingsAction.retry, SourceAction.dismiss], [])
        case let .pick(clone):
            field.help = tr("这个仓库里有好几个扩展包，用哪一个？", "The repository has several bundles. Which one?")
            field.items = clone.bundles.map { folder in
                let title = folder.isEmpty ? tr("（仓库根目录）", "(the repository's root)") : folder
                return SettingsDocument.Item(id: folder, title: title, actions: [SourceAction.choose])
            }
            field.actions = [SourceAction.dismiss]
        case let .review(_, review):
            (field.label, field.help) = (SourceText.unsigned(url), SourceText.origin(review))
            field.items = SourceText.contents(review, prefix: config.commandPrefix).enumerated().map { index, line in
                SettingsDocument.Item(
                    id: String(index), title: line.title, detail: line.detail,
                    value: line.warns ? .object(["status": .string("warning")]) : nil,
                    actions: [])
            }
            field.actions = (review.bundle == nil ? [] : [SourceAction.enable]) + [SourceAction.dismiss]
        }
        add(field, to: &fields)
        let (store, digests) = (store, sha256)
        handlers[id] = { action in
            switch action.name {
            case SourceAction.choose: sources.choose(action.item ?? "")
            case SettingsAction.retry: sources.review(draft.source)
            case SourceAction.enable:
                if let error = sources.enable(in: store, sha256: digests) {
                    return .failure(SettingsProblem(.failed, field: id, message: SourceText.describe(error)))
                }
            default: sources.dismiss()
            }
            return .success(SettingsActionOutcome())
        }
    }
}

enum SourceText {
    struct Line {
        var title: String, detail: String? = nil, warns = false
    }

    static var busy: String { tr("这个来源正在处理别的事，稍后再试。", "This source is busy with something else; try again in a moment.") }

    static var changedMeanwhile: String {
        tr("扩展包里的文件在这期间改过，所以没有动它；请再试一次。", "Its files changed meanwhile, so nothing was touched; try again.")
    }

    static var notItsOwnClone: String {
        tr("它的文件夹不是独立的克隆，不能直接更新：请重新克隆。", "Its folder isn't a clone of its own, so it can't simply update: re-clone it.")
    }

    static func unsigned(_ url: String) -> String {
        tr("这个来源没有签名：会运行来自 \(url) 的程序", "This source isn't signed: it will run programs from \(url).")
    }

    static func gitHint(_ url: String) -> String {
        tr(
            "这里用的是你自己的 git 和 SSH 设置；先在终端里确认 git ls-remote \(url) 能用。",
            "This uses your own git and SSH setup; check that git ls-remote \(url) works in Terminal.")
    }

    static func updates(_ count: Int) -> String { count == 1 ? tr("有 1 个更新", "1 update") : tr("有 \(count) 个更新", "\(count) updates") }

    private static func ago(_ date: Date) -> String {
        RelativeTime.ago(date, now: Platform.current.clock.now, language: UIText.language, style: .short)
    }

    private static func commit(_ sha: String?, _ date: Date?) -> String {
        [sha.map { String($0.prefix(7)) }, date.map(ago)].compactMap { $0 }.joined(separator: " · ")
    }

    static func detail(_ source: ExtensionSource, _ status: ExtensionSourceStatus?, trusted: Bool, enabled: Bool) -> String {
        guard trusted, let status else { return tr("还没有检查并启用：它的命令不会加载", "Not reviewed and enabled yet: its commands don't load") }
        var parts = [commit(status.commit, status.commitDate)]
        if let pin = source.pin {
            parts.append(tr("固定在 \(pin)", "pinned to \(pin)"))
        } else {
            parts.append(source.branch ?? status.branch ?? "")
            parts.append(status.checked.map { tr("检查于 \(ago($0))", "checked \(ago($0))") } ?? tr("还没检查过", "not checked yet"))
            if !source.autoCheck { parts.append(tr("不自动检查", "not checked automatically")) }
        }
        if !enabled { parts.append(tr("没有启用", "not enabled")) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    static func commits(_ status: ExtensionSourceStatus) -> [String] {
        guard !status.updates.isEmpty else { return [] }
        let shown = status.updates.prefix(5).map { commit in
            "\(commit.shortSHA) \(commit.subject) — \(commit.author)" + (commit.date.map { ", " + ago($0) } ?? "")
        }
        let rest = status.updates.count - shown.count
        return [updates(status.updates.count)] + shown + (rest > 0 ? [tr("还有 \(rest) 个", "and \(rest) more")] : [])
            + (status.fastForward ? [] : [describe(ExtensionSourceError.notFastForward)])
    }

    static func origin(_ review: ExtensionSourceReview) -> String {
        let place = review.path.isEmpty ? nil : "(\(review.path))"
        return [place, commit(review.commit, review.commitDate)].compactMap { $0 }.joined(separator: " ")
    }

    static func contents(_ review: ExtensionSourceReview, prefix: String) -> [Line] {
        let manifest = URL(fileURLWithPath: review.path.isEmpty ? "" : review.path).appendingPathComponent(ExtensionBundle.manifestName)
        var lines: [Line] = []
        if let bundle = review.bundle {
            let about = [bundle.name, bundle.version, bundle.author].compactMap { $0 }.joined(separator: " · ")
            lines.append(Line(title: bundle.title, detail: [about, bundle.description].compactMap { $0 }.joined(separator: "\n")))
        } else {
            let why = review.problem.map { UIText.describe($0, file: manifest) } ?? ""
            lines.append(Line(title: tr("这个扩展包加载不了：", "This bundle can't be loaded: ") + why, warns: true))
        }
        lines += review.commands.map { line($0, prefix: prefix) }
        lines += review.snippets.map { snippet in
            let hidden = snippet.hidden.map { UIText.describe($0, file: manifest) }
            let detail = [snippet.text, hidden].compactMap { $0 }.joined(separator: "\n")
            return Line(title: "\(prefix)\(snippet.name) · " + tr("插入文字", "Insert text"), detail: detail)
        }
        lines += review.skipped.map { skipped in
            let (name, why) = (skipped.file.lastPathComponent, UIText.describe(skipped.problem, file: skipped.file))
            return Line(title: tr("没有加载 \(name)：", "Not loaded, \(name): ") + why, warns: true)
        }
        if !review.preferences.isEmpty {
            let names = review.preferences.map { $0.title + ($0.required ? tr("，必填", ", required") : "") }
            lines.append(Line(title: tr("偏好设置", "Preferences"), detail: names.joined(separator: "\n")))
        }
        return lines
    }

    private static func line(_ command: ExtensionSourceReview.Command, prefix: String) -> Line {
        let kind = output(command.output) + (command.background ? tr("，后台", ", background") : "")
        let detail = [
            command.description, tr("运行：", "Runs: ") + command.program,
            command.status.map { tr("状态行运行：", "Status line runs: ") + $0 },
            command.hidden.map { UIText.describe($0, file: URL(fileURLWithPath: command.program)) },
            command.leavesRepository.map { tr("它的脚本是指向仓库外面的链接：\($0)", "Its script is a link out of the repository: \($0)") },
        ]
        return Line(
            title: "\(prefix)\(command.name) · \(command.title) · \(kind)", detail: detail.compactMap { $0 }.joined(separator: "\n"),
            warns: command.leavesRepository != nil)
    }

    private static func output(_ output: ScriptCommand.Output) -> String {
        switch output {
        case .insert: return tr("上屏", "inserts")
        case .show: return tr("显示", "shows")
        case .list: return tr("列表", "lists")
        case .silent: return tr("静默", "silent")
        }
    }

    static func describe(_ trouble: SourceSettings.Trouble) -> String {
        switch trouble {
        case let .pin(error): return tr("没有改固定：", "The pin wasn't changed: ") + describe(error)
        case let .status(error): return tr("没能保存来源的状态：", "The source's state couldn't be saved: ") + describe(error)
        case let .trash(why, folder):
            return tr(
                "来源已移除，但克隆没能删掉（\(why)），它还在 \(folder)",
                "The source is removed, but its clone couldn't be deleted (\(why)); it's still at \(folder)")
        }
    }
}

extension SourceText {
    static func describe(_ error: any Error) -> String {
        if let problem = error as? SettingsProblem { return problem.message }
        guard let error = error as? ExtensionSourceError else { return error.localizedDescription }
        switch error {
        case let .invalidURL(url):
            return tr(
                "不是 Git 地址（ssh://、https:// 或 file://）：\(url)", "Not a Git address (ssh://, https:// or file://): \(url)")
        case .notHTTPS: return tr("不用明文的 http://：请用 https:// 或 ssh。", "Plain http:// isn't used: use https:// or ssh.")
        case .gitNotInstalled: return noGit
        case let .git(message): return message
        case let .timedOut(seconds):
            let limit = Int(seconds)
            return tr("git 在 \(limit) 秒内没有完成。", "git didn't finish within \(limit) seconds.")
        case let .noBundle(path):
            return path.map { tr("\($0) 里没有 extension.json。", "\($0) has no extension.json.") }
                ?? tr("这个仓库里没有 extension.json。", "The repository has no extension.json.")
        case .severalBundles: return tr("有好几个扩展包，选一个。", "There are several bundles: pick one.")
        case .alreadyAdded: return tr("这个来源已经加过了。", "This source is already added.")
        case .notAdded: return tr("没有这个来源。", "No such source is added.")
        case .notTrusted: return tr("还没有检查并启用。", "Not reviewed and enabled yet.")
        default: return describeClone(error)
        }
    }

    private static func describeClone(_ error: ExtensionSourceError) -> String {
        switch error {
        case .notFastForward:
            return tr(
                "仓库的历史变了（强制推送），不能直接更新：重新克隆，并重新检查一遍。",
                "The repository's history changed (a force push), so it can't simply update: re-clone it and review it again.")
        case let .invalidRef(ref): return tr("不是有效的分支、标签或提交名：\(ref)", "Not a valid branch, tag or commit name: \(ref)")
        case .credentialsInURL:
            return tr(
                "地址里不要写用户名、密码或令牌：交给 git 的凭据助手保存（git help credential）。",
                "Don't put a user name, password or token in the address: let git's credential helper keep them (git help credential).")
        case let .outsideClone(path): return tr("\(path) 指向仓库外面。", "\(path) leads out of the repository.")
        case let .folderTaken(folder, other):
            return tr(
                "它的文件夹 \(folder) 已经是另一个来源（\(other)）的了：先移除那个来源。",
                "Its folder, \(folder), is already another source's (\(other)): remove that source first.")
        default: return error.localizedDescription
        }
    }

    private static var noGit: String {
        guard Platform.current.terms.device == .mac else {
            return tr("这台电脑上没有 git：先从 git-scm.com 安装。", "git isn't installed: get it from git-scm.com first.")
        }
        return tr(
            "git 需要命令行开发工具：在终端里运行 xcode-select --install。", "git needs the Command Line Tools: run xcode-select --install in Terminal.")
    }
}

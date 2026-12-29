import Foundation

enum BuiltinSearchWords {
    static let most = 2
    private static let shortestQuery = 2

    static let byLanguage: [String: [String: [String]]] = [
        "en": [
            "improve": ["polish", "rewrite", "grammar", "proofread"],
            "translate": ["translate", "translation", "translator"],
            "question": ["ask", "question", "chat"],
            "agent": ["agent", "coding"],
            "open": ["open", "find", "file", "folder", "launch"],
            "reply": ["reply", "respond", "answer"],
            "note": ["note", "notes", "memo"],
            "reminder": ["reminder", "remind", "todo"],
            "js": ["javascript", "script", "calculate", "calculator"],
            "tasks": ["tasks", "background"],
            "settings": ["settings", "preferences", "options"],
            "imessage": ["imessage", "message", "sms"],
            "reportissue": ["report", "issue", "bug", "feedback"],
            "stats": ["stats", "statistics", "usage"],
            "lockkeyboard": ["lock keyboard", "keyboard lock", "clean keyboard"],
        ],
        "zh-Hans": [
            "improve": ["润色", "改写", "语法", "校对"],
            "translate": ["翻译"],
            "question": ["提问", "问答", "聊天"],
            "agent": ["智能体", "编程", "代理"],
            "open": ["打开", "查找", "文件", "文件夹", "启动"],
            "reply": ["回复", "回信"],
            "note": ["笔记", "备忘录"],
            "reminder": ["提醒", "提醒事项", "待办"],
            "js": ["脚本", "计算", "计算器"],
            "tasks": ["任务", "后台"],
            "settings": ["设置", "偏好"],
            "imessage": ["信息", "短信", "消息"],
            "reportissue": ["报告问题", "反馈"],
            "stats": ["统计", "用量"],
            "lockkeyboard": ["锁住键盘", "锁键盘", "擦键盘"],
        ],
        "zh-Hant": [
            "improve": ["潤飾", "改寫", "語法", "校對"],
            "translate": ["翻譯"],
            "question": ["提問", "問答", "聊天"],
            "agent": ["智慧體", "編程", "代理"],
            "open": ["打開", "開啟", "尋找", "檔案", "資料夾", "啟動"],
            "reply": ["回覆", "回信"],
            "note": ["筆記", "備忘錄"],
            "reminder": ["提醒", "提醒事項", "待辦"],
            "js": ["腳本", "指令碼", "計算", "計算機"],
            "tasks": ["任務", "背景"],
            "settings": ["設定", "偏好"],
            "imessage": ["訊息", "簡訊"],
            "reportissue": ["回報問題", "意見回饋"],
            "stats": ["統計", "用量"],
            "lockkeyboard": ["鎖住鍵盤", "鎖鍵盤", "擦鍵盤"],
        ],
    ]

    static func matching(_ query: String) -> [String] {
        var needle = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if needle.hasPrefix("@") { needle.removeFirst() }
        guard needle.count >= shortestQuery else { return [] }
        let anywhere = !needle.allSatisfy(\.isASCII)
        let ranked = Command.builtins.map(\.name).compactMap { name -> (name: String, exact: Bool)? in
            let words = [name] + byLanguage.values.flatMap { $0[name] ?? [] }
            guard words.contains(where: { anywhere ? $0.contains(needle) : $0.hasPrefix(needle) }) else { return nil }
            return (name, words.contains(needle))
        }
        return Array((ranked.filter(\.exact) + ranked.filter { !$0.exact }).map(\.name).prefix(most))
    }
}

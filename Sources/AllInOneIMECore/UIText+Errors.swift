import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol InterfaceDescribedError: Error {
    var interfaceDescription: String? { get }
}

extension UIText {
    public static func describe(_ error: Error) -> String {
        if let error = error as? AWSCredentialError { return error.shortMessage(language: language) }
        if let error = error as? AIConfigService.TooLong { return error.line(language: language, describe: { describe($0) }) }
        if let error = error as? CommandPipelineError, case let .inner(name, underlying) = error {
            return commandPrefix + name + tr("：", ": ") + underlying
        }
        if let error = error as? NoteError { return error.message(language: language) }
        if let error = error as? InterfaceDescribedError, let text = error.interfaceDescription { return text }
        if let error = error as? MessageSendError {
            switch error {
            case .notPermitted:
                return tr(
                    "没有控制「信息」的权限：系统设置 → 隐私与安全性 → 自动化 → AllInOneIME → 打开「信息」",
                    "Not allowed to control Messages: System Settings → Privacy & Security → Automation → AllInOneIME → turn on Messages")
            case .appMissing: return tr("这台 Mac 上没有「信息」App", "The Messages app isn't on this Mac")
            case let .failed(code):
                return tr(
                    "「信息」没有发出去（错误 \(code)）：看看「信息」里是否登录了 iMessage，号码 / 邮箱是否正确",
                    "Messages didn't send it (error \(code)): check that iMessage is signed in and the number or email is right")
            }
        }
        if let error = error as? CommandRunner.RunError {
            switch error {
            case let .notFound(program): return tr("找不到程序 \(program)", "Program not found: \(program)")
            case let .failed(status, message):
                return message.isEmpty ? tr("程序出错（退出码 \(status)）", "The program failed (exit status \(status))") : message
            case let .timedOut(seconds):
                let n = Int(clamping: seconds)
                return tr("运行超过 \(n) 秒，已停止", "Stopped after \(n) seconds")
            case .tooMuchOutput: return tr("输出太多，已停止", "Stopped: too much output")
            }
        }
        if let error = error as? ProviderError {
            switch error {
            case let .missingKey(p):
                return tr("\(nameInErrors(p)) 还没有 API key：在设置里添上", "No API key for the \(nameInErrors(p)): add one in the settings")
            case let .missingModel(p): return tr("\(nameInErrors(p)) 还没有设置模型", "No model set for the \(nameInErrors(p))")
            case let .invalidBaseURL(url): return tr("Base URL 无效：\(url)", "Invalid base URL: \(url)")
            case let .insecureBaseURL(url):
                return Platform.current.terms.device == .mac
                    ? tr(
                        "不通过 http:// 发到互联网（只允许本机或局域网）：\(url)",
                        "Not sent over http:// to the internet (only to this Mac or the local network): \(url)")
                    : tr(
                        "不通过 http:// 发到互联网（只允许本机或局域网）：\(url)",
                        "Not sent over http:// to the internet (only to this PC or the local network): \(url)")
            case let .keyForAnotherHost(p, saved):
                return tr(
                    "\(nameInErrors(p)) 的 API key 是为 \(saved) 保存的，不会发给现在的 Base URL：请为它重新保存 key",
                    "The \(nameInErrors(p)) API key was saved for \(saved), not this base URL: save the key again for it")
            case let .shellKeyForAnotherHost(p, variable):
                return tr(
                    "$\(variable) 只发给 \(p.ownHost)，不会发给现在的 Base URL：请在设置里为这个服务保存 key",
                    "$\(variable) is sent only to \(p.ownHost), not this base URL: save a key for this service in the settings")
            case let .http(p, status, type, message): return "\(nameInErrors(p)) \(type ?? "HTTP \(status)")" + tr("：", ": ") + message
            case let .stream(p, type, message): return "\(nameInErrors(p)) \(type)" + tr("：", ": ") + message
            case .refused(.apple): return tr("Apple Intelligence 拒绝了这个请求", "Apple Intelligence declined this request")
            case .refused(.hosted): return tr("AI 拒绝了这个请求", "The AI declined this request")
            case let .refused(p): return tr("\(nameInErrors(p)) 拒绝了这个请求", "The \(nameInErrors(p)) declined this request")
            case let .invalidResponse(p, detail):
                return tr("\(nameInErrors(p)) 的响应无法解析：\(detail)", "Couldn't read the \(nameInErrors(p)) response: \(detail)")
            case .signedOut:
                return AppleModel.system.availability == .available
                    ? tr(
                        "请先在设置里登录 AllInOneIME 云，或者在设置 → AI 里改用 Apple 智能",
                        "Sign in to AllInOneIME Cloud in the settings, or switch to Apple Intelligence in Settings → AI")
                    : tr("请先在设置里登录 AllInOneIME 云，或者填自己的 API key", "Sign in to AllInOneIME Cloud in the settings, or add your own API key")
            case .quotaExhausted:
                return AppleModel.system.availability == .available
                    ? tr(
                        "今天的免费次数用完了：可以在设置里订阅、填自己的 API key，或者在设置 → AI 里改用 Apple 智能",
                        "No requests left today: subscribe or add your own API key in the settings, or switch to Apple Intelligence in Settings → AI"
                    )
                    : tr(
                        "今天的免费次数用完了：可以在设置里订阅，或者填自己的 API key",
                        "No requests left today: subscribe, or add your own API key in the settings")
            }
        }
        if let error = error as? AppleModelError { return describe(error) }
        if let error = error as? URLError, let words = describe(error) { return words }
        if chinese, let error = error as? PluginLibraryError { return chineseOnly(describeInChinese(error)) }
        guard !chinese else { return chineseOnly(chineseDescription(error)) }
        switch error {
        case let error as URLError: return error.localizedDescription
        case let AWSConfigError.profileNotFound(profile):
            return "AWS profile '\(profile)' not found (~/.aws/credentials, ~/.aws/config)"
        case let AWSConfigError.unsupportedProfile(profile, kind):
            return "AWS profile '\(profile)' uses \(kind); only static access keys are supported"
        case let AWSConfigError.missingKeys(profile):
            return "AWS profile '\(profile)' has no aws_access_key_id / aws_secret_access_key"
        case let BedrockError.invalidRegion(region): return "Invalid region: \(region)"
        case let BedrockError.http(status, type, message): return "Bedrock \(type ?? "HTTP \(status)"): \(message)"
        case let BedrockError.stream(type, message): return "Bedrock \(type): \(message)"
        case let BedrockError.invalidResponse(detail): return "Couldn't read the Bedrock response: \(detail)"
        case let ConfigError.malformed(path, detail): return "The config file is malformed (\(path)): \(detail)"
        default:
            return (error as? LocalizedError)?.errorDescription ?? "\(error)"
        }
    }

    private static func describe(_ error: URLError) -> String? {
        switch error.code {
        case .timedOut: return tr("请求超时", "The request timed out")
        case .notConnectedToInternet: return tr("网络连接失败", "No network connection")
        case .networkConnectionLost:
            return tr("连接中断，结果没有收完：请再试一次", "The connection was lost before the answer finished: try again")
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: return tr("无法连接 AI 服务", "Can't reach the AI service")
        #if canImport(FoundationNetworking)
        case .unknown, .badServerResponse:
            let detail = error.localizedDescription
            return tr("网络连接失败：\(detail)", "Network error: \(detail)")
        #endif
        default: return nil
        }
    }

    private static func nameInErrors(_ provider: Provider) -> String {
        provider == .hosted ? provider.displayName : name(provider)
    }

    private static func describeInChinese(_ error: PluginLibraryError) -> String {
        switch error {
        case let .unreachable(host): return "连不上 \(host)"
        case let .http(status, file): return "插件库返回 HTTP \(status)（\(file)）"
        case let .tooLarge(file): return "\(file) 太大"
        case .missingSignature: return "插件库的索引没有签名"
        case .badSignature: return "插件库的索引没有通过签名验证（可能正在更新，过几分钟再试）"
        case let .unsupportedSchema(schema): return "插件库需要更新版本的 AllInOneIME（索引格式 \(schema)）"
        case .malformedIndex: return "读不懂插件库的索引"
        case let .invalidName(name): return "插件名字不合规：\(name)"
        case let .invalidFile(file): return "插件里有不合规的文件：\(file)"
        case let .hashMismatch(file): return "\(file) 和签名的索引对不上；什么都没有改"
        case let .invalidManifest(detail): return "插件的 plugin.json 有问题：\(detail)"
        case let .incompatible(problem): return "这个插件不能用：\(problem)"
        case let .localPlugin(name): return "已经有一个叫 \(name) 的本地插件；先删除它才能装插件库里的"
        }
    }

    public static func describe(_ error: AppleModelError) -> String {
        if error == .contextExceeded {
            return tr(
                "内容太长，本机的 Apple Intelligence 处理不了（它的上下文很小）：缩短一些，或换一个 AI 服务",
                "Too long for Apple Intelligence on this Mac (its context is small): shorten the text or use another provider")
        }
        guard chinese else { return error.errorDescription ?? "\(error)" }
        return chineseOnly(describeInChinese(error))
    }

    private static func describeInChinese(_ error: AppleModelError) -> String {
        switch error {
        case let .unavailable(reason):
            switch reason {
            case .available: return ""
            case .unsupportedSystem: return "本机的 Apple Intelligence 需要 macOS 26 或更新的系统"
            case .deviceNotEligible: return "这台 Mac 不能运行 Apple Intelligence：请在设置里换一个 AI 服务"
            case .appleIntelligenceNotEnabled: return "Apple Intelligence 没有打开：在 系统设置 → Apple 智能与 Siri 里打开"
            case .modelNotReady: return "Apple Intelligence 还没准备好（模型可能还在下载）：稍后再试"
            }
        case .contextExceeded: return describe(error)
        case .unsupportedLanguage: return "本机的 Apple Intelligence 不支持这种语言：这种语言请换一个 AI 服务"
        case .busy: return "Apple Intelligence 正忙：稍后再试"
        case let .timedOut(seconds): return "Apple Intelligence \(Int(clamping: seconds, rounding: .towardZero)) 秒内没有回应"
        case let .failed(detail): return "Apple Intelligence：\(detail)"
        }
    }

    public static func chineseDescription(_ error: Error) -> String {
        if let error = error as? URLError {
            return $scopedLanguage.withValue("zh-Hans") { describe(error) } ?? error.localizedDescription
        }
        return (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    }
}

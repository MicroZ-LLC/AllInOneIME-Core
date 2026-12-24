import Foundation
#if !canImport(JavaScriptCore) && canImport(AllInOneIMEQuickJS)
import AllInOneIMEQuickJS
#endif

public struct Platform: Sendable {
    public var secrets: SecretStore
    public var scripts: any ScriptEngine
    public var onDeviceModel: any OnDeviceModel
    public var languages: any LanguageIdentifier
    public var dates: any DateDetector
    public var text: any TextRecognizer
    public var processes: any ProcessLauncher
    public var files: any FileOps
    public var defaults: any KeyValueStore
    public var clock: any WallClock
    public var terms: PlatformTerms
    public var userLanguages: any UserLanguages
    public var machineID: String?

    public init(secrets: SecretStore = Platform.systemSecrets, scripts: any ScriptEngine = Platform.systemScripts,
                onDeviceModel: any OnDeviceModel = Platform.systemOnDeviceModel,
                languages: any LanguageIdentifier = Platform.systemLanguages, dates: any DateDetector = Platform.systemDates,
                text: any TextRecognizer = Platform.systemText,
                processes: any ProcessLauncher = Platform.systemProcesses, files: any FileOps = SystemFileOps(),
                defaults: any KeyValueStore = Platform.systemDefaults, clock: any WallClock = SystemWallClock(),
                terms: PlatformTerms = Platform.systemTerms,
                userLanguages: any UserLanguages = Platform.systemUserLanguages) {
        self.secrets = secrets
        self.scripts = scripts
        self.onDeviceModel = onDeviceModel
        self.languages = languages
        self.dates = dates
        self.text = text
        self.processes = processes
        self.files = files
        self.defaults = defaults
        self.clock = clock
        self.terms = terms
        self.userLanguages = userLanguages
    }

    public static var current: Platform {
        get { override ?? installed.withLock { $0 } }
        set { installed.withLock { $0 = newValue } }
    }

    @TaskLocal public static var override: Platform?

    static let installed = Locked(initialState: Platform())
}

public typealias SecretStore = APIKeys.Keychain
public typealias OnDeviceModel = AppleModelBackend

extension Platform {
    public static var systemSecrets: SecretStore {
        #if canImport(Security)
        return .login
        #elseif os(Windows)
        return .credentialManager
        #else
        return .unavailable
        #endif
    }

    public static var systemScripts: any ScriptEngine {
        #if canImport(JavaScriptCore)
        return JavaScriptCoreEngine()
        #elseif canImport(AllInOneIMEQuickJS)
        return QuickJSEngine()
        #else
        return UnsupportedScriptEngine()
        #endif
    }

    public static var systemOnDeviceModel: any OnDeviceModel {
        #if canImport(FoundationModels)
        if #available(macOS 26, iOS 26, *) { return FoundationModelsBackend() }
        #endif
        return UnsupportedBackend()
    }

    public static var systemLanguages: any LanguageIdentifier {
        #if canImport(NaturalLanguage)
        return NaturalLanguageIdentifier()
        #else
        return HeuristicLanguageIdentifier()
        #endif
    }

    public static var systemDates: any DateDetector {
        #if canImport(Darwin)
        return DataDetectorDates()
        #else
        return RulesOnlyDateDetector()
        #endif
    }

    public static var systemText: any TextRecognizer {
        #if canImport(Vision)
        return VisionTextRecognizer()
        #else
        return UnsupportedTextRecognizer()
        #endif
    }

    public static var systemDefaults: any KeyValueStore {
        #if canImport(Darwin)
        return UserDefaultsStore()
        #else
        return MemoryKeyValueStore()
        #endif
    }

    public static var systemTerms: PlatformTerms {
        #if os(Windows)
        return .windows
        #else
        return .mac
        #endif
    }

    public static var systemProcesses: any ProcessLauncher {
        #if os(macOS) || os(Linux)
        return FoundationProcessLauncher()
        #elseif os(Windows)
        return WindowsProcessLauncher()
        #else
        return NoProcessLauncher()
        #endif
    }
}

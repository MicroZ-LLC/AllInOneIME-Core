#if canImport(Vision)
import CoreML
import Foundation
import Vision

public struct VisionTextRecognizer: TextRecognizer {
    enum Device: String, Sendable {
        case automatic = "default"
        case gpu = "GPU"
        case cpu = "CPU"
    }

    typealias Reader = @Sendable (_ image: Data, _ languages: [String], _ device: Device) throws -> [RecognizedLine]

    struct Memory {
        var device: Device?
        var warmed: Set<[String]> = []
    }

    private let reader: Reader
    private let fallbacks: [Device]
    private let memory: Locked<Memory>

    public init() {
        self.init(reader: Self.read, fallbacks: Self.fallbackDevices, memory: Self.processMemory)
    }

    init(reader: @escaping Reader, fallbacks: [Device] = [.gpu, .cpu], memory: Locked<Memory> = Locked(initialState: Memory())) {
        self.reader = reader
        self.fallbacks = fallbacks
        self.memory = memory
    }

    static let processMemory = Locked(initialState: Memory())

    static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "ime")

    public func prepare(languages: [String]) async {
        guard let png = Self.blankPNG else { return }
        let device = try? await Self.blocking(qos: .utility) { try readOnAny(png, languages: languages, purpose: "warm-up").device }
        guard device == .automatic, let next = fallbacks.first,
            memory.withLock({ $0.warmed.insert(languages).inserted })
        else { return }
        do {
            _ = try await Self.blocking(qos: .utility) { try reader(png, languages, next) }
            Self.log.notice("text recognition: warmed up on \(next.rawValue)")
        } catch {
            Self.log.notice("text recognition: not warmed up on \(next.rawValue) (\(Self.kind(error)))")
        }
    }

    public func recognize(image: Data, languages: [String]) async throws -> [RecognizedLine] {
        try await Self.blocking(qos: .userInitiated) { try readOnAny(image, languages: languages, purpose: "screenshot").lines }
    }

    func readOnAny(_ image: Data, languages: [String], purpose: String) throws -> (lines: [RecognizedLine], device: Device) {
        let remembered = memory.withLock { $0.device }
        let order = remembered.map { first in [first] + fallbacks.filter { $0 != first } } ?? [.automatic, .automatic] + fallbacks
        var firstError: Error?
        for device in order {
            do {
                let lines = try reader(image, languages, device)
                if device != .automatic { memory.withLock { $0.device = device } }
                Self.log.notice("\(purpose): read on \(device.rawValue)")
                return (lines, device)
            } catch {
                Self.log.notice("\(purpose): not read on \(device.rawValue) (\(Self.kind(error)))")
                if firstError == nil { firstError = error }
            }
        }
        throw firstError ?? ScreenText.Problem.unsupported
    }

    static func blocking<T: Sendable>(qos: DispatchQoS.QoSClass, _ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: qos).async { continuation.resume(with: Result(catching: work)) }
        }
    }

    static func kind(_ error: Error) -> String {
        "\(String(describing: type(of: error))) \((error as NSError).code)"
    }

    static func read(_ image: Data, languages: [String], on device: Device) throws -> [RecognizedLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let wanted = visionCodes(languages, supported: (try? request.supportedRecognitionLanguages()) ?? [])
        if !wanted.isEmpty { request.recognitionLanguages = wanted }
        if device != .automatic, #available(macOS 14, iOS 17, tvOS 17, *) { try place(request, on: device) }
        let handler = VNImageRequestHandler(data: image, options: [:])
        try handler.perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let best = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            return RecognizedLine(
                text: best.string, box: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height),
                confidence: Double(best.confidence))
        }
    }

    @available(macOS 14, iOS 17, tvOS 17, *)
    static func place(_ request: VNRequest, on device: Device) throws {
        for (stage, supported) in try request.supportedComputeStageDevices {
            let choice = supported.first { kind(of: $0) == device } ?? supported.first { kind(of: $0) == .cpu }
            if let choice { request.setComputeDevice(choice, for: stage) }
        }
    }

    @available(macOS 14, iOS 17, tvOS 17, *)
    static func kind(of device: MLComputeDevice) -> Device? {
        switch device {
        case .gpu: return .gpu
        case .cpu: return .cpu
        default: return nil
        }
    }

    static var fallbackDevices: [Device] {
        guard #available(macOS 14, iOS 17, tvOS 17, *) else { return [] }
        let kinds = MLComputeDevice.allComputeDevices.compactMap(kind(of:))
        return [Device.gpu, .cpu].filter(kinds.contains)
    }

    static func visionCodes(_ languages: [String], supported: [String]) -> [String] {
        func base(_ code: String) -> String { String(code.lowercased().prefix { $0 != "-" && $0 != "_" }) }
        var seen = Set<String>()
        return languages.compactMap { code -> String? in
            let lower = code.lowercased()
            let match =
                supported.first { $0.lowercased() == lower }
                ?? (base(code) == "zh" ? nil : supported.first { base($0) == base(code) })
            return match.flatMap { seen.insert($0).inserted ? $0 : nil }
        }
    }

    static let blankPNG = Data(
        base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAIAAAABACAIAAABdtOgoAAAAbUlEQVR42u3RMQEAAAyDsPo3zWTsCRLI0muzAAAAAQAgAAAEAIAAABAAAAIAQAAACAAAAQAgAAAEAIAAABAAAAIAQAAACAAAAQAgAAAEAIAAABAAAAIAQAAACAAAAQAgAAAEAIAAABAAAAIAQHUVXqWSTHRRKwAAAABJRU5ErkJggg=="
    )
}
#endif

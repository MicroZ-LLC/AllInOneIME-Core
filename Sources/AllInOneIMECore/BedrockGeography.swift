import Foundation

public enum BedrockGeography {
    static let geographies: [(prefix: String, regions: Set<String>)] = [
        ("jp", ["ap-northeast-1", "ap-northeast-3"]),
        ("au", ["ap-southeast-2", "ap-southeast-4", "ap-southeast-6"]),
        ("in", ["ap-south-1", "ap-south-2"]),
        ("us", ["us-east-1", "us-east-2", "us-west-1", "us-west-2", "ca-central-1", "ca-west-1", "us-gov-east-1", "us-gov-west-1"]),
        (
            "eu",
            [
                "eu-central-1", "eu-central-2", "eu-north-1", "eu-south-1", "eu-south-2", "eu-west-1", "eu-west-2", "eu-west-3",
                "il-central-1",
            ]
        ),
        (
            "apac",
            [
                "ap-northeast-1", "ap-northeast-2", "ap-northeast-3", "ap-south-1", "ap-south-2", "ap-southeast-1",
                "ap-southeast-2",
            ]
        ),
    ]

    public static func modelId(_ modelId: String, in region: String) -> String {
        guard let dot = modelId.firstIndex(of: "."),
            let own = geographies.first(where: { $0.prefix == modelId[..<dot] }), !own.regions.contains(region),
            let local = geographies.first(where: { $0.regions.contains(region) })
        else { return modelId }
        return local.prefix + modelId[dot...]
    }
}

extension Config {
    public func bedrockRegion(profileRegion: String?) -> String { region ?? profileRegion ?? "us-east-1" }

    public func bedrockModelId(in region: String) -> String { BedrockGeography.modelId(modelId, in: region) }
}

extension BedrockError {
    var isInvalidModel: Bool {
        guard case let .http(_, type, message) = self else { return false }
        return type == "ValidationException" && message.localizedCaseInsensitiveContains("model identifier is invalid")
    }
}

extension UIText {
    public static func bedrockModelSent(_ config: Config, profileRegion: String?) -> String? {
        let region = config.bedrockRegion(profileRegion: profileRegion)
        let sent = config.bedrockModelId(in: region)
        return sent == config.modelId ? nil : tr("在 \(region) 实际发送 \(sent)", "Sent as \(sent) in \(region)")
    }
}

extension BedrockError: InterfaceDescribedError {
    public var interfaceDescription: String? {
        guard case let .modelNotInRegion(model, region) = self else { return nil }
        return tr(
            "Bedrock 在 \(region) 不提供 \(model)：在设置 → AI 里换一个模型，或换一个提供它的区域",
            "Bedrock doesn't offer \(model) in \(region): choose another model in Settings → AI, or a region that offers it")
    }
}

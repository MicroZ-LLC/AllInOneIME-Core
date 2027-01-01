import Foundation

extension SettingsSchema {
    mutating func awsProfileField(_ fields: inout [Field], aws: AWSCredentialResolver = .shared) {
        let (store, chosen) = (store, config.awsProfile)
        let kinds = Dictionary(aws.profiles().map { ($0.name, $0.kind.label(language: UIText.language)) }) { first, _ in first }
        var profiles = AWSSharedConfig.profileNames()
        if !profiles.contains(chosen) { profiles.insert(chosen, at: 0) }
        var field = choice(
            "bedrock.awsProfile", "AWS Profile", value: .string(chosen),
            choices: profiles.map { (Choice($0, $0, note: kinds[$0]), nil) })
        let status = aws.status(profile: chosen)
        let told = [status.line(language: UIText.language), status.fixCommand].compactMap { $0 }.joined(separator: "\n")
        field.status = platform == .windows ? told.replacingOccurrences(of: "~/.aws/", with: #"%USERPROFILE%\.aws\"#) : told
        add(field, to: &fields) { store.config.awsProfile = $0.string ?? store.config.awsProfile }
    }
}

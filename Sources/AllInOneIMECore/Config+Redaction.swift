extension Config {
    var hidingSensitiveInformation: Config {
        var config = self
        config.redaction.enabled = true
        return config
    }
}

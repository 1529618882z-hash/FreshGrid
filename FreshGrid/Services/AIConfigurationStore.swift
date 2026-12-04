import Foundation

struct AIConfiguration: Hashable, Sendable {
    var baseURL: String
    var apiKey: String
    var textModel: String
    var visionModel: String
    var reuseTextModelForVision: Bool

    static let defaultBaseURL = "https://api.openai.com/v1"
    static let defaultTextModel = "gpt-4o-mini"
    static let defaultVisionModel = "gpt-4o-mini"

    var effectiveVisionModel: String {
        let trimmedVision = visionModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if reuseTextModelForVision || trimmedVision.isEmpty {
            return textModel.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmedVision
    }

    var isConfigured: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !textModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func chatCompletionsURL() -> URL? {
        var cleaned = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasSuffix("/") {
            cleaned.removeLast()
        }
        if cleaned.hasSuffix("/chat/completions") {
            return URL(string: cleaned)
        }
        return URL(string: "\(cleaned)/chat/completions")
    }
}

struct AIConfigurationStore: Sendable {
    private static let baseURLKey = "freshgrid.ai.baseURL"
    private static let textModelKey = "freshgrid.ai.textModel"
    private static let visionModelKey = "freshgrid.ai.visionModel"
    private static let reuseModelKey = "freshgrid.ai.reuseTextModelForVision"
    private static let keychainAccount = "openai_compatible_api_key"

    private let keychain: KeychainHelper

    init(keychain: KeychainHelper = KeychainHelper()) {
        self.keychain = keychain
    }

    func load() -> AIConfiguration {
        let defaults = UserDefaults.standard
        let baseURL = defaults.string(forKey: Self.baseURLKey) ?? AIConfiguration.defaultBaseURL
        let textModel = defaults.string(forKey: Self.textModelKey) ?? AIConfiguration.defaultTextModel
        let visionModel = defaults.string(forKey: Self.visionModelKey) ?? AIConfiguration.defaultVisionModel
        let reuse: Bool = defaults.object(forKey: Self.reuseModelKey) == nil
            ? true
            : defaults.bool(forKey: Self.reuseModelKey)
        let apiKey = keychain.read(account: Self.keychainAccount) ?? ""
        return AIConfiguration(
            baseURL: baseURL,
            apiKey: apiKey,
            textModel: textModel,
            visionModel: visionModel,
            reuseTextModelForVision: reuse
        )
    }

    func save(_ config: AIConfiguration) throws {
        let defaults = UserDefaults.standard
        defaults.set(config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.baseURLKey)
        defaults.set(config.textModel.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.textModelKey)
        defaults.set(config.visionModel.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.visionModelKey)
        defaults.set(config.reuseTextModelForVision, forKey: Self.reuseModelKey)
        try keychain.save(config.apiKey, account: Self.keychainAccount)
    }

    func clearAPIKey() throws {
        try keychain.delete(account: Self.keychainAccount)
    }
}

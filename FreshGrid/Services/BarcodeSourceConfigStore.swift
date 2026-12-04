import Foundation

struct BarcodeSourceConfig: Hashable, Sendable {
    var mxnzpAppId: String
    var mxnzpAppSecret: String
    var customURLTemplate: String
    var customAuthHeader: String
    var enableOpenFoodFactsCN: Bool
    var enableOpenFoodFactsGlobal: Bool
    var enableUPCItemDB: Bool

    var hasMXNZP: Bool {
        !mxnzpAppId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !mxnzpAppSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasCustomAPI: Bool {
        let trimmed = customURLTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://"))
            && trimmed.contains("{barcode}")
    }

    var summaryLabel: String {
        if hasMXNZP { return "MXNZP + 公开多源" }
        if hasCustomAPI { return "自定义源 + 公开多源" }
        return "仅公开免 Key 源"
    }
}

struct BarcodeSourceConfigStore: Sendable {
    private static let mxnzpAppIdKey = "freshgrid.barcode.mxnzpAppId"
    private static let customURLKey = "freshgrid.barcode.customURLTemplate"
    private static let enableOFFCNKey = "freshgrid.barcode.enableOFFCN"
    private static let enableOFFGlobalKey = "freshgrid.barcode.enableOFFGlobal"
    private static let enableUPCKey = "freshgrid.barcode.enableUPCItemDB"

    private static let mxnzpSecretAccount = "barcode_mxnzp_app_secret"
    private static let customAuthAccount = "barcode_custom_auth_header"

    private let keychain: KeychainHelper

    init(keychain: KeychainHelper = KeychainHelper()) {
        self.keychain = keychain
    }

    func load() -> BarcodeSourceConfig {
        let d = UserDefaults.standard
        return BarcodeSourceConfig(
            mxnzpAppId: d.string(forKey: Self.mxnzpAppIdKey) ?? "",
            mxnzpAppSecret: keychain.read(account: Self.mxnzpSecretAccount) ?? "",
            customURLTemplate: d.string(forKey: Self.customURLKey) ?? "",
            customAuthHeader: keychain.read(account: Self.customAuthAccount) ?? "",
            enableOpenFoodFactsCN: d.object(forKey: Self.enableOFFCNKey) == nil ? true : d.bool(forKey: Self.enableOFFCNKey),
            enableOpenFoodFactsGlobal: d.object(forKey: Self.enableOFFGlobalKey) == nil ? true : d.bool(forKey: Self.enableOFFGlobalKey),
            enableUPCItemDB: d.object(forKey: Self.enableUPCKey) == nil ? true : d.bool(forKey: Self.enableUPCKey)
        )
    }

    func save(_ config: BarcodeSourceConfig) throws {
        let d = UserDefaults.standard
        d.set(config.mxnzpAppId.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.mxnzpAppIdKey)
        d.set(config.customURLTemplate.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.customURLKey)
        d.set(config.enableOpenFoodFactsCN, forKey: Self.enableOFFCNKey)
        d.set(config.enableOpenFoodFactsGlobal, forKey: Self.enableOFFGlobalKey)
        d.set(config.enableUPCItemDB, forKey: Self.enableUPCKey)
        try keychain.save(config.mxnzpAppSecret, account: Self.mxnzpSecretAccount)
        try keychain.save(config.customAuthHeader, account: Self.customAuthAccount)
    }
}

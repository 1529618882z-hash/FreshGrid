import Foundation

struct CloudSyncConfig: Codable, Hashable, Sendable {
    var serverURL: String
    var isEnabled: Bool
    var deviceId: String
    var lastServerSeq: Int
    var lastSyncedAtMs: Int64?

    var normalizedBaseURL: URL? {
        var trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.lowercased().hasPrefix("http://") && !trimmed.lowercased().hasPrefix("https://") {
            trimmed = "https://\(trimmed)"
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return URL(string: trimmed)
    }

    var webSocketURL: URL? {
        guard let base = normalizedBaseURL,
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.scheme = (components.scheme?.lowercased() == "http") ? "ws" : "wss"
        components.path = "/ws"
        components.queryItems = [URLQueryItem(name: "deviceId", value: deviceId)]
        return components.url
    }
}

struct CloudSyncConfigStore: Sendable {
    private static let serverURLKey = "freshgrid.cloudSync.serverURL"
    private static let enabledKey = "freshgrid.cloudSync.isEnabled"
    private static let deviceIdKey = "freshgrid.cloudSync.deviceId"
    private static let lastSeqKey = "freshgrid.cloudSync.lastServerSeq"
    private static let lastSyncedAtKey = "freshgrid.cloudSync.lastSyncedAtMs"

    private static let passphraseAccount = "cloudSync.householdPassphrase"
    private static let sessionTokenAccount = "cloudSync.sessionToken"

    private let keychain: KeychainHelper
    private let defaultsSuiteName: String?

    init(keychain: KeychainHelper = KeychainHelper(), defaultsSuiteName: String? = nil) {
        self.keychain = keychain
        self.defaultsSuiteName = defaultsSuiteName
    }

    private func defaults() -> UserDefaults {
        if let defaultsSuiteName, let suite = UserDefaults(suiteName: defaultsSuiteName) {
            return suite
        }
        return .standard
    }

    func load() -> CloudSyncConfig {
        let store = defaults()
        let deviceId: String
        if let existing = store.string(forKey: Self.deviceIdKey), !existing.isEmpty {
            deviceId = existing
        } else {
            let created = "ios-\(UUID().uuidString.prefix(12).lowercased())"
            store.set(created, forKey: Self.deviceIdKey)
            deviceId = created
        }

        let seq = max(0, store.integer(forKey: Self.lastSeqKey))
        let syncedRaw = store.object(forKey: Self.lastSyncedAtKey) as? NSNumber
        return CloudSyncConfig(
            serverURL: store.string(forKey: Self.serverURLKey) ?? "",
            isEnabled: store.bool(forKey: Self.enabledKey),
            deviceId: deviceId,
            lastServerSeq: seq,
            lastSyncedAtMs: syncedRaw?.int64Value
        )
    }

    func save(_ config: CloudSyncConfig) {
        let store = defaults()
        store.set(config.serverURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.serverURLKey)
        store.set(config.isEnabled, forKey: Self.enabledKey)
        store.set(config.deviceId, forKey: Self.deviceIdKey)
        store.set(max(0, config.lastServerSeq), forKey: Self.lastSeqKey)
        if let synced = config.lastSyncedAtMs {
            store.set(NSNumber(value: synced), forKey: Self.lastSyncedAtKey)
        } else {
            store.removeObject(forKey: Self.lastSyncedAtKey)
        }
    }

    func loadPassphrase() -> String? {
        keychain.read(account: Self.passphraseAccount)
    }

    func savePassphrase(_ passphrase: String) throws {
        try keychain.save(passphrase, account: Self.passphraseAccount)
    }

    func loadSessionToken() -> String? {
        keychain.read(account: Self.sessionTokenAccount)
    }

    func saveSessionToken(_ token: String) throws {
        try keychain.save(token, account: Self.sessionTokenAccount)
    }

    func clearCredentials() throws {
        try keychain.delete(account: Self.passphraseAccount)
        try keychain.delete(account: Self.sessionTokenAccount)
    }
}

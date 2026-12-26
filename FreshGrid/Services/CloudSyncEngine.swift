import Foundation
import Observation
import SwiftData

enum CloudSyncConnectionState: String, Sendable {
    case disabled
    case idle
    case syncing
    case live
    case offline
    case error

    var title: String {
        switch self {
        case .disabled: return "未启用"
        case .idle: return "已同步"
        case .syncing: return "同步中"
        case .live: return "实时已连"
        case .offline: return "离线缓存"
        case .error: return "同步异常"
        }
    }
}

enum CloudSyncError: Error, LocalizedError {
    case invalidServerURL
    case missingCredentials
    case unauthorized
    case serverError(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidServerURL:
            return "云端服务器地址格式不正确"
        case .missingCredentials:
            return "请先输入家庭同步口令"
        case .unauthorized:
            return "家庭同步口令无效或会话已过期"
        case .serverError(let code, let message):
            return message.isEmpty ? "云端服务错误 (HTTP \(code))" : message
        }
    }
}

struct CloudSyncErrorPayload: Decodable {
    var error: String?
}

/// Offline-first, bidirectional Cloudflare Worker sync engine for iOS.
@MainActor
@Observable
final class CloudSyncEngine {
    var config: CloudSyncConfig
    var connectionState: CloudSyncConnectionState = .disabled
    var pendingCount: Int = 0
    var lastError: String? = nil

    @ObservationIgnored private let configStore: CloudSyncConfigStore
    @ObservationIgnored private let outboxStore: SyncOutboxStore
    @ObservationIgnored private let modelContainer: ModelContainer
    @ObservationIgnored private let mediaStore: MediaFileStore
    @ObservationIgnored private let consumableStore: ConsumableCountdownStore
    @ObservationIgnored private let aliasStore: IngredientAliasStore
    @ObservationIgnored private let recipeFolderStore: RecipeFolderStore
    @ObservationIgnored private let session: URLSession

    @ObservationIgnored var onRemoteApplied: (() -> Void)?

    @ObservationIgnored private var isApplyingRemote = false
    @ObservationIgnored private var isSyncing = false
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var wsTask: URLSessionWebSocketTask?
    @ObservationIgnored private var wsListenTask: Task<Void, Never>?
    @ObservationIgnored private var wsReconnectAttempt: Int = 0
    @ObservationIgnored private var isAppActive: Bool = true

    init(
        modelContainer: ModelContainer,
        configStore: CloudSyncConfigStore = CloudSyncConfigStore(),
        outboxStore: SyncOutboxStore = SyncOutboxStore(),
        mediaStore: MediaFileStore = .shared,
        consumableStore: ConsumableCountdownStore = ConsumableCountdownStore(),
        aliasStore: IngredientAliasStore = IngredientAliasStore(),
        recipeFolderStore: RecipeFolderStore = RecipeFolderStore(),
        session: URLSession = .shared
    ) {
        self.modelContainer = modelContainer
        self.configStore = configStore
        self.outboxStore = outboxStore
        self.mediaStore = mediaStore
        self.consumableStore = consumableStore
        self.aliasStore = aliasStore
        self.recipeFolderStore = recipeFolderStore
        self.session = session

        let loaded = configStore.load()
        self.config = loaded
        self.pendingCount = outboxStore.pendingCount
        self.connectionState = loaded.isEnabled ? .idle : .disabled
    }

    var lastSyncedDate: Date? {
        config.lastSyncedAtMs.map(SyncTimestamp.fromMs)
    }

    var hasSavedPassphrase: Bool {
        guard let p = configStore.loadPassphrase() else { return false }
        return !p.isEmpty
    }

    // MARK: - Lifecycle Hooks

    func handleAppBecameActive() {
        isAppActive = true
        guard config.isEnabled else { return }
        Task {
            await syncNow()
            connectWebSocket()
        }
    }

    func handleAppEnteredBackground() {
        isAppActive = false
        disconnectWebSocket()
    }

    /// Called by AppContainer after any local SwiftData / store mutation.
    func onLocalMutation() {
        guard config.isEnabled, !isApplyingRemote else { return }
        let items = collectCurrentLocalSnapshots()
        _ = outboxStore.captureLocalDiff(currentItems: items)
        pendingCount = outboxStore.pendingCount

        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    // MARK: - Onboarding, Connection Test & Bootstrap

    func testConnection(serverURL: String, passphrase: String) async throws -> SyncStatusResponse {
        var probeConfig = config
        probeConfig.serverURL = serverURL
        guard let baseURL = probeConfig.normalizedBaseURL else {
            throw CloudSyncError.invalidServerURL
        }
        let secret = passphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !secret.isEmpty else {
            throw CloudSyncError.missingCredentials
        }
        let loginRes = try await authenticate(baseURL: baseURL, passphrase: secret, deviceId: config.deviceId)
        return try await sendJSON(
            url: baseURL.appendingPathComponent("api/sync/status"),
            method: "GET",
            token: loginRes.token,
            body: Optional<SyncLoginRequest>.none,
            responseType: SyncStatusResponse.self
        )
    }

    func connectAndBootstrap(
        serverURL: String,
        passphrase: String,
        mode: SyncBootstrapMode
    ) async throws {
        var nextConfig = config
        nextConfig.serverURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let baseURL = nextConfig.normalizedBaseURL else {
            throw CloudSyncError.invalidServerURL
        }
        let secret = passphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !secret.isEmpty else {
            throw CloudSyncError.missingCredentials
        }

        connectionState = .syncing
        lastError = nil

        do {
            let loginRes = try await authenticate(baseURL: baseURL, passphrase: secret, deviceId: nextConfig.deviceId)
            try configStore.savePassphrase(secret)
            try configStore.saveSessionToken(loginRes.token)

            let localChanges: [SyncChangeWire]
            if mode == .replaceLocal {
                localChanges = []
            } else {
                localChanges = collectCurrentLocalSnapshots().map { snap in
                    SyncChangeWire(
                        seq: nil,
                        entityType: snap.entityType,
                        entityId: snap.entityId,
                        op: .upsert,
                        payload: snap.payload,
                        updatedAtMs: snap.updatedAtMs,
                        deletedAtMs: nil,
                        originDeviceId: nextConfig.deviceId
                    )
                }
            }

            let req = SyncBootstrapRequest(deviceId: nextConfig.deviceId, mode: mode, changes: localChanges)
            let boot = try await sendJSON(
                url: baseURL.appendingPathComponent("api/sync/bootstrap"),
                method: "POST",
                token: loginRes.token,
                body: req,
                responseType: SyncBootstrapResponse.self
            )

            // Replace local SwiftData & stores cleanly when receiving authoritative cloud state
            if mode == .replaceLocal || !boot.remappedIds.isEmpty {
                applyAuthoritativeSnapshot(boot.entities)
            } else {
                applyRemoteChanges(boot.entities)
            }

            nextConfig.isEnabled = true
            nextConfig.lastServerSeq = boot.latestSeq
            nextConfig.lastSyncedAtMs = SyncTimestamp.nowMs()
            config = nextConfig
            configStore.save(nextConfig)

            outboxStore.resetKnownHashes(from: collectCurrentLocalSnapshots(), clearPending: true)
            pendingCount = 0

            await syncMediaFiles(baseURL: baseURL, token: loginRes.token, remoteMedia: boot.mediaFiles)

            connectionState = .idle
            onRemoteApplied?()
            connectWebSocket()
        } catch {
            lastError = error.localizedDescription
            connectionState = .error
            throw error
        }
    }

    func disconnect(clearCredentials: Bool = false) {
        debounceTask?.cancel()
        disconnectWebSocket()
        var next = config
        next.isEnabled = false
        config = next
        configStore.save(next)
        if clearCredentials {
            try? configStore.clearCredentials()
            outboxStore.clearAll()
        }
        pendingCount = outboxStore.pendingCount
        lastError = nil
        connectionState = .disabled
    }

    // MARK: - Incremental Push + Pull Sync Loop

    func syncNow() async {
        guard config.isEnabled, !isSyncing else { return }
        guard let baseURL = config.normalizedBaseURL else {
            lastError = CloudSyncError.invalidServerURL.localizedDescription
            connectionState = .error
            return
        }

        isSyncing = true
        connectionState = .syncing
        lastError = nil
        defer { isSyncing = false }

        do {
            let token = try await ensureValidToken(baseURL: baseURL)

            // 1. Capture any local mutations or deletions since last snapshot
            _ = outboxStore.captureLocalDiff(currentItems: collectCurrentLocalSnapshots())
            pendingCount = outboxStore.pendingCount

            // 2. Push pending outbox batch
            let batch = outboxStore.pendingChanges
            if !batch.isEmpty {
                let pushReq = SyncPushRequest(deviceId: config.deviceId, changes: batch)
                let pushRes = try await sendJSON(
                    url: baseURL.appendingPathComponent("api/sync/push"),
                    method: "POST",
                    token: token,
                    body: pushReq,
                    responseType: SyncPushResponse.self
                )
                outboxStore.acknowledge(batch)
                pendingCount = outboxStore.pendingCount

                if !pushRes.remappedIds.isEmpty {
                    // Built-in IDs remapped on merge; reload authoritative snapshot once
                    let boot = try await sendJSON(
                        url: baseURL.appendingPathComponent("api/sync/bootstrap"),
                        method: "POST",
                        token: token,
                        body: SyncBootstrapRequest(deviceId: config.deviceId, mode: .replaceLocal, changes: []),
                        responseType: SyncBootstrapResponse.self
                    )
                    applyAuthoritativeSnapshot(boot.entities)
                    config.lastServerSeq = boot.latestSeq
                    config.lastSyncedAtMs = SyncTimestamp.nowMs()
                    configStore.save(config)
                    outboxStore.resetKnownHashes(from: collectCurrentLocalSnapshots(), clearPending: false)
                    await syncMediaFiles(baseURL: baseURL, token: token, remoteMedia: boot.mediaFiles)
                    connectionState = (wsTask != nil) ? .live : .idle
                    onRemoteApplied?()
                    return
                }
            }

            // 3. Pull incremental deltas since lastServerSeq
            var cursor = config.lastServerSeq
            var hasMore = true
            var appliedAny = false

            while hasMore {
                guard var comps = URLComponents(url: baseURL.appendingPathComponent("api/sync/pull"), resolvingAgainstBaseURL: false) else {
                    break
                }
                comps.queryItems = [
                    URLQueryItem(name: "since", value: String(cursor)),
                    URLQueryItem(name: "limit", value: "500")
                ]
                guard let pullURL = comps.url else { break }

                let pulled = try await sendJSON(
                    url: pullURL,
                    method: "GET",
                    token: token,
                    body: Optional<SyncLoginRequest>.none,
                    responseType: SyncPullResponse.self
                )

                let remoteOnly = pulled.changes.filter { $0.originDeviceId != config.deviceId }
                if !remoteOnly.isEmpty {
                    applyRemoteChanges(remoteOnly)
                    appliedAny = true
                }
                cursor = max(cursor, pulled.latestSeq)
                hasMore = pulled.hasMore
            }

            if appliedAny {
                outboxStore.resetKnownHashes(from: collectCurrentLocalSnapshots(), clearPending: false)
                onRemoteApplied?()
            }

            config.lastServerSeq = cursor
            config.lastSyncedAtMs = SyncTimestamp.nowMs()
            configStore.save(config)

            // 4. Synchronize cover images
            if let mediaList = try? await sendJSON(
                url: baseURL.appendingPathComponent("api/media"),
                method: "GET",
                token: token,
                body: Optional<SyncLoginRequest>.none,
                responseType: SyncMediaListResponse.self
            ) {
                await syncMediaFiles(baseURL: baseURL, token: token, remoteMedia: mediaList.files)
            }

            connectionState = (wsTask != nil) ? .live : .idle
        } catch let err as URLError {
            lastError = err.localizedDescription
            connectionState = .offline
        } catch {
            lastError = error.localizedDescription
            connectionState = .error
        }
    }

    // MARK: - WebSocket Live Channel

    func connectWebSocket() {
        guard config.isEnabled, isAppActive, wsTask == nil,
              let wsURL = config.webSocketURL else { return }

        guard let token = configStore.loadSessionToken() ?? configStore.loadPassphrase(),
              !token.isEmpty else { return }

        var request = URLRequest(url: wsURL)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let task = session.webSocketTask(with: request)
        self.wsTask = task
        task.resume()
        self.connectionState = .live

        wsListenTask?.cancel()
        wsListenTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                do {
                    let message = try await task.receive()
                    self.wsReconnectAttempt = 0
                    if case .string(let text) = message,
                       let data = text.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let type = obj["type"] as? String {
                        if type == "sync_available" {
                            await self.syncNow()
                        }
                    }
                } catch {
                    break
                }
            }
            if self.wsTask === task {
                self.wsTask = nil
                if self.config.isEnabled && self.isAppActive {
                    self.connectionState = .idle
                    let delaySeconds = min(30, Int(pow(2.0, Double(self.wsReconnectAttempt))))
                    self.wsReconnectAttempt = min(5, self.wsReconnectAttempt + 1)
                    try? await Task.sleep(nanoseconds: UInt64(delaySeconds) * 1_000_000_000)
                    if !Task.isCancelled && self.config.isEnabled && self.isAppActive {
                        self.connectWebSocket()
                    }
                }
            }
        }
    }

    func disconnectWebSocket() {
        wsListenTask?.cancel()
        wsListenTask = nil
        wsTask?.cancel(with: .normalClosure, reason: nil)
        wsTask = nil
    }

    // MARK: - Local Snapshot Extraction

    func collectCurrentLocalSnapshots() -> [SyncSnapshotItem] {
        let context = modelContainer.mainContext
        var results: [SyncSnapshotItem] = []

        if let zones = try? context.fetch(FetchDescriptor<StorageZone>()) {
            for z in zones {
                let dto = SyncEntityMapper.toDTO(z)
                if let snap = try? SyncSnapshotItem.make(entityType: .storageZone, entityId: dto.id, updatedAtMs: dto.updatedAtMs, dto: dto) {
                    results.append(snap)
                }
            }
        }
        if let cookware = try? context.fetch(FetchDescriptor<CookwareItem>()) {
            for c in cookware {
                let dto = SyncEntityMapper.toDTO(c)
                if let snap = try? SyncSnapshotItem.make(entityType: .cookwareItem, entityId: dto.id, updatedAtMs: dto.updatedAtMs, dto: dto) {
                    results.append(snap)
                }
            }
        }
        if let recipes = try? context.fetch(FetchDescriptor<Recipe>()) {
            for r in recipes {
                let dto = SyncEntityMapper.toDTO(r)
                if let snap = try? SyncSnapshotItem.make(entityType: .recipe, entityId: dto.id, updatedAtMs: dto.updatedAtMs, dto: dto) {
                    results.append(snap)
                }
            }
        }
        if let items = try? context.fetch(FetchDescriptor<InventoryItem>()) {
            for i in items {
                let dto = SyncEntityMapper.toDTO(i)
                if let snap = try? SyncSnapshotItem.make(entityType: .inventoryItem, entityId: dto.id, updatedAtMs: dto.updatedAtMs, dto: dto) {
                    results.append(snap)
                }
            }
        }
        if let plans = try? context.fetch(FetchDescriptor<MealPlanEntry>()) {
            for p in plans {
                let dto = SyncEntityMapper.toDTO(p)
                if let snap = try? SyncSnapshotItem.make(entityType: .mealPlanEntry, entityId: dto.id, updatedAtMs: dto.updatedAtMs, dto: dto) {
                    results.append(snap)
                }
            }
        }
        if let barcodes = try? context.fetch(FetchDescriptor<BarcodeCatalogEntry>()) {
            for b in barcodes {
                let dto = SyncEntityMapper.toDTO(b)
                if let snap = try? SyncSnapshotItem.make(entityType: .barcodeCatalog, entityId: dto.id, updatedAtMs: dto.updatedAtMs, dto: dto) {
                    results.append(snap)
                }
            }
        }
        if let profiles = try? context.fetch(FetchDescriptor<UserProfileSettings>()), let first = profiles.first {
            let dto = SyncEntityMapper.toDTO(first)
            if let snap = try? SyncSnapshotItem.make(entityType: .userProfile, entityId: dto.id, updatedAtMs: dto.updatedAtMs, dto: dto) {
                results.append(snap)
            }
        }
        if let logs = try? context.fetch(FetchDescriptor<InventoryActivityLog>()) {
            let recent = logs.sorted { $0.createdAt > $1.createdAt }.prefix(150)
            for l in recent {
                let dto = SyncEntityMapper.toDTO(l)
                if let snap = try? SyncSnapshotItem.make(entityType: .activityLog, entityId: dto.id, updatedAtMs: dto.createdAtMs, dto: dto) {
                    results.append(snap)
                }
            }
        }

        for c in consumableStore.loadAll() {
            let dto = SyncEntityMapper.toDTO(c)
            if let snap = try? SyncSnapshotItem.make(entityType: .consumable, entityId: dto.id, updatedAtMs: dto.updatedAtMs, dto: dto) {
                results.append(snap)
            }
        }

        for a in aliasStore.loadAll() {
            let dto = SyncEntityMapper.toDTO(a)
            if let snap = try? SyncSnapshotItem.make(entityType: .ingredientAlias, entityId: dto.id, updatedAtMs: dto.createdAtMs, dto: dto) {
                results.append(snap)
            }
        }

        let prefsDTO = SyncAppPreferencesDTO(
            id: SyncAppPreferencesDTO.singletonId,
            recipeLibraryTitle: recipeFolderStore.loadLibraryTitle(),
            recipeFolders: recipeFolderStore.loadFolders(),
            seedRecipesClearedAtMs: recipeFolderStore.seedRecipesClearedAtMs,
            themeColor: AppThemeColor.loadPersisted().rawValue,
            updatedAtMs: SyncTimestamp.nowMs()
        )
        // Hash preferences without volatile timestamp so unchanged prefs do not re-push
        let stablePrefs = SyncAppPreferencesDTO(
            id: prefsDTO.id,
            recipeLibraryTitle: prefsDTO.recipeLibraryTitle,
            recipeFolders: prefsDTO.recipeFolders,
            seedRecipesClearedAtMs: prefsDTO.seedRecipesClearedAtMs,
            themeColor: prefsDTO.themeColor,
            updatedAtMs: 0
        )
        if let stableSnap = try? SyncSnapshotItem.make(entityType: .appPreferences, entityId: prefsDTO.id, updatedAtMs: 0, dto: stablePrefs),
           let fullPayload = try? SyncJSONValue.encodeDTO(prefsDTO) {
            results.append(
                SyncSnapshotItem(
                    entityType: .appPreferences,
                    entityId: prefsDTO.id,
                    updatedAtMs: prefsDTO.updatedAtMs,
                    payload: fullPayload,
                    contentHash: stableSnap.contentHash
                )
            )
        }

        return results
    }

    // MARK: - Remote Change Application (SwiftData + Local Stores)

    func applyAuthoritativeSnapshot(_ changes: [SyncChangeWire]) {
        isApplyingRemote = true
        defer { isApplyingRemote = false }

        let context = modelContainer.mainContext
        // Clear existing records cleanly before hydrating cloud truth
        (try? context.fetch(FetchDescriptor<InventoryItem>()))?.forEach { context.delete($0) }
        (try? context.fetch(FetchDescriptor<StorageZone>()))?.forEach { context.delete($0) }
        (try? context.fetch(FetchDescriptor<Recipe>()))?.forEach { context.delete($0) }
        (try? context.fetch(FetchDescriptor<MealPlanEntry>()))?.forEach { context.delete($0) }
        (try? context.fetch(FetchDescriptor<CookwareItem>()))?.forEach { context.delete($0) }
        (try? context.fetch(FetchDescriptor<BarcodeCatalogEntry>()))?.forEach { context.delete($0) }
        (try? context.fetch(FetchDescriptor<UserProfileSettings>()))?.forEach { context.delete($0) }
        (try? context.fetch(FetchDescriptor<InventoryActivityLog>()))?.forEach { context.delete($0) }
        try? context.save()

        consumableStore.saveAll([])
        aliasStore.saveAll([])

        applyRemoteChangesInternal(changes)
    }

    func applyRemoteChanges(_ changes: [SyncChangeWire]) {
        guard !changes.isEmpty else { return }
        isApplyingRemote = true
        defer { isApplyingRemote = false }
        applyRemoteChangesInternal(changes)
    }

    private func applyRemoteChangesInternal(_ changes: [SyncChangeWire]) {
        let context = modelContainer.mainContext

        // Sort so storage zones apply before inventory items
        let priority: [SyncEntityType: Int] = [
            .storageZone: 0,
            .cookwareItem: 1,
            .recipe: 2,
            .userProfile: 3,
            .appPreferences: 4,
            .barcodeCatalog: 5,
            .inventoryItem: 6,
            .mealPlanEntry: 7,
            .consumable: 8,
            .ingredientAlias: 9,
            .activityLog: 10
        ]
        let ordered = changes.sorted { (priority[$0.entityType] ?? 99) < (priority[$1.entityType] ?? 99) }

        var zonesById: [UUID: StorageZone] = Dictionary(
            uniqueKeysWithValues: ((try? context.fetch(FetchDescriptor<StorageZone>())) ?? []).map { ($0.id, $0) }
        )
        var itemsById: [UUID: InventoryItem] = Dictionary(
            uniqueKeysWithValues: ((try? context.fetch(FetchDescriptor<InventoryItem>())) ?? []).map { ($0.id, $0) }
        )
        var recipesById: [UUID: Recipe] = Dictionary(
            uniqueKeysWithValues: ((try? context.fetch(FetchDescriptor<Recipe>())) ?? []).map { ($0.id, $0) }
        )
        var plansById: [UUID: MealPlanEntry] = Dictionary(
            uniqueKeysWithValues: ((try? context.fetch(FetchDescriptor<MealPlanEntry>())) ?? []).map { ($0.id, $0) }
        )
        var cookwareById: [UUID: CookwareItem] = Dictionary(
            uniqueKeysWithValues: ((try? context.fetch(FetchDescriptor<CookwareItem>())) ?? []).map { ($0.id, $0) }
        )
        var barcodesById: [UUID: BarcodeCatalogEntry] = Dictionary(
            uniqueKeysWithValues: ((try? context.fetch(FetchDescriptor<BarcodeCatalogEntry>())) ?? []).map { ($0.id, $0) }
        )
        var profiles = (try? context.fetch(FetchDescriptor<UserProfileSettings>())) ?? []
        var logsById: [UUID: InventoryActivityLog] = Dictionary(
            uniqueKeysWithValues: ((try? context.fetch(FetchDescriptor<InventoryActivityLog>())) ?? []).map { ($0.id, $0) }
        )

        var consumables = consumableStore.loadAll()
        var consumablesDirty = false
        var aliases = aliasStore.loadAll()
        var aliasesDirty = false

        for change in ordered {
            let uuid = UUID(uuidString: change.entityId)

            if change.op == .delete {
                guard let uuid else { continue }
                switch change.entityType {
                case .storageZone:
                    if let target = zonesById.removeValue(forKey: uuid) { context.delete(target) }
                case .inventoryItem:
                    if let target = itemsById.removeValue(forKey: uuid) { context.delete(target) }
                case .recipe:
                    if let target = recipesById.removeValue(forKey: uuid) { context.delete(target) }
                case .mealPlanEntry:
                    if let target = plansById.removeValue(forKey: uuid) { context.delete(target) }
                case .cookwareItem:
                    if let target = cookwareById.removeValue(forKey: uuid) { context.delete(target) }
                case .barcodeCatalog:
                    if let target = barcodesById.removeValue(forKey: uuid) { context.delete(target) }
                case .activityLog:
                    if let target = logsById.removeValue(forKey: uuid) { context.delete(target) }
                case .consumable:
                    consumables.removeAll { $0.id == uuid }
                    consumablesDirty = true
                case .ingredientAlias:
                    aliases.removeAll { $0.id == uuid }
                    aliasesDirty = true
                case .userProfile, .appPreferences:
                    break
                }
                continue
            }

            guard let payload = change.payload else { continue }

            switch change.entityType {
            case .storageZone:
                guard let dto = try? payload.decodeDTO(SyncStorageZoneDTO.self),
                      let id = UUID(uuidString: dto.id) else { continue }
                if let existing = zonesById[id] {
                    existing.name = dto.name
                    existing.zoneTypeRaw = dto.zoneTypeRaw
                    existing.temperatureLabel = dto.temperatureLabel
                    existing.sortOrder = dto.sortOrder
                    existing.columnSpan = dto.columnSpan
                    existing.heightWeight = dto.heightWeight
                    existing.iconName = dto.iconName
                    existing.isArchived = dto.isArchived
                    existing.updatedAt = SyncTimestamp.fromMs(dto.updatedAtMs)
                } else {
                    let created = StorageZone(
                        id: id,
                        name: dto.name,
                        zoneType: StorageZoneType(rawValue: dto.zoneTypeRaw) ?? .chilled,
                        temperatureLabel: dto.temperatureLabel,
                        sortOrder: dto.sortOrder,
                        columnSpan: dto.columnSpan,
                        heightWeight: dto.heightWeight,
                        iconName: dto.iconName,
                        isArchived: dto.isArchived,
                        updatedAt: SyncTimestamp.fromMs(dto.updatedAtMs)
                    )
                    context.insert(created)
                    zonesById[id] = created
                }

            case .inventoryItem:
                guard let dto = try? payload.decodeDTO(SyncInventoryItemDTO.self),
                      let id = UUID(uuidString: dto.id) else { continue }
                let resolvedZone = dto.zoneId.flatMap { UUID(uuidString: $0) }.flatMap { zonesById[$0] }
                if let existing = itemsById[id] {
                    existing.name = dto.name
                    existing.brand = dto.brand
                    existing.itemKindRaw = dto.itemKindRaw
                    existing.foodGroupRaw = dto.foodGroupRaw
                    existing.categoryTag = dto.categoryTag
                    existing.zone = resolvedZone
                    existing.measureModeRaw = dto.measureModeRaw
                    existing.quantity = dto.quantity
                    existing.unitRaw = dto.unitRaw
                    existing.fuzzyLevelRaw = dto.fuzzyLevelRaw
                    existing.remainingPercent = dto.remainingPercent
                    existing.isOpened = dto.isOpened
                    existing.openedAt = SyncTimestamp.fromMs(dto.openedAtMs)
                    existing.addedAt = SyncTimestamp.fromMs(dto.addedAtMs)
                    existing.suggestedExpiryAt = SyncTimestamp.fromMs(dto.suggestedExpiryAtMs)
                    existing.expiryAt = SyncTimestamp.fromMs(dto.expiryAtMs)
                    existing.expirySourceRaw = dto.expirySourceRaw
                    existing.nutritionBasisRaw = dto.nutritionBasisRaw
                    existing.gramsPerUnit = dto.gramsPerUnit
                    existing.kcal = dto.kcal
                    existing.proteinG = dto.proteinG
                    existing.carbsG = dto.carbsG
                    existing.fatG = dto.fatG
                    existing.unitPrice = dto.unitPrice
                    existing.totalPrice = dto.totalPrice
                    existing.currencyCode = dto.currencyCode
                    existing.barcode = dto.barcode
                    existing.coverFileName = dto.coverFileName
                    existing.coverStyleRaw = dto.coverStyleRaw
                    existing.bowlTemplateId = dto.bowlTemplateId
                    existing.statusRaw = dto.statusRaw
                    existing.notes = dto.notes
                    existing.updatedAt = SyncTimestamp.fromMs(dto.updatedAtMs)
                } else {
                    let created = InventoryItem(
                        id: id,
                        name: dto.name,
                        brand: dto.brand,
                        itemKind: InventoryItemKind(rawValue: dto.itemKindRaw) ?? .fresh,
                        foodGroup: FoodCategoryGroup(rawValue: dto.foodGroupRaw),
                        categoryTag: dto.categoryTag,
                        zone: resolvedZone,
                        measureMode: MeasureMode(rawValue: dto.measureModeRaw) ?? .exact,
                        quantity: dto.quantity,
                        unit: MeasurementUnit(rawValue: dto.unitRaw) ?? .gram,
                        fuzzyLevel: FuzzyRemainingLevel(rawValue: dto.fuzzyLevelRaw) ?? .full,
                        remainingPercent: dto.remainingPercent,
                        isOpened: dto.isOpened,
                        openedAt: SyncTimestamp.fromMs(dto.openedAtMs),
                        addedAt: SyncTimestamp.fromMs(dto.addedAtMs),
                        suggestedExpiryAt: SyncTimestamp.fromMs(dto.suggestedExpiryAtMs),
                        expiryAt: SyncTimestamp.fromMs(dto.expiryAtMs),
                        expirySource: ExpirySource(rawValue: dto.expirySourceRaw) ?? .ruleTable,
                        nutritionBasis: NutritionBasis(rawValue: dto.nutritionBasisRaw) ?? .per100g,
                        gramsPerUnit: dto.gramsPerUnit,
                        nutrition: NutritionSnapshot(kcal: dto.kcal, proteinG: dto.proteinG, carbsG: dto.carbsG, fatG: dto.fatG),
                        unitPrice: dto.unitPrice,
                        totalPrice: dto.totalPrice,
                        currencyCode: dto.currencyCode,
                        barcode: dto.barcode,
                        coverFileName: dto.coverFileName,
                        coverStyle: CoverStyle(rawValue: dto.coverStyleRaw) ?? .symbol,
                        bowlTemplate: dto.bowlTemplateId.flatMap { BowlTemplate(rawValue: $0) },
                        status: InventoryStatus(rawValue: dto.statusRaw) ?? .active,
                        notes: dto.notes,
                        updatedAt: SyncTimestamp.fromMs(dto.updatedAtMs)
                    )
                    context.insert(created)
                    itemsById[id] = created
                }

            case .recipe:
                guard let dto = try? payload.decodeDTO(SyncRecipeDTO.self),
                      let id = UUID(uuidString: dto.id) else { continue }
                if let existing = recipesById[id] {
                    existing.title = dto.title
                    existing.summary = dto.summary
                    existing.sourceRaw = dto.sourceRaw
                    existing.baseServings = dto.baseServings
                    existing.prepMinutes = dto.prepMinutes
                    existing.flavorTags = dto.flavorTags
                    existing.goalTags = dto.goalTags
                    existing.includesInstantFood = dto.includesInstantFood
                    existing.requiredCookwareCodes = dto.requiredCookwareCodes
                    existing.ingredients = dto.ingredients
                    existing.steps = dto.steps
                    existing.qualityStandards = dto.qualityStandards
                    existing.perServingKcal = dto.perServingKcal
                    existing.perServingProteinG = dto.perServingProteinG
                    existing.perServingCarbsG = dto.perServingCarbsG
                    existing.perServingFatG = dto.perServingFatG
                    existing.coverFileName = dto.coverFileName
                    existing.isFavorite = dto.isFavorite
                    existing.cookedCount = dto.cookedCount
                    existing.folderName = dto.folderName
                    existing.createdAt = SyncTimestamp.fromMs(dto.createdAtMs)
                    existing.updatedAt = SyncTimestamp.fromMs(dto.updatedAtMs)
                } else {
                    let created = Recipe(
                        id: id,
                        title: dto.title,
                        summary: dto.summary,
                        source: RecipeSource(rawValue: dto.sourceRaw) ?? .manual,
                        baseServings: dto.baseServings,
                        prepMinutes: dto.prepMinutes,
                        flavorTags: dto.flavorTags,
                        goalTags: dto.goalTags,
                        includesInstantFood: dto.includesInstantFood,
                        requiredCookwareCodes: dto.requiredCookwareCodes,
                        ingredients: dto.ingredients,
                        steps: dto.steps,
                        qualityStandards: dto.qualityStandards,
                        perServingNutrition: NutritionSnapshot(
                            kcal: dto.perServingKcal,
                            proteinG: dto.perServingProteinG,
                            carbsG: dto.perServingCarbsG,
                            fatG: dto.perServingFatG
                        ),
                        coverFileName: dto.coverFileName,
                        isFavorite: dto.isFavorite,
                        cookedCount: dto.cookedCount,
                        folderName: dto.folderName,
                        createdAt: SyncTimestamp.fromMs(dto.createdAtMs),
                        updatedAt: SyncTimestamp.fromMs(dto.updatedAtMs)
                    )
                    context.insert(created)
                    recipesById[id] = created
                }

            case .mealPlanEntry:
                guard let dto = try? payload.decodeDTO(SyncMealPlanEntryDTO.self),
                      let id = UUID(uuidString: dto.id) else { continue }
                if let existing = plansById[id] {
                    existing.dateKey = dto.dateKey
                    existing.slotRaw = dto.slotRaw
                    existing.sortOrder = dto.sortOrder
                    existing.isSkipped = dto.isSkipped
                    existing.recipeId = dto.recipeId.flatMap(UUID.init(uuidString:))
                    existing.customTitle = dto.customTitle
                    existing.servings = dto.servings
                    existing.kcal = dto.kcal
                    existing.proteinG = dto.proteinG
                    existing.carbsG = dto.carbsG
                    existing.fatG = dto.fatG
                    existing.isCompleted = dto.isCompleted
                    existing.inventoryDeducted = dto.inventoryDeducted
                    existing.deductionSnapshot = dto.deductionSnapshot
                    existing.updatedAt = SyncTimestamp.fromMs(dto.updatedAtMs)
                } else {
                    let created = MealPlanEntry(
                        id: id,
                        dateKey: dto.dateKey,
                        slot: MealSlot(rawValue: dto.slotRaw) ?? .lunch,
                        sortOrder: dto.sortOrder,
                        isSkipped: dto.isSkipped,
                        recipeId: dto.recipeId.flatMap(UUID.init(uuidString:)),
                        customTitle: dto.customTitle,
                        servings: dto.servings,
                        nutrition: NutritionSnapshot(kcal: dto.kcal, proteinG: dto.proteinG, carbsG: dto.carbsG, fatG: dto.fatG),
                        isCompleted: dto.isCompleted,
                        inventoryDeducted: dto.inventoryDeducted,
                        deductionSnapshot: dto.deductionSnapshot,
                        updatedAt: SyncTimestamp.fromMs(dto.updatedAtMs)
                    )
                    context.insert(created)
                    plansById[id] = created
                }

            case .cookwareItem:
                guard let dto = try? payload.decodeDTO(SyncCookwareItemDTO.self),
                      let id = UUID(uuidString: dto.id) else { continue }
                if let existing = cookwareById[id] {
                    existing.code = dto.code
                    existing.name = dto.name
                    existing.categoryRaw = dto.categoryRaw
                    existing.iconName = dto.iconName
                    existing.isOwned = dto.isOwned
                    existing.isBuiltIn = dto.isBuiltIn
                    existing.sortOrder = dto.sortOrder
                    existing.updatedAt = SyncTimestamp.fromMs(dto.updatedAtMs)
                } else {
                    let created = CookwareItem(
                        id: id,
                        code: dto.code,
                        name: dto.name,
                        category: CookwareCategory(rawValue: dto.categoryRaw) ?? .electric,
                        iconName: dto.iconName,
                        isOwned: dto.isOwned,
                        isBuiltIn: dto.isBuiltIn,
                        sortOrder: dto.sortOrder,
                        updatedAt: SyncTimestamp.fromMs(dto.updatedAtMs)
                    )
                    context.insert(created)
                    cookwareById[id] = created
                }

            case .barcodeCatalog:
                guard let dto = try? payload.decodeDTO(SyncBarcodeCatalogDTO.self),
                      let id = UUID(uuidString: dto.id) else { continue }
                if let existing = barcodesById[id] {
                    existing.barcode = dto.barcode
                    existing.name = dto.name
                    existing.brand = dto.brand
                    existing.itemKindRaw = dto.itemKindRaw
                    existing.categoryTag = dto.categoryTag
                    existing.defaultQuantity = dto.defaultQuantity
                    existing.defaultUnitRaw = dto.defaultUnitRaw
                    existing.defaultShelfLifeDays = dto.defaultShelfLifeDays
                    existing.openedShelfLifeDays = dto.openedShelfLifeDays
                    existing.nutritionBasisRaw = dto.nutritionBasisRaw
                    existing.kcal = dto.kcal
                    existing.proteinG = dto.proteinG
                    existing.carbsG = dto.carbsG
                    existing.fatG = dto.fatG
                    existing.lastKnownPrice = dto.lastKnownPrice
                    existing.sourceRaw = dto.sourceRaw
                    existing.updatedAt = SyncTimestamp.fromMs(dto.updatedAtMs)
                } else {
                    let created = BarcodeCatalogEntry(
                        id: id,
                        barcode: dto.barcode,
                        name: dto.name,
                        brand: dto.brand,
                        itemKind: InventoryItemKind(rawValue: dto.itemKindRaw) ?? .instantMeal,
                        categoryTag: dto.categoryTag,
                        defaultQuantity: dto.defaultQuantity,
                        defaultUnit: MeasurementUnit(rawValue: dto.defaultUnitRaw) ?? .pack,
                        defaultShelfLifeDays: dto.defaultShelfLifeDays,
                        openedShelfLifeDays: dto.openedShelfLifeDays,
                        nutritionBasis: NutritionBasis(rawValue: dto.nutritionBasisRaw) ?? .per100g,
                        nutrition: NutritionSnapshot(kcal: dto.kcal, proteinG: dto.proteinG, carbsG: dto.carbsG, fatG: dto.fatG),
                        lastKnownPrice: dto.lastKnownPrice,
                        source: BarcodeSource(rawValue: dto.sourceRaw) ?? .localHistory,
                        updatedAt: SyncTimestamp.fromMs(dto.updatedAtMs)
                    )
                    context.insert(created)
                    barcodesById[id] = created
                }

            case .userProfile:
                guard let dto = try? payload.decodeDTO(SyncUserProfileDTO.self) else { continue }
                let target: UserProfileSettings
                if let existing = profiles.first {
                    target = existing
                } else {
                    let created = UserProfileSettings(id: UUID(uuidString: dto.id) ?? UUID())
                    context.insert(created)
                    profiles = [created]
                    target = created
                }
                target.defaultServings = dto.defaultServings
                target.defaultGoalRaw = dto.defaultGoalRaw
                target.dailyKcalTarget = dto.dailyKcalTarget
                target.dailyProteinTargetG = dto.dailyProteinTargetG
                target.dailyCarbsTargetG = dto.dailyCarbsTargetG
                target.dailyFatTargetG = dto.dailyFatTargetG
                target.fastingModeRaw = dto.fastingModeRaw
                target.eatingWindowStartMinute = dto.eatingWindowStartMinute
                target.eatingWindowEndMinute = dto.eatingWindowEndMinute
                target.fastingRemindersEnabled = dto.fastingRemindersEnabled
                target.expiryRemindersEnabled = dto.expiryRemindersEnabled
                target.defaultLaunchTabRaw = dto.defaultLaunchTabRaw
                target.expiryLeadDays = dto.expiryLeadDays
                target.reminderHour = dto.reminderHour
                target.reminderMinute = dto.reminderMinute
                target.updatedAt = SyncTimestamp.fromMs(dto.updatedAtMs)

            case .activityLog:
                guard let dto = try? payload.decodeDTO(SyncActivityLogDTO.self),
                      let id = UUID(uuidString: dto.id),
                      logsById[id] == nil else { continue }
                let created = InventoryActivityLog(
                    id: id,
                    itemId: dto.itemId.flatMap(UUID.init(uuidString:)),
                    itemNameSnapshot: dto.itemNameSnapshot,
                    action: InventoryActivityAction(rawValue: dto.actionRaw) ?? .adjusted,
                    deltaQuantity: dto.deltaQuantity,
                    unit: dto.unitRaw.flatMap(MeasurementUnit.init(rawValue:)),
                    priceSnapshot: dto.priceSnapshot,
                    createdAt: SyncTimestamp.fromMs(dto.createdAtMs)
                )
                context.insert(created)
                logsById[id] = created

            case .consumable:
                guard let dto = try? payload.decodeDTO(SyncConsumableDTO.self) else { continue }
                let model = SyncEntityMapper.fromDTO(dto)
                if let idx = consumables.firstIndex(where: { $0.id == model.id }) {
                    consumables[idx] = model
                } else {
                    consumables.append(model)
                }
                consumablesDirty = true

            case .ingredientAlias:
                guard let dto = try? payload.decodeDTO(SyncIngredientAliasDTO.self) else { continue }
                let rule = SyncEntityMapper.fromDTO(dto)
                if let idx = aliases.firstIndex(where: { $0.id == rule.id }) {
                    aliases[idx] = rule
                } else {
                    aliases.append(rule)
                }
                aliasesDirty = true

            case .appPreferences:
                guard let dto = try? payload.decodeDTO(SyncAppPreferencesDTO.self) else { continue }
                _ = recipeFolderStore.saveLibraryTitle(dto.recipeLibraryTitle)
                recipeFolderStore.saveFolders(dto.recipeFolders)
                if let cutoff = dto.seedRecipesClearedAtMs {
                    recipeFolderStore.rememberSeedCleanup(cutoff)
                }
                if let theme = AppThemeColor(rawValue: dto.themeColor) {
                    AppThemeColor.savePersisted(theme)
                }
            }
        }

        // Older phones generated a new UUID on launch. A tombstone alone misses those copies.
        if let cutoff = recipeFolderStore.seedRecipesClearedAtMs {
            for recipe in recipesById.values where RecipeLibrary.isClearedSeed(recipe, through: cutoff) {
                context.delete(recipe)
            }
        }
        try? context.save()
        if consumablesDirty {
            consumableStore.saveAll(consumables)
        }
        if aliasesDirty {
            aliasStore.saveAll(aliases)
        }
    }

    // MARK: - Media Blob Sync

    private func syncMediaFiles(baseURL: URL, token: String, remoteMedia: [SyncMediaMeta]) async {
        let context = modelContainer.mainContext
        var referencedFiles = Set<String>()
        if let items = try? context.fetch(FetchDescriptor<InventoryItem>()) {
            for item in items {
                if let f = item.coverFileName, !f.isEmpty { referencedFiles.insert(f) }
            }
        }
        if let recipes = try? context.fetch(FetchDescriptor<Recipe>()) {
            for r in recipes {
                if let f = r.coverFileName, !f.isEmpty { referencedFiles.insert(f) }
            }
        }

        let remoteNames = Set(remoteMedia.map(\.fileName))

        // 1. Upload local covers missing on cloud
        for fileName in referencedFiles where !remoteNames.contains(fileName) {
            guard let upload = mediaStore.compressedUploadPayload(named: fileName) else { continue }
            var req = URLRequest(url: baseURL.appendingPathComponent("api/media/\(fileName)"))
            req.httpMethod = "PUT"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue(upload.contentType, forHTTPHeaderField: "Content-Type")
            req.httpBody = upload.data
            _ = try? await session.data(for: req)
        }

        // 2. Download remote covers missing locally
        for fileName in referencedFiles where remoteNames.contains(fileName) && !mediaStore.fileExists(named: fileName) {
            var req = URLRequest(url: baseURL.appendingPathComponent("api/media/\(fileName)"))
            req.httpMethod = "GET"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               !data.isEmpty {
                try? mediaStore.saveExactFileData(data, fileName: fileName)
            }
        }
    }

    // MARK: - Networking Helpers

    private func authenticate(baseURL: URL, passphrase: String, deviceId: String) async throws -> SyncLoginResponse {
        let req = SyncLoginRequest(passphrase: passphrase, deviceId: deviceId)
        return try await sendJSON(
            url: baseURL.appendingPathComponent("api/auth/login"),
            method: "POST",
            token: nil,
            body: req,
            responseType: SyncLoginResponse.self
        )
    }

    private func ensureValidToken(baseURL: URL) async throws -> String {
        if let token = configStore.loadSessionToken(), !token.isEmpty {
            return token
        }
        guard let passphrase = configStore.loadPassphrase(), !passphrase.isEmpty else {
            throw CloudSyncError.missingCredentials
        }
        let loginRes = try await authenticate(baseURL: baseURL, passphrase: passphrase, deviceId: config.deviceId)
        try? configStore.saveSessionToken(loginRes.token)
        return loginRes.token
    }

    private func sendJSON<Req: Encodable, Res: Decodable>(
        url: URL,
        method: String,
        token: String?,
        body: Req?,
        responseType: Res.Type
    ) async throws -> Res {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 25
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(body)
        }

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw CloudSyncError.serverError(0, "无效的 HTTP 响应")
        }

        if http.statusCode == 401 {
            // Re-login once automatically if we have a saved passphrase and previously sent a token
            if token != nil,
               let passphrase = configStore.loadPassphrase(),
               !passphrase.isEmpty,
               let baseURL = config.normalizedBaseURL,
               !url.path.hasSuffix("/api/auth/login") {
                let refreshed = try await authenticate(baseURL: baseURL, passphrase: passphrase, deviceId: config.deviceId)
                try? configStore.saveSessionToken(refreshed.token)
                return try await sendJSON(url: url, method: method, token: refreshed.token, body: body, responseType: responseType)
            }
            throw CloudSyncError.unauthorized
        }

        guard (200..<300).contains(http.statusCode) else {
            let errPayload = try? JSONDecoder().decode(CloudSyncErrorPayload.self, from: data)
            throw CloudSyncError.serverError(http.statusCode, errPayload?.error ?? "")
        }

        return try JSONDecoder().decode(responseType, from: data)
    }
}

import CryptoKit
import Foundation
import os

struct SyncOutboxState: Codable, Hashable, Sendable {
    /// Pending mutations coalesced by compound key (`entityType:ENTITY_ID`).
    var pendingByKey: [String: SyncChangeWire] = [:]
    /// Last synced SHA-256 content fingerprints by compound key.
    var knownHashesByKey: [String: String] = [:]
}

/// Captures a point-in-time snapshot of one local entity for diffing & hashing.
struct SyncSnapshotItem: Sendable {
    var entityType: SyncEntityType
    var entityId: String
    var updatedAtMs: Int64
    var payload: SyncJSONValue
    var contentHash: String

    var compoundKey: String {
        "\(entityType.rawValue):\(entityId.uppercased())"
    }

    static func make<T: Encodable>(
        entityType: SyncEntityType,
        entityId: String,
        updatedAtMs: Int64,
        dto: T
    ) throws -> SyncSnapshotItem {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(dto)
        let digest = SHA256.hash(data: data)
        let hash = digest.map { String(format: "%02x", $0) }.joined()
        let jsonValue = try JSONDecoder().decode(SyncJSONValue.self, from: data)
        return SyncSnapshotItem(
            entityType: entityType,
            entityId: entityId.uppercased(),
            updatedAtMs: updatedAtMs,
            payload: jsonValue,
            contentHash: hash
        )
    }
}

/// Persistent offline-first outbox with content-hash diffing & explicit delete tombstones.
final class SyncOutboxStore: Sendable {
    private let fileURLOverride: URL?
    private let stateLock: OSAllocatedUnfairLock<SyncOutboxState>

    init(fileURL: URL? = nil) {
        self.fileURLOverride = fileURL
        let initial = Self.loadFromDisk(fileURLOverride: fileURL)
        self.stateLock = OSAllocatedUnfairLock(initialState: initial)
    }

    var pendingCount: Int {
        stateLock.withLock { $0.pendingByKey.count }
    }

    var pendingChanges: [SyncChangeWire] {
        let values = stateLock.withLock { Array($0.pendingByKey.values) }
        let order: [SyncEntityType: Int] = [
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
        return values.sorted { lhs, rhs in
            let lo = order[lhs.entityType] ?? 99
            let ro = order[rhs.entityType] ?? 99
            if lo != ro { return lo < ro }
            return lhs.updatedAtMs < rhs.updatedAtMs
        }
    }

    /// Computes diff between current local state and last known synced fingerprints,
    /// coalescing upserts & delete tombstones into the persistent outbox.
    @discardableResult
    func captureLocalDiff(currentItems: [SyncSnapshotItem], nowMs: Int64 = SyncTimestamp.nowMs()) -> Int {
        var currentMap: [String: SyncSnapshotItem] = [:]
        currentMap.reserveCapacity(currentItems.count)
        for item in currentItems {
            currentMap[item.compoundKey] = item
        }

        let (enqueued, snapshotToSave): (Int, SyncOutboxState?) = stateLock.withLock { state in
            var count = 0

            // 1. Detect newly created or modified entities
            for (key, item) in currentMap {
                let knownHash = state.knownHashesByKey[key]
                if knownHash != item.contentHash {
                    let effectiveTs = max(item.updatedAtMs, nowMs)
                    state.pendingByKey[key] = SyncChangeWire(
                        seq: nil,
                        entityType: item.entityType,
                        entityId: item.entityId,
                        op: .upsert,
                        payload: item.payload,
                        updatedAtMs: effectiveTs,
                        deletedAtMs: nil,
                        originDeviceId: nil
                    )
                    state.knownHashesByKey[key] = item.contentHash
                    count += 1
                }
            }

            // 2. Detect deletions compared to previously known synced entities
            let removedKeys = state.knownHashesByKey.keys.filter { currentMap[$0] == nil }
            for key in removedKeys {
                let parts = key.split(separator: ":", maxSplits: 1)
                guard parts.count == 2,
                      let entityType = SyncEntityType(rawValue: String(parts[0])) else {
                    state.knownHashesByKey.removeValue(forKey: key)
                    continue
                }
                if entityType == .userProfile || entityType == .appPreferences || entityType == .activityLog {
                    state.knownHashesByKey.removeValue(forKey: key)
                    continue
                }
                let entityId = String(parts[1])
                state.pendingByKey[key] = SyncChangeWire(
                    seq: nil,
                    entityType: entityType,
                    entityId: entityId,
                    op: .delete,
                    payload: nil,
                    updatedAtMs: nowMs,
                    deletedAtMs: nowMs,
                    originDeviceId: nil
                )
                state.knownHashesByKey.removeValue(forKey: key)
                count += 1
            }

            return (count, count > 0 ? state : nil)
        }

        if let snapshotToSave {
            Self.saveToDisk(snapshotToSave, fileURLOverride: fileURLOverride)
        }
        return enqueued
    }

    /// Removes acknowledged changes from the outbox after a successful `/api/sync/push`.
    func acknowledge(_ pushed: [SyncChangeWire]) {
        guard !pushed.isEmpty else { return }
        let snapshot = stateLock.withLock { state -> SyncOutboxState in
            for item in pushed {
                let key = item.compoundKey
                if let current = state.pendingByKey[key], current.updatedAtMs <= item.updatedAtMs {
                    state.pendingByKey.removeValue(forKey: key)
                }
            }
            return state
        }
        Self.saveToDisk(snapshot, fileURLOverride: fileURLOverride)
    }

    /// Rebuilds known content hashes directly from current local state without queueing mutations.
    /// Used right after bootstrap or applying remote changes to avoid echo loops.
    func resetKnownHashes(from currentItems: [SyncSnapshotItem], clearPending: Bool = false) {
        let snapshot = stateLock.withLock { state -> SyncOutboxState in
            var next: [String: String] = [:]
            next.reserveCapacity(currentItems.count)
            for item in currentItems {
                next[item.compoundKey] = item.contentHash
            }
            state.knownHashesByKey = next
            if clearPending {
                state.pendingByKey = [:]
            }
            return state
        }
        Self.saveToDisk(snapshot, fileURLOverride: fileURLOverride)
    }

    func clearAll() {
        let empty = SyncOutboxState()
        stateLock.withLock { $0 = empty }
        Self.saveToDisk(empty, fileURLOverride: fileURLOverride)
    }

    // MARK: - Persistence

    private static func storageURL(fileURLOverride: URL?) -> URL? {
        if let fileURLOverride { return fileURLOverride }
        guard let base = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else { return nil }
        let dir = base.appendingPathComponent("FreshGrid", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("cloud_sync_outbox.json")
    }

    private static func loadFromDisk(fileURLOverride: URL?) -> SyncOutboxState {
        guard let url = storageURL(fileURLOverride: fileURLOverride),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(SyncOutboxState.self, from: data) else {
            return SyncOutboxState()
        }
        return decoded
    }

    private static func saveToDisk(_ state: SyncOutboxState, fileURLOverride: URL?) {
        guard let url = storageURL(fileURLOverride: fileURLOverride),
              let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: url, options: [.atomic])
    }
}

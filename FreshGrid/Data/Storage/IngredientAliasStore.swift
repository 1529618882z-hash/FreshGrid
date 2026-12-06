import Foundation
import os

struct IngredientAliasRule: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var recipeTerm: String
    var inventoryTerm: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        recipeTerm: String,
        inventoryTerm: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.recipeTerm = recipeTerm
        self.inventoryTerm = inventoryTerm
        self.createdAt = createdAt
    }
}

struct IngredientAliasStore: Sendable {
    static let defaultStorageKey = "freshgrid.matcher.customAliases"

    private let storageKey: String

    init(storageKey: String = Self.defaultStorageKey) {
        self.storageKey = storageKey
    }

    func loadAll() -> [IngredientAliasRule] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([IngredientAliasRule].self, from: data) else {
            return []
        }
        return sanitized(decoded)
    }

    func saveAll(_ rules: [IngredientAliasRule]) {
        let cleaned = sanitized(rules)
        if let data = try? JSONEncoder().encode(cleaned) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
        if storageKey == Self.defaultStorageKey {
            ActiveIngredientAliasRegistry.set(cleaned)
        }
    }

    @discardableResult
    func add(recipeTerm: String, inventoryTerm: String) -> [IngredientAliasRule] {
        let left = cleanTerm(recipeTerm)
        let right = cleanTerm(inventoryTerm)
        var current = loadAll()
        guard !left.isEmpty, !right.isEmpty else { return current }
        let leftKey = normalizeKey(left)
        let rightKey = normalizeKey(right)
        guard leftKey != rightKey else { return current }

        let exists = current.contains { rule in
            let rLeft = normalizeKey(rule.recipeTerm)
            let rRight = normalizeKey(rule.inventoryTerm)
            return (rLeft == leftKey && rRight == rightKey)
                || (rLeft == rightKey && rRight == leftKey)
        }
        if !exists {
            current.insert(IngredientAliasRule(recipeTerm: left, inventoryTerm: right), at: 0)
            saveAll(current)
        }
        return current
    }

    @discardableResult
    func delete(id: UUID) -> [IngredientAliasRule] {
        var current = loadAll()
        current.removeAll { $0.id == id }
        saveAll(current)
        return current
    }

    private func sanitized(_ rules: [IngredientAliasRule]) -> [IngredientAliasRule] {
        var seen = Set<String>()
        var result: [IngredientAliasRule] = []
        for rule in rules {
            let left = cleanTerm(rule.recipeTerm)
            let right = cleanTerm(rule.inventoryTerm)
            guard !left.isEmpty, !right.isEmpty else { continue }
            let leftKey = normalizeKey(left)
            let rightKey = normalizeKey(right)
            guard leftKey != rightKey else { continue }
            let pairKey = leftKey < rightKey ? "\(leftKey)|\(rightKey)" : "\(rightKey)|\(leftKey)"
            if seen.insert(pairKey).inserted {
                result.append(
                    IngredientAliasRule(
                        id: rule.id,
                        recipeTerm: left,
                        inventoryTerm: right,
                        createdAt: rule.createdAt
                    )
                )
            }
        }
        return result
    }

    private func cleanTerm(_ raw: String) -> String {
        String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
    }

    private func normalizeKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
    }
}

struct CompiledIngredientAliasRule: Sendable {
    let rule: IngredientAliasRule
    let leftRaw: String
    let leftStripped: String
    let leftCore: String
    let rightRaw: String
    let rightStripped: String
    let rightCore: String

    func matches(
        queryRaw: String,
        queryStripped: String,
        queryCore: String,
        itemRaw: String,
        itemStripped: String,
        itemCore: String
    ) -> Bool {
        let forward = Self.sideMatches(
            raw: queryRaw, stripped: queryStripped, core: queryCore,
            targetRaw: leftRaw, targetStripped: leftStripped, targetCore: leftCore
        ) && Self.sideMatches(
            raw: itemRaw, stripped: itemStripped, core: itemCore,
            targetRaw: rightRaw, targetStripped: rightStripped, targetCore: rightCore
        )
        if forward { return true }

        return Self.sideMatches(
            raw: queryRaw, stripped: queryStripped, core: queryCore,
            targetRaw: rightRaw, targetStripped: rightStripped, targetCore: rightCore
        ) && Self.sideMatches(
            raw: itemRaw, stripped: itemStripped, core: itemCore,
            targetRaw: leftRaw, targetStripped: leftStripped, targetCore: leftCore
        )
    }

    private static func sideMatches(
        raw: String,
        stripped: String,
        core: String,
        targetRaw: String,
        targetStripped: String,
        targetCore: String
    ) -> Bool {
        if raw == targetRaw { return true }
        if !stripped.isEmpty && !targetStripped.isEmpty && stripped == targetStripped { return true }
        if !core.isEmpty && !targetCore.isEmpty && core == targetCore { return true }
        return false
    }
}

enum ActiveIngredientAliasRegistry {
    private static let lock = OSAllocatedUnfairLock<[CompiledIngredientAliasRule]>(
        initialState: compile(IngredientAliasStore().loadAll())
    )

    static func current() -> [IngredientAliasRule] {
        lock.withLock { $0.map(\.rule) }
    }

    static func compiledSnapshot() -> [CompiledIngredientAliasRule] {
        lock.withLock { $0 }
    }

    static func set(_ rules: [IngredientAliasRule]) {
        let compiled = compile(rules)
        lock.withLock { $0 = compiled }
    }

    private static func compile(_ rules: [IngredientAliasRule]) -> [CompiledIngredientAliasRule] {
        rules.map { rule in
            let leftRaw = RecipeMatcher.normalizeLiteralPublic(rule.recipeTerm)
            let leftStripped = RecipeMatcher.normalizeStrippedPublic(rule.recipeTerm)
            let leftCore = RecipeMatcher.canonicalCore(rule.recipeTerm)
            let rightRaw = RecipeMatcher.normalizeLiteralPublic(rule.inventoryTerm)
            let rightStripped = RecipeMatcher.normalizeStrippedPublic(rule.inventoryTerm)
            let rightCore = RecipeMatcher.canonicalCore(rule.inventoryTerm)
            return CompiledIngredientAliasRule(
                rule: rule,
                leftRaw: leftRaw,
                leftStripped: leftStripped,
                leftCore: leftCore,
                rightRaw: rightRaw,
                rightStripped: rightStripped,
                rightCore: rightCore
            )
        }
    }
}

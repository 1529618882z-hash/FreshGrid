import Foundation
import SwiftData

@MainActor
final class SwiftDataInventoryRepository: InventoryRepositoryProtocol {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetchZones(includeArchived: Bool = false) throws -> [StorageZone] {
        let descriptor = FetchDescriptor<StorageZone>(
            sortBy: [SortDescriptor(\.sortOrder, order: .forward)]
        )
        let all = try context.fetch(descriptor)
        return includeArchived ? all : all.filter { !$0.isArchived }
    }

    func saveZone(_ zone: StorageZone) throws {
        zone.updatedAt = Date()
        if zone.modelContext == nil {
            context.insert(zone)
        }
        try context.save()
    }

    func reorderZones(_ orderedZones: [StorageZone]) throws {
        for (idx, zone) in orderedZones.enumerated() {
            zone.sortOrder = idx
            zone.updatedAt = Date()
        }
        try context.save()
    }

    func archiveZone(_ zone: StorageZone, migrateItemsTo targetZone: StorageZone?) throws {
        let itemsToMove = zone.activeItems
        for item in itemsToMove {
            item.zone = targetZone
            item.updatedAt = Date()
        }
        zone.isArchived = true
        zone.updatedAt = Date()
        try context.save()
    }

    func fetchActiveItems() throws -> [InventoryItem] {
        let activeRaw = InventoryStatus.active.rawValue
        let descriptor = FetchDescriptor<InventoryItem>(
            predicate: #Predicate { $0.statusRaw == activeRaw },
            sortBy: [SortDescriptor(\.addedAt, order: .reverse)]
        )
        let fetched = try context.fetch(descriptor)
        return fetched.sorted { lhs, rhs in
            let lDate = lhs.expiryAt ?? .distantFuture
            let rDate = rhs.expiryAt ?? .distantFuture
            if lDate != rDate { return lDate < rDate }
            return lhs.addedAt > rhs.addedAt
        }
    }

    func fetchExpiringItems(withinDays days: Int = 3) throws -> [InventoryItem] {
        let items = try fetchActiveItems()
        return items.filter { item in
            guard let left = item.daysRemaining() else { return false }
            return left <= days
        }
    }

    func fetchItem(id: UUID) throws -> InventoryItem? {
        let descriptor = FetchDescriptor<InventoryItem>(
            predicate: #Predicate { $0.id == id }
        )
        return try context.fetch(descriptor).first
    }

    func addItem(_ item: InventoryItem) throws {
        item.updatedAt = Date()
        context.insert(item)
        let log = InventoryActivityLog(
            itemId: item.id,
            itemNameSnapshot: item.name,
            action: .added,
            deltaQuantity: item.measureMode == .exact ? item.quantity : nil,
            unit: item.measureMode == .exact ? item.unit : nil,
            priceSnapshot: item.totalPrice ?? item.unitPrice
        )
        context.insert(log)
        try context.save()
    }

    func updateItem(_ item: InventoryItem, logAction: InventoryActivityAction? = nil, delta: Double? = nil) throws {
        item.updatedAt = Date()
        if let logAction {
            let log = InventoryActivityLog(
                itemId: item.id,
                itemNameSnapshot: item.name,
                action: logAction,
                deltaQuantity: delta,
                unit: item.measureMode == .exact ? item.unit : nil,
                priceSnapshot: item.totalPrice ?? item.unitPrice
            )
            context.insert(log)
        }
        try context.save()
    }

    func markConsumed(_ item: InventoryItem) throws {
        let previousQty = item.quantity
        item.status = .consumed
        if item.measureMode == .exact {
            item.quantity = 0
        } else {
            item.fuzzyLevel = .empty
            item.remainingPercent = 0
        }
        item.updatedAt = Date()
        let log = InventoryActivityLog(
            itemId: item.id,
            itemNameSnapshot: item.name,
            action: .consumedAll,
            deltaQuantity: item.measureMode == .exact ? -previousQty : nil,
            unit: item.measureMode == .exact ? item.unit : nil,
            priceSnapshot: item.totalPrice ?? item.unitPrice
        )
        context.insert(log)
        try context.save()
    }

    func markDiscarded(_ item: InventoryItem) throws {
        let previousQty = item.quantity
        item.status = .discarded
        item.updatedAt = Date()
        let log = InventoryActivityLog(
            itemId: item.id,
            itemNameSnapshot: item.name,
            action: .discardedExpired,
            deltaQuantity: item.measureMode == .exact ? -previousQty : nil,
            unit: item.measureMode == .exact ? item.unit : nil,
            priceSnapshot: item.totalPrice ?? item.unitPrice
        )
        context.insert(log)
        try context.save()
    }

    func applyDeductions(_ candidates: [DeductionCandidate]) throws {
        for candidate in candidates where candidate.isSelected {
            guard let item = try fetchItem(id: candidate.itemId),
                  item.status == .active else { continue }

            switch item.measureMode {
            case .exact:
                let deduct = max(0, candidate.suggestedDeduction)
                guard deduct > 0 else { continue }
                let remaining = max(0, ((item.quantity - deduct) * 10).rounded() / 10)
                item.quantity = remaining
                let exhausted = remaining <= 0.001
                if exhausted {
                    item.status = .consumed
                }
                item.updatedAt = Date()
                context.insert(
                    InventoryActivityLog(
                        itemId: item.id,
                        itemNameSnapshot: item.name,
                        action: exhausted ? .consumedAll : .deducted,
                        deltaQuantity: -deduct,
                        unit: item.unit
                    )
                )

            case .fuzzyLevel:
                guard candidate.targetFuzzyLevel != item.fuzzyLevel else { continue }
                item.fuzzyLevel = candidate.targetFuzzyLevel
                let exhausted = candidate.targetFuzzyLevel == .empty
                if exhausted {
                    item.status = .consumed
                }
                item.updatedAt = Date()
                context.insert(
                    InventoryActivityLog(
                        itemId: item.id,
                        itemNameSnapshot: item.name,
                        action: exhausted ? .consumedAll : .deducted
                    )
                )

            case .percentage:
                let clamped = max(0, min(100, candidate.targetPercent))
                guard clamped != item.remainingPercent else { continue }
                item.remainingPercent = clamped
                let exhausted = clamped == 0
                if exhausted {
                    item.status = .consumed
                }
                item.updatedAt = Date()
                context.insert(
                    InventoryActivityLog(
                        itemId: item.id,
                        itemNameSnapshot: item.name,
                        action: exhausted ? .consumedAll : .deducted
                    )
                )
            }
        }
        try context.save()
    }

    func searchActiveItems(query: String) throws -> [InventoryItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let items = try fetchActiveItems()
        guard !trimmed.isEmpty else { return items }
        return items.filter { item in
            item.name.lowercased().contains(trimmed)
                || (item.brand?.lowercased().contains(trimmed) ?? false)
                || item.categoryTag.lowercased().contains(trimmed)
                || (item.zone?.name.lowercased().contains(trimmed) ?? false)
                || item.notes.lowercased().contains(trimmed)
                || (item.barcode?.contains(trimmed) ?? false)
        }
    }
}

@MainActor
final class SwiftDataBarcodeRepository: BarcodeRepositoryProtocol {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func findLocal(barcode: String) throws -> BarcodeCatalogEntry? {
        let cleaned = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let descriptor = FetchDescriptor<BarcodeCatalogEntry>(
            predicate: #Predicate { $0.barcode == cleaned },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        return try context.fetch(descriptor).first
    }

    func upsertLocal(from item: InventoryItem, source: BarcodeSource) throws {
        guard let rawBarcode = item.barcode?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawBarcode.isEmpty else { return }

        let shelfDays = ShelfLifeCalculator.daysRemaining(expiryAt: item.expiryAt, referenceDate: item.addedAt)

        if let existing = try findLocal(barcode: rawBarcode) {
            existing.name = item.name
            existing.brand = item.brand
            existing.itemKindRaw = item.itemKindRaw
            existing.categoryTag = item.categoryTag
            if item.measureMode == .exact && item.quantity > 0 {
                existing.defaultQuantity = item.quantity
                existing.defaultUnitRaw = item.unitRaw
            }
            if let shelfDays, shelfDays > 0 {
                if item.isOpened {
                    existing.openedShelfLifeDays = shelfDays
                } else {
                    existing.defaultShelfLifeDays = shelfDays
                }
            }
            existing.nutritionBasisRaw = item.nutritionBasisRaw
            existing.kcal = item.kcal
            existing.proteinG = item.proteinG
            existing.carbsG = item.carbsG
            existing.fatG = item.fatG
            if let price = item.totalPrice ?? item.unitPrice {
                existing.lastKnownPrice = price
            }
            existing.sourceRaw = source.rawValue
            existing.updatedAt = Date()
        } else {
            let entry = BarcodeCatalogEntry(
                barcode: rawBarcode,
                name: item.name,
                brand: item.brand,
                itemKind: item.itemKind,
                categoryTag: item.categoryTag,
                defaultQuantity: item.measureMode == .exact ? item.quantity : 1,
                defaultUnit: item.unit,
                defaultShelfLifeDays: (!item.isOpened ? shelfDays : nil),
                openedShelfLifeDays: (item.isOpened ? shelfDays : nil),
                nutritionBasis: item.nutritionBasis,
                nutrition: item.nutrition,
                lastKnownPrice: item.totalPrice ?? item.unitPrice,
                source: source
            )
            context.insert(entry)
        }
        try context.save()
    }

    func upsertLocal(result: BarcodeLookupResult) throws {
        if let existing = try findLocal(barcode: result.barcode) {
            existing.name = result.name
            existing.brand = result.brand
            existing.itemKindRaw = result.itemKind.rawValue
            existing.categoryTag = result.categoryTag
            existing.defaultQuantity = result.defaultQuantity
            existing.defaultUnitRaw = result.defaultUnit.rawValue
            existing.defaultShelfLifeDays = result.defaultShelfLifeDays
            existing.openedShelfLifeDays = result.openedShelfLifeDays
            existing.nutritionBasisRaw = result.nutritionBasis.rawValue
            existing.kcal = result.nutrition.kcal
            existing.proteinG = result.nutrition.proteinG
            existing.carbsG = result.nutrition.carbsG
            existing.fatG = result.nutrition.fatG
            existing.lastKnownPrice = result.lastKnownPrice ?? existing.lastKnownPrice
            existing.sourceRaw = result.source.rawValue
            existing.updatedAt = Date()
        } else {
            context.insert(
                BarcodeCatalogEntry(
                    barcode: result.barcode,
                    name: result.name,
                    brand: result.brand,
                    itemKind: result.itemKind,
                    categoryTag: result.categoryTag,
                    defaultQuantity: result.defaultQuantity,
                    defaultUnit: result.defaultUnit,
                    defaultShelfLifeDays: result.defaultShelfLifeDays,
                    openedShelfLifeDays: result.openedShelfLifeDays,
                    nutritionBasis: result.nutritionBasis,
                    nutrition: result.nutrition,
                    lastKnownPrice: result.lastKnownPrice,
                    source: result.source
                )
            )
        }
        try context.save()
    }
}

@MainActor
final class SwiftDataCookwareRepository: CookwareRepositoryProtocol {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetchAll() throws -> [CookwareItem] {
        let descriptor = FetchDescriptor<CookwareItem>(
            sortBy: [SortDescriptor(\.sortOrder, order: .forward)]
        )
        return try context.fetch(descriptor)
    }

    func fetchOwnedCodes() throws -> Set<String> {
        let items = try fetchAll().filter(\.isOwned)
        return Set(items.compactMap { $0.code.isEmpty ? $0.name : $0.code })
    }

    func toggleOwned(_ cookware: CookwareItem) throws {
        cookware.isOwned.toggle()
        cookware.updatedAt = Date()
        try context.save()
    }

    func addCustom(name: String, category: CookwareCategory, iconName: String) throws -> CookwareItem {
        let all = try fetchAll()
        let nextOrder = (all.map(\.sortOrder).max() ?? 0) + 1
        let item = CookwareItem(
            code: "",
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category,
            iconName: iconName,
            isOwned: true,
            isBuiltIn: false,
            sortOrder: nextOrder
        )
        context.insert(item)
        try context.save()
        return item
    }

    func deleteCustom(_ cookware: CookwareItem) throws {
        guard !cookware.isBuiltIn else { return }
        context.delete(cookware)
        try context.save()
    }
}

@MainActor
final class SwiftDataRecipeRepository: RecipeRepositoryProtocol {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetchAll() throws -> [Recipe] {
        let descriptor = FetchDescriptor<Recipe>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        let fetched = try context.fetch(descriptor)
        return fetched.sorted { lhs, rhs in
            if lhs.isFavorite != rhs.isFavorite {
                return lhs.isFavorite && !rhs.isFavorite
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    func fetchRecipe(id: UUID) throws -> Recipe? {
        let descriptor = FetchDescriptor<Recipe>(
            predicate: #Predicate { $0.id == id }
        )
        return try context.fetch(descriptor).first
    }

    func saveGeneratedRecipe(_ snapshot: RecipeSnapshot, favorite: Bool = true) throws -> Recipe {
        if let existing = try fetchRecipe(id: snapshot.id) {
            existing.isFavorite = favorite
            existing.updatedAt = Date()
            try context.save()
            return existing
        }
        let recipe = Recipe(
            id: snapshot.id,
            title: snapshot.title,
            summary: snapshot.summary,
            source: snapshot.source,
            baseServings: snapshot.baseServings,
            prepMinutes: snapshot.prepMinutes,
            flavorTags: snapshot.flavorTags,
            goalTags: snapshot.goalTags,
            includesInstantFood: snapshot.includesInstantFood,
            requiredCookwareCodes: snapshot.requiredCookwareCodes,
            ingredients: snapshot.ingredients,
            steps: snapshot.steps,
            qualityStandards: snapshot.qualityStandards,
            perServingNutrition: snapshot.perServingNutrition,
            isFavorite: favorite,
            cookedCount: snapshot.cookedCount,
            folderName: snapshot.folderName
        )
        context.insert(recipe)
        try context.save()
        return recipe
    }

    func upsertRecipe(_ snapshot: RecipeSnapshot) throws -> Recipe {
        if let existing = try fetchRecipe(id: snapshot.id) {
            existing.title = snapshot.title
            existing.summary = snapshot.summary
            existing.source = snapshot.source
            existing.baseServings = max(1, snapshot.baseServings)
            existing.prepMinutes = max(1, snapshot.prepMinutes)
            existing.flavorTags = snapshot.flavorTags
            existing.goalTags = snapshot.goalTags
            existing.includesInstantFood = snapshot.includesInstantFood
            existing.requiredCookwareCodes = snapshot.requiredCookwareCodes
            existing.ingredients = snapshot.ingredients
            existing.steps = snapshot.steps
            existing.qualityStandards = snapshot.qualityStandards
            existing.perServingKcal = max(0, snapshot.perServingNutrition.kcal)
            existing.perServingProteinG = max(0, snapshot.perServingNutrition.proteinG)
            existing.perServingCarbsG = max(0, snapshot.perServingNutrition.carbsG)
            existing.perServingFatG = max(0, snapshot.perServingNutrition.fatG)
            existing.isFavorite = snapshot.isFavorite
            existing.folderName = snapshot.folderName.trimmingCharacters(in: .whitespacesAndNewlines)
            existing.updatedAt = Date()
            try context.save()
            return existing
        }
        return try saveGeneratedRecipe(snapshot, favorite: snapshot.isFavorite)
    }

    func deleteRecipe(id: UUID) throws {
        guard let existing = try fetchRecipe(id: id) else { return }
        context.delete(existing)
        try context.save()
    }

    func toggleFavorite(id: UUID) throws {
        guard let recipe = try fetchRecipe(id: id) else { return }
        recipe.isFavorite.toggle()
        recipe.updatedAt = Date()
        try context.save()
    }

    func updateFolder(recipeId: UUID, folderName: String) throws {
        guard let recipe = try fetchRecipe(id: recipeId) else { return }
        recipe.folderName = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
        recipe.updatedAt = Date()
        try context.save()
    }

    func renameFolder(from oldName: String, to newName: String) throws {
        let cleaned = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !oldName.isEmpty, !cleaned.isEmpty, oldName != cleaned else { return }
        let descriptor = FetchDescriptor<Recipe>(
            predicate: #Predicate { $0.folderName == oldName }
        )
        let matches = try context.fetch(descriptor)
        let now = Date()
        for recipe in matches {
            recipe.folderName = cleaned
            recipe.updatedAt = now
        }
        if !matches.isEmpty {
            try context.save()
        }
    }

    func clearFolder(named folderName: String) throws {
        guard !folderName.isEmpty else { return }
        let descriptor = FetchDescriptor<Recipe>(
            predicate: #Predicate { $0.folderName == folderName }
        )
        let matches = try context.fetch(descriptor)
        let now = Date()
        for recipe in matches {
            recipe.folderName = ""
            recipe.updatedAt = now
        }
        if !matches.isEmpty {
            try context.save()
        }
    }

    func incrementCookedCount(id: UUID) throws {
        guard let recipe = try fetchRecipe(id: id) else { return }
        recipe.cookedCount += 1
        recipe.updatedAt = Date()
        try context.save()
    }

    func searchRecipes(query: String) throws -> [Recipe] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let recipes = try fetchAll()
        guard !trimmed.isEmpty else { return recipes }
        return recipes.filter { recipe in
            recipe.title.lowercased().contains(trimmed)
                || recipe.summary.lowercased().contains(trimmed)
                || recipe.folderName.lowercased().contains(trimmed)
                || recipe.flavorTags.contains(where: { $0.lowercased().contains(trimmed) })
                || recipe.goalTags.contains(where: { $0.lowercased().contains(trimmed) })
                || recipe.ingredients.contains(where: { $0.name.lowercased().contains(trimmed) })
        }
    }
}

@MainActor
final class SwiftDataMealPlanRepository: MealPlanRepositoryProtocol {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetchEntries(for dateKey: String) throws -> [MealPlanEntry] {
        let descriptor = FetchDescriptor<MealPlanEntry>(
            predicate: #Predicate { $0.dateKey == dateKey }
        )
        let list = try context.fetch(descriptor)
        let order = MealSlot.allCases
        return list.sorted {
            (order.firstIndex(of: $0.slot) ?? 0) < (order.firstIndex(of: $1.slot) ?? 0)
        }
    }

    func ensureDefaultSlots(for dateKey: String) throws -> [MealPlanEntry] {
        let existing = try fetchEntries(for: dateKey)
        let existingSlots = Set(existing.map(\.slot))
        var inserted = false
        for slot in MealSlot.allCases where !existingSlots.contains(slot) {
            let entry = MealPlanEntry(
                dateKey: dateKey,
                slot: slot,
                isSkipped: slot == .snack
            )
            context.insert(entry)
            inserted = true
        }
        if inserted {
            try context.save()
        }
        return try fetchEntries(for: dateKey)
    }

    func setSkipped(dateKey: String, slot: MealSlot, isSkipped: Bool) throws {
        let entries = try ensureDefaultSlots(for: dateKey)
        guard let entry = entries.first(where: { $0.slot == slot }) else { return }
        entry.isSkipped = isSkipped
        if isSkipped {
            entry.isCompleted = false
        }
        entry.updatedAt = Date()
        try context.save()
    }

    func assignRecipe(
        dateKey: String,
        slot: MealSlot,
        recipe: RecipeSnapshot,
        servings: Double,
        markCompleted: Bool,
        deducted: Bool
    ) throws {
        let entries = try ensureDefaultSlots(for: dateKey)
        guard let entry = entries.first(where: { $0.slot == slot }) else { return }
        entry.isSkipped = false
        entry.recipeId = recipe.id
        entry.customTitle = recipe.title
        entry.servings = max(0.25, servings)
        entry.nutrition = recipe.perServingNutrition.scaled(by: servings)
        entry.isCompleted = markCompleted
        entry.inventoryDeducted = deducted
        entry.updatedAt = Date()
        try context.save()
    }

    func assignCustomMeal(
        dateKey: String,
        slot: MealSlot,
        title: String,
        nutrition: NutritionSnapshot,
        markCompleted: Bool
    ) throws {
        let entries = try ensureDefaultSlots(for: dateKey)
        guard let entry = entries.first(where: { $0.slot == slot }) else { return }
        entry.isSkipped = false
        entry.recipeId = nil
        entry.customTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.servings = 1.0
        entry.nutrition = nutrition
        entry.isCompleted = markCompleted
        entry.inventoryDeducted = false
        entry.updatedAt = Date()
        try context.save()
    }

    func setCompleted(entry: MealPlanEntry, isCompleted: Bool) throws {
        entry.isCompleted = isCompleted
        if isCompleted {
            entry.isSkipped = false
        }
        entry.updatedAt = Date()
        try context.save()
    }

    func clearMeal(entry: MealPlanEntry) throws {
        entry.recipeId = nil
        entry.customTitle = nil
        entry.servings = 1.0
        entry.nutrition = .zero
        entry.isCompleted = false
        entry.inventoryDeducted = false
        entry.updatedAt = Date()
        try context.save()
    }
}

@MainActor
final class SwiftDataSettingsRepository: SettingsRepositoryProtocol {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func fetchOrCreateSettings() throws -> UserProfileSettings {
        let descriptor = FetchDescriptor<UserProfileSettings>(
            sortBy: [SortDescriptor(\.updatedAt, order: .forward)]
        )
        if let existing = try context.fetch(descriptor).first {
            return existing
        }
        let created = UserProfileSettings()
        context.insert(created)
        try context.save()
        return created
    }

    func saveSettings() throws {
        if let current = try context.fetch(FetchDescriptor<UserProfileSettings>()).first {
            current.updatedAt = Date()
        }
        try context.save()
    }
}

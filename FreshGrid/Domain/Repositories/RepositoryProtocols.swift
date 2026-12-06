import Foundation

@MainActor
protocol InventoryRepositoryProtocol {
    func fetchZones(includeArchived: Bool) throws -> [StorageZone]
    func saveZone(_ zone: StorageZone) throws
    func reorderZones(_ orderedZones: [StorageZone]) throws
    func archiveZone(_ zone: StorageZone, migrateItemsTo targetZone: StorageZone?) throws

    func fetchActiveItems() throws -> [InventoryItem]
    func fetchExpiringItems(withinDays days: Int) throws -> [InventoryItem]
    func fetchItem(id: UUID) throws -> InventoryItem?
    func addItem(_ item: InventoryItem) throws
    func updateItem(_ item: InventoryItem, logAction: InventoryActivityAction?, delta: Double?) throws
    func markConsumed(_ item: InventoryItem) throws
    func markDiscarded(_ item: InventoryItem) throws
    func applyDeductions(_ candidates: [DeductionCandidate]) throws
    @discardableResult
    func applyDeductionsReturningSnapshot(_ candidates: [DeductionCandidate]) throws -> [AppliedInventoryDeduction]
    @discardableResult
    func restoreDeductions(_ records: [AppliedInventoryDeduction]) throws -> Int
    func searchActiveItems(query: String) throws -> [InventoryItem]
}

@MainActor
protocol BarcodeRepositoryProtocol {
    func findLocal(barcode: String) throws -> BarcodeCatalogEntry?
    func upsertLocal(from item: InventoryItem, source: BarcodeSource) throws
    func upsertLocal(result: BarcodeLookupResult) throws
}

@MainActor
protocol CookwareRepositoryProtocol {
    func fetchAll() throws -> [CookwareItem]
    func fetchOwnedCodes() throws -> Set<String>
    func toggleOwned(_ cookware: CookwareItem) throws
    func addCustom(name: String, category: CookwareCategory, iconName: String) throws -> CookwareItem
    func deleteCustom(_ cookware: CookwareItem) throws
}

@MainActor
protocol RecipeRepositoryProtocol {
    func fetchAll() throws -> [Recipe]
    func fetchRecipe(id: UUID) throws -> Recipe?
    func saveGeneratedRecipe(_ snapshot: RecipeSnapshot, favorite: Bool) throws -> Recipe
    func upsertRecipe(_ snapshot: RecipeSnapshot) throws -> Recipe
    func deleteRecipe(id: UUID) throws
    func toggleFavorite(id: UUID) throws
    func updateFolder(recipeId: UUID, folderName: String) throws
    func renameFolder(from oldName: String, to newName: String) throws
    func clearFolder(named folderName: String) throws
    func incrementCookedCount(id: UUID) throws
    func decrementCookedCount(id: UUID) throws
    func searchRecipes(query: String) throws -> [Recipe]
}

@MainActor
protocol MealPlanRepositoryProtocol {
    func fetchEntries(for dateKey: String) throws -> [MealPlanEntry]
    func fetchEntry(id: UUID) throws -> MealPlanEntry?
    func ensureDefaultSlots(for dateKey: String) throws -> [MealPlanEntry]
    func setSkipped(dateKey: String, slot: MealSlot, isSkipped: Bool) throws
    func assignRecipe(dateKey: String, slot: MealSlot, recipe: RecipeSnapshot, servings: Double, markCompleted: Bool, deducted: Bool) throws
    @discardableResult
    func addOrFillRecipe(
        dateKey: String,
        slot: MealSlot,
        targetEntryId: UUID?,
        recipe: RecipeSnapshot,
        servings: Double,
        markCompleted: Bool,
        deducted: Bool,
        snapshot: [AppliedInventoryDeduction]
    ) throws -> MealPlanEntry
    func assignCustomMeal(dateKey: String, slot: MealSlot, title: String, nutrition: NutritionSnapshot, markCompleted: Bool) throws
    @discardableResult
    func addOrFillCustomMeal(
        dateKey: String,
        slot: MealSlot,
        targetEntryId: UUID?,
        title: String,
        nutrition: NutritionSnapshot,
        markCompleted: Bool
    ) throws -> MealPlanEntry
    func setCompleted(entry: MealPlanEntry, isCompleted: Bool) throws
    func updateDeductionState(
        entry: MealPlanEntry,
        isCompleted: Bool,
        deducted: Bool,
        snapshot: [AppliedInventoryDeduction]
    ) throws
    func clearMeal(entry: MealPlanEntry) throws
    func removeMeal(entry: MealPlanEntry) throws
}

@MainActor
protocol SettingsRepositoryProtocol {
    func fetchOrCreateSettings() throws -> UserProfileSettings
    func saveSettings() throws
}

protocol OpenFoodFactsServiceProtocol: Sendable {
    func lookup(barcode: String) async throws -> BarcodeLookupResult?
}

protocol AIServiceProtocol: Sendable {
    func testConnection() async throws -> (latencyMs: Int, model: String)
    func estimateShelfLifeDays(name: String, itemKind: InventoryItemKind, zoneType: StorageZoneType, isOpened: Bool) async throws -> Int
    func estimateFoodNutrition(name: String, foodGroup: FoodCategoryGroup, zoneType: StorageZoneType, isOpened: Bool) async throws -> EstimatedFoodInfo
    func recognizeItems(imagesJPEGData: [Data], barcodeHint: String?) async throws -> [RecognizedItemDraft]
    func parseReceipt(imagesJPEGData: [Data]) async throws -> (merchant: String?, items: [RecognizedItemDraft])
    func recommendRecipes(
        inventory: [InventoryItemSnapshot],
        ownedCookwareNames: [String],
        filter: RecommendationFilter,
        remainingDailyBudget: NutritionSnapshot?
    ) async throws -> [RecipeSnapshot]
    func parseRecipeText(_ rawText: String) async throws -> RecipeSnapshot
    func optimizeRecipeSOP(_ recipe: RecipeSnapshot) async throws -> RecipeSnapshot
    func estimateRecipeNutrition(
        title: String,
        servings: Int,
        ingredients: [RecipeIngredient]
    ) async throws -> (ingredients: [RecipeIngredient], perServing: NutritionSnapshot)
}

protocol CutoutServiceProtocol: Sendable {
    func generateCutoutPNG(from imageData: Data) async -> (data: Data, usedForegroundMask: Bool)
}

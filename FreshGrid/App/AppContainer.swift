import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class AppContainer {
    static let shared = AppContainer(modelContainer: AppModelContainerFactory.shared)

    let modelContainer: ModelContainer
    let inventory: any InventoryRepositoryProtocol
    let barcode: any BarcodeRepositoryProtocol
    let cookware: any CookwareRepositoryProtocol
    let recipe: any RecipeRepositoryProtocol
    let mealPlan: any MealPlanRepositoryProtocol
    let settings: any SettingsRepositoryProtocol

    let aiConfigStore: AIConfigurationStore
    let aiService: any AIServiceProtocol
    let barcodeConfigStore: BarcodeSourceConfigStore
    let recipeFolderStore: RecipeFolderStore
    let consumableStore: ConsumableCountdownStore
    let aliasStore: IngredientAliasStore
    let barcodeLookup: OpenFoodFactsService
    let openFoodFacts: any OpenFoodFactsServiceProtocol
    let cutoutService: any CutoutServiceProtocol
    let mediaStore: MediaFileStore
    let cloudSyncConfigStore: CloudSyncConfigStore
    let cloudSyncEngine: CloudSyncEngine

    let shelfLifeRules: [ShelfLifeRule]

    var selectedTab: AppTab = .fridge
    var pendingQuickAddTrigger: Bool = false
    var pendingRandomRecommendTrigger: Bool = false
    var dataRevision: Int = 0
    var aiConfigRevision: Int = 0
    var barcodeConfigRevision: Int = 0
    var recipeLibraryTitle: String
    var recipeFolders: [String]
    var consumables: [ConsumableCountdown]
    var customAliases: [IngredientAliasRule]
    var themeColor: AppThemeColor

    @ObservationIgnored private var cachedAIConfig: AIConfiguration
    @ObservationIgnored private var cachedBarcodeConfig: BarcodeSourceConfig

    init(
        modelContainer: ModelContainer,
        aiConfigStore: AIConfigurationStore = AIConfigurationStore(),
        aiService: (any AIServiceProtocol)? = nil,
        barcodeConfigStore: BarcodeSourceConfigStore = BarcodeSourceConfigStore(),
        recipeFolderStore: RecipeFolderStore = RecipeFolderStore(),
        consumableStore: ConsumableCountdownStore = ConsumableCountdownStore(),
        aliasStore: IngredientAliasStore = IngredientAliasStore(),
        openFoodFacts: (any OpenFoodFactsServiceProtocol)? = nil,
        cutoutService: any CutoutServiceProtocol = VisionCutoutService(),
        mediaStore: MediaFileStore = .shared,
        cloudSyncConfigStore: CloudSyncConfigStore = CloudSyncConfigStore(),
        bundle: Bundle = .main
    ) {
        self.modelContainer = modelContainer
        let context = modelContainer.mainContext
        self.inventory = SwiftDataInventoryRepository(context: context)
        self.barcode = SwiftDataBarcodeRepository(context: context)
        self.cookware = SwiftDataCookwareRepository(context: context)
        self.recipe = SwiftDataRecipeRepository(context: context)
        self.mealPlan = SwiftDataMealPlanRepository(context: context)
        self.settings = SwiftDataSettingsRepository(context: context)

        self.aiConfigStore = aiConfigStore
        self.cachedAIConfig = aiConfigStore.load()
        self.aiService = aiService ?? OpenAICompatibleAIService(configStore: aiConfigStore)
        self.barcodeConfigStore = barcodeConfigStore
        self.cachedBarcodeConfig = barcodeConfigStore.load()
        self.recipeFolderStore = recipeFolderStore
        self.recipeLibraryTitle = recipeFolderStore.loadLibraryTitle()
        self.recipeFolders = recipeFolderStore.loadFolders()
        self.consumableStore = consumableStore
        self.consumables = consumableStore.loadAll()
        self.aliasStore = aliasStore
        let loadedAliases = aliasStore.loadAll()
        ActiveIngredientAliasRegistry.set(loadedAliases)
        self.customAliases = loadedAliases
        let initialTheme = AppThemeColor.loadPersisted()
        ActiveThemeRegistry.set(initialTheme)
        self.themeColor = initialTheme
        let multiSource = OpenFoodFactsService(configStore: barcodeConfigStore)
        self.barcodeLookup = multiSource
        self.openFoodFacts = openFoodFacts ?? multiSource
        self.cutoutService = cutoutService
        self.mediaStore = mediaStore
        self.cloudSyncConfigStore = cloudSyncConfigStore
        self.cloudSyncEngine = CloudSyncEngine(
            modelContainer: modelContainer,
            configStore: cloudSyncConfigStore,
            mediaStore: mediaStore,
            consumableStore: consumableStore,
            aliasStore: aliasStore,
            recipeFolderStore: recipeFolderStore
        )
        self.shelfLifeRules = SeedResourceLoader.loadShelfLifeRules(bundle: bundle)

        self.cloudSyncEngine.onRemoteApplied = { [weak self] in
            self?.refreshAfterRemoteSync()
        }

        if let profile = try? self.settings.fetchOrCreateSettings() {
            self.selectedTab = profile.defaultLaunchTab.appTab
        }
    }

    func notifyDataChanged() {
        dataRevision &+= 1
        cloudSyncEngine.onLocalMutation()
    }

    func refreshAfterRemoteSync() {
        recipeLibraryTitle = recipeFolderStore.loadLibraryTitle()
        recipeFolders = recipeFolderStore.loadFolders()
        consumables = consumableStore.loadAll()
        let reloadedAliases = aliasStore.loadAll()
        ActiveIngredientAliasRegistry.set(reloadedAliases)
        customAliases = reloadedAliases
        let reloadedTheme = AppThemeColor.loadPersisted()
        ActiveThemeRegistry.set(reloadedTheme)
        themeColor = reloadedTheme
        dataRevision &+= 1
        syncExpiryNotifications()
        syncFastingNotifications()
        syncConsumableNotifications()
    }

    func updateThemeColor(_ theme: AppThemeColor) {
        AppThemeColor.savePersisted(theme)
        themeColor = theme
        cloudSyncEngine.onLocalMutation()
    }

    @discardableResult
    func addIngredientAlias(recipeTerm: String, inventoryTerm: String) -> Bool {
        let before = customAliases.count
        let updated = aliasStore.add(recipeTerm: recipeTerm, inventoryTerm: inventoryTerm)
        ActiveIngredientAliasRegistry.set(updated)
        customAliases = updated
        if updated.count != before {
            notifyDataChanged()
            return true
        }
        return false
    }

    func deleteIngredientAlias(id: UUID) {
        let updated = aliasStore.delete(id: id)
        ActiveIngredientAliasRegistry.set(updated)
        customAliases = updated
        notifyDataChanged()
    }

    @discardableResult
    func completePlanEntrySilently(_ entry: MealPlanEntry, deductInventory: Bool = true) -> MealSyncOutcome? {
        guard let outcome = try? MealInventoryCoordinator.completeEntrySilently(
            entry: entry,
            deductInventory: deductInventory,
            inventoryRepo: inventory,
            recipeRepo: recipe,
            mealPlanRepo: mealPlan
        ) else { return nil }
        notifyDataChanged()
        if outcome.deductedItemsCount > 0 {
            syncExpiryNotifications()
        }
        return outcome
    }

    @discardableResult
    func uncompletePlanEntry(_ entry: MealPlanEntry) -> MealSyncOutcome? {
        guard let outcome = try? MealInventoryCoordinator.uncompleteEntry(
            entry: entry,
            inventoryRepo: inventory,
            recipeRepo: recipe,
            mealPlanRepo: mealPlan
        ) else { return nil }
        notifyDataChanged()
        if outcome.restoredItemsCount > 0 {
            syncExpiryNotifications()
        }
        return outcome
    }

    @discardableResult
    func removePlanEntryWithRollback(_ entry: MealPlanEntry) -> MealSyncOutcome? {
        guard let outcome = try? MealInventoryCoordinator.rollbackAndRemoveEntry(
            entry: entry,
            inventoryRepo: inventory,
            recipeRepo: recipe,
            mealPlanRepo: mealPlan
        ) else { return nil }
        notifyDataChanged()
        if outcome.restoredItemsCount > 0 {
            syncExpiryNotifications()
        }
        return outcome
    }

    @discardableResult
    func setPlanSlotSkippedWithRollback(dateKey: String, slot: MealSlot, isSkipped: Bool) -> MealSyncOutcome? {
        let outcome = try? MealInventoryCoordinator.rollbackAndSetSlotSkipped(
            dateKey: dateKey,
            slot: slot,
            isSkipped: isSkipped,
            inventoryRepo: inventory,
            recipeRepo: recipe,
            mealPlanRepo: mealPlan
        )
        notifyDataChanged()
        if (outcome?.restoredItemsCount ?? 0) > 0 {
            syncExpiryNotifications()
        }
        return outcome
    }

    @discardableResult
    func assignRecipeToPlan(
        dateKey: String,
        slot: MealSlot,
        targetEntryId: UUID? = nil,
        recipe snapshot: RecipeSnapshot,
        servings: Double,
        markCompleted: Bool,
        deductInventory: Bool
    ) -> MealSyncOutcome? {
        guard let outcome = try? MealInventoryCoordinator.assignAndOptionallyCompleteRecipe(
            dateKey: dateKey,
            slot: slot,
            targetEntryId: targetEntryId,
            recipe: snapshot,
            servings: servings,
            markCompleted: markCompleted,
            deductInventory: deductInventory,
            inventoryRepo: inventory,
            recipeRepo: recipe,
            mealPlanRepo: mealPlan
        ) else { return nil }
        notifyDataChanged()
        if outcome.deductedItemsCount > 0 || outcome.restoredItemsCount > 0 {
            syncExpiryNotifications()
        }
        return outcome
    }

    @discardableResult
    func assignCustomMealToPlan(
        dateKey: String,
        slot: MealSlot,
        targetEntryId: UUID? = nil,
        title: String,
        nutrition: NutritionSnapshot,
        markCompleted: Bool
    ) -> MealSyncOutcome? {
        guard let outcome = try? MealInventoryCoordinator.assignCustomMealWithRollback(
            dateKey: dateKey,
            slot: slot,
            targetEntryId: targetEntryId,
            title: title,
            nutrition: nutrition,
            markCompleted: markCompleted,
            inventoryRepo: inventory,
            recipeRepo: recipe,
            mealPlanRepo: mealPlan
        ) else { return nil }
        notifyDataChanged()
        if outcome.restoredItemsCount > 0 {
            syncExpiryNotifications()
        }
        return outcome
    }

    @discardableResult
    func completeRecipeWithSheet(
        recipe snapshot: RecipeSnapshot,
        dateKey: String,
        slot: MealSlot,
        targetEntryId: UUID?,
        loggedServings: Double,
        logToPlan: Bool,
        candidates: [DeductionCandidate]
    ) -> MealSyncOutcome? {
        guard let outcome = try? MealInventoryCoordinator.completeRecipeFromSheet(
            recipe: snapshot,
            dateKey: dateKey,
            slot: slot,
            targetEntryId: targetEntryId,
            loggedServings: loggedServings,
            logToPlan: logToPlan,
            candidates: candidates,
            inventoryRepo: inventory,
            recipeRepo: recipe,
            mealPlanRepo: mealPlan
        ) else { return nil }
        notifyDataChanged()
        syncExpiryNotifications()
        return outcome
    }

    func currentAIConfiguration() -> AIConfiguration {
        _ = aiConfigRevision
        return cachedAIConfig
    }

    func saveAIConfiguration(_ config: AIConfiguration) throws {
        try aiConfigStore.save(config)
        cachedAIConfig = aiConfigStore.load()
        aiConfigRevision &+= 1
    }

    func clearAPIKey() throws {
        try aiConfigStore.clearAPIKey()
        cachedAIConfig = aiConfigStore.load()
        aiConfigRevision &+= 1
    }

    func currentBarcodeConfig() -> BarcodeSourceConfig {
        _ = barcodeConfigRevision
        return cachedBarcodeConfig
    }

    func saveBarcodeConfig(_ config: BarcodeSourceConfig) throws {
        try barcodeConfigStore.save(config)
        cachedBarcodeConfig = barcodeConfigStore.load()
        barcodeConfigRevision &+= 1
    }

    func updateRecipeLibraryTitle(_ rawTitle: String) {
        recipeLibraryTitle = recipeFolderStore.saveLibraryTitle(rawTitle)
        cloudSyncEngine.onLocalMutation()
    }

    func syncRecipeFolders(with recipes: [RecipeSnapshot]) {
        let merged = recipeFolderStore.mergedFolders(with: recipes)
        if merged != recipeFolders {
            recipeFolders = merged
        }
    }

    @discardableResult
    func addRecipeFolder(_ rawName: String) -> String? {
        let cleaned = String(rawName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        guard !cleaned.isEmpty else { return nil }
        recipeFolders = recipeFolderStore.addFolder(cleaned)
        cloudSyncEngine.onLocalMutation()
        return cleaned
    }

    @discardableResult
    func renameRecipeFolder(from oldName: String, to newRawName: String) -> String? {
        let outcome = recipeFolderStore.renameFolder(from: oldName, to: newRawName)
        guard let resolved = outcome.resolvedName else { return nil }
        try? recipe.renameFolder(from: oldName, to: resolved)
        recipeFolders = outcome.folders
        notifyDataChanged()
        return resolved
    }

    func deleteRecipeFolder(_ name: String) {
        try? recipe.clearFolder(named: name)
        recipeFolders = recipeFolderStore.deleteFolder(name)
        notifyDataChanged()
    }

    func upsertConsumable(_ item: ConsumableCountdown) {
        var list = consumables
        if let idx = list.firstIndex(where: { $0.id == item.id }) {
            list[idx] = item
        } else {
            list.append(item)
        }
        consumables = list
        consumableStore.saveAll(list)
        syncConsumableNotifications()
        cloudSyncEngine.onLocalMutation()
    }

    func deleteConsumable(id: UUID) {
        var list = consumables
        list.removeAll { $0.id == id }
        consumables = list
        consumableStore.saveAll(list)
        syncConsumableNotifications()
        cloudSyncEngine.onLocalMutation()
    }

    func markConsumableReplaced(id: UUID, at date: Date = Date()) {
        var list = consumables
        guard let idx = list.firstIndex(where: { $0.id == id }) else { return }
        list[idx].markReplaced(at: date)
        consumables = list
        consumableStore.saveAll(list)
        syncConsumableNotifications()
        cloudSyncEngine.onLocalMutation()
    }

    func undoConsumableReplace(id: UUID) {
        var list = consumables
        guard let idx = list.firstIndex(where: { $0.id == id }) else { return }
        if list[idx].undoLastReplace() {
            consumables = list
            consumableStore.saveAll(list)
            syncConsumableNotifications()
            cloudSyncEngine.onLocalMutation()
        }
    }

    func dueConsumablesCount(referenceDate: Date = Date()) -> Int {
        let cal = Calendar.current
        return consumables.filter { $0.isAttentionNeeded(referenceDate: referenceDate, calendar: cal) }.count
    }

    func syncConsumableNotifications() {
        let profile = try? settings.fetchOrCreateSettings()
        let hour = profile?.reminderHour ?? 9
        let minute = profile?.reminderMinute ?? 0
        let enabled = profile?.expiryRemindersEnabled ?? true
        let snapshot = consumables
        Task {
            await NotificationService.shared.rescheduleConsumableReminders(
                items: snapshot,
                hour: hour,
                minute: minute,
                enabled: enabled
            )
        }
    }

    func syncExpiryNotifications() {
        guard let profile = try? settings.fetchOrCreateSettings(),
              let items = try? inventory.fetchActiveItems() else { return }
        let snapshots = items.map { $0.makeSnapshot() }
        let leadDays = profile.expiryLeadDays
        let hour = profile.reminderHour
        let minute = profile.reminderMinute
        let enabled = profile.expiryRemindersEnabled

        Task {
            await NotificationService.shared.rescheduleExpiryReminders(
                items: snapshots,
                leadDays: leadDays,
                hour: hour,
                minute: minute,
                enabled: enabled
            )
        }
    }

    func syncFastingNotifications() {
        guard let profile = try? settings.fetchOrCreateSettings() else { return }
        let mode = profile.fastingMode
        let start = profile.eatingWindowStartMinute
        let end = profile.eatingWindowEndMinute
        let enabled = profile.fastingRemindersEnabled

        Task {
            await NotificationService.shared.rescheduleFastingReminders(
                mode: mode,
                startMinute: start,
                endMinute: end,
                enabled: enabled
            )
        }
    }

    func todayRemainingNutritionBudget() -> NutritionSnapshot? {
        guard let profile = try? settings.fetchOrCreateSettings() else { return nil }
        let key = DateKeyFormatter.key(for: Date())
        let entries = (try? mealPlan.ensureDefaultSlots(for: key)) ?? []
        let consumed = entries
            .filter { $0.isCompleted && !$0.isSkipped }
            .reduce(NutritionSnapshot.zero) { $0 + $1.nutrition }
        return profile.dailyTargetNutrition - consumed
    }

    func triggerQuickAddFromIntent() {
        selectedTab = .fridge
        pendingQuickAddTrigger = true
    }

    func triggerRandomRecommendFromIntent() {
        selectedTab = .recommend
        pendingRandomRecommendTrigger = true
    }
}

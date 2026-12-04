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
    let barcodeLookup: OpenFoodFactsService
    let openFoodFacts: any OpenFoodFactsServiceProtocol
    let cutoutService: any CutoutServiceProtocol
    let mediaStore: MediaFileStore

    let shelfLifeRules: [ShelfLifeRule]

    var selectedTab: AppTab = .fridge
    var pendingQuickAddTrigger: Bool = false
    var pendingRandomRecommendTrigger: Bool = false
    var dataRevision: Int = 0
    var aiConfigRevision: Int = 0
    var barcodeConfigRevision: Int = 0

    init(
        modelContainer: ModelContainer,
        aiConfigStore: AIConfigurationStore = AIConfigurationStore(),
        aiService: (any AIServiceProtocol)? = nil,
        barcodeConfigStore: BarcodeSourceConfigStore = BarcodeSourceConfigStore(),
        openFoodFacts: (any OpenFoodFactsServiceProtocol)? = nil,
        cutoutService: any CutoutServiceProtocol = VisionCutoutService(),
        mediaStore: MediaFileStore = .shared,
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
        self.aiService = aiService ?? OpenAICompatibleAIService(configStore: aiConfigStore)
        self.barcodeConfigStore = barcodeConfigStore
        let multiSource = OpenFoodFactsService(configStore: barcodeConfigStore)
        self.barcodeLookup = multiSource
        self.openFoodFacts = openFoodFacts ?? multiSource
        self.cutoutService = cutoutService
        self.mediaStore = mediaStore
        self.shelfLifeRules = SeedResourceLoader.loadShelfLifeRules(bundle: bundle)

        if let profile = try? self.settings.fetchOrCreateSettings() {
            self.selectedTab = profile.defaultLaunchTab.appTab
        }
    }

    func notifyDataChanged() {
        dataRevision &+= 1
    }

    func currentAIConfiguration() -> AIConfiguration {
        _ = aiConfigRevision
        return aiConfigStore.load()
    }

    func saveAIConfiguration(_ config: AIConfiguration) throws {
        try aiConfigStore.save(config)
        aiConfigRevision &+= 1
    }

    func clearAPIKey() throws {
        try aiConfigStore.clearAPIKey()
        aiConfigRevision &+= 1
    }

    func currentBarcodeConfig() -> BarcodeSourceConfig {
        _ = barcodeConfigRevision
        return barcodeConfigStore.load()
    }

    func saveBarcodeConfig(_ config: BarcodeSourceConfig) throws {
        try barcodeConfigStore.save(config)
        barcodeConfigRevision &+= 1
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

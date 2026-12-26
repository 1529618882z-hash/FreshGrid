import Foundation

enum SyncEntityType: String, CaseIterable, Codable, Hashable, Sendable {
    case storageZone = "storage_zone"
    case inventoryItem = "inventory_item"
    case recipe = "recipe"
    case mealPlanEntry = "meal_plan_entry"
    case cookwareItem = "cookware_item"
    case barcodeCatalog = "barcode_catalog"
    case userProfile = "user_profile"
    case activityLog = "activity_log"
    case consumable = "consumable"
    case ingredientAlias = "ingredient_alias"
    case appPreferences = "app_preferences"
}

enum SyncBootstrapMode: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case merge
    case replaceCloud = "replace_cloud"
    case replaceLocal = "replace_local"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .merge: return "智能双向合并"
        case .replaceCloud: return "以本机覆盖云端"
        case .replaceLocal: return "以云端覆盖本机"
        }
    }

    var subtitle: String {
        switch self {
        case .merge: return "保留 iPhone 与云端双方记录，内置温区、厨具与精选菜谱自动去重不重复。"
        case .replaceCloud: return "将当前 iPhone 的完整数据作为基准写入云端，适合首次从旧机迁移。"
        case .replaceLocal: return "清空本机旧缓存并拉取云端最新数据，适合新设备加入家庭空间。"
        }
    }
}

enum SyncOperation: String, Codable, Hashable, Sendable {
    case upsert
    case delete
}

/// Sendable arbitrary JSON value for cross-platform sync envelopes.
enum SyncJSONValue: Codable, Hashable, Sendable {
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
    case array([SyncJSONValue])
    case object([String: SyncJSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? container.decode(Int64.self) {
            self = .int(i)
        } else if let d = try? container.decode(Double.self) {
            self = .double(d)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let arr = try? container.decode([SyncJSONValue].self) {
            self = .array(arr)
        } else if let obj = try? container.decode([String: SyncJSONValue].self) {
            self = .object(obj)
        } else {
            self = .null
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .int(let i): try container.encode(i)
        case .double(let d): try container.encode(d)
        case .bool(let b): try container.encode(b)
        case .array(let a): try container.encode(a)
        case .object(let o): try container.encode(o)
        case .null: try container.encodeNil()
        }
    }

    static func encodeDTO<T: Encodable>(_ value: T) throws -> SyncJSONValue {
        let data = try JSONEncoder().encode(value)
        return try JSONDecoder().decode(SyncJSONValue.self, from: data)
    }

    func decodeDTO<T: Decodable>(_ type: T.Type) throws -> T {
        let data = try JSONEncoder().encode(self)
        return try JSONDecoder().decode(type, from: data)
    }
}

struct SyncChangeWire: Codable, Hashable, Sendable {
    var seq: Int?
    var entityType: SyncEntityType
    var entityId: String
    var op: SyncOperation
    var payload: SyncJSONValue?
    var updatedAtMs: Int64
    var deletedAtMs: Int64?
    var originDeviceId: String?

    var compoundKey: String {
        "\(entityType.rawValue):\(entityId.uppercased())"
    }
}

struct SyncLoginRequest: Codable, Sendable {
    var passphrase: String
    var deviceId: String
}

struct SyncLoginResponse: Codable, Sendable {
    var ok: Bool
    var token: String
    var expiresAtMs: Int64
}

struct SyncStatusResponse: Codable, Sendable {
    var ok: Bool
    var latestSeq: Int
    var activeEntityCount: Int
    var mediaCount: Int
    var mediaTotalBytes: Int
    var serverTimeMs: Int64
}

struct SyncPushRequest: Codable, Sendable {
    var deviceId: String
    var changes: [SyncChangeWire]
}

struct SyncPushResponse: Codable, Sendable {
    var acceptedCount: Int
    var skippedCount: Int
    var remappedIds: [String: String]
    var latestSeq: Int
    var serverTimeMs: Int64
}

struct SyncPullResponse: Codable, Sendable {
    var changes: [SyncChangeWire]
    var latestSeq: Int
    var hasMore: Bool
    var serverTimeMs: Int64
}

struct SyncBootstrapRequest: Codable, Sendable {
    var deviceId: String
    var mode: SyncBootstrapMode
    var changes: [SyncChangeWire]
}

struct SyncMediaMeta: Codable, Hashable, Sendable {
    var fileName: String
    var byteSize: Int
    var sha256: String
    var updatedAtMs: Int64
}

struct SyncBootstrapResponse: Codable, Sendable {
    var mode: SyncBootstrapMode
    var latestSeq: Int
    var remappedIds: [String: String]
    var entities: [SyncChangeWire]
    var mediaFiles: [SyncMediaMeta]
    var serverTimeMs: Int64
}

struct SyncMediaListResponse: Codable, Sendable {
    var files: [SyncMediaMeta]
}

// MARK: - 11 Cross-Platform Entity Wire DTOs (1:1 with web/src/domain/types.ts & cloud/src/types.ts)

struct SyncStorageZoneDTO: Codable, Hashable, Sendable {
    var id: String
    var name: String
    var zoneTypeRaw: String
    var temperatureLabel: String
    var sortOrder: Int
    var columnSpan: Int
    var heightWeight: Double
    var iconName: String
    var isArchived: Bool
    var updatedAtMs: Int64
}

struct SyncInventoryItemDTO: Codable, Hashable, Sendable {
    var id: String
    var name: String
    var brand: String?
    var itemKindRaw: String
    var foodGroupRaw: String
    var categoryTag: String
    var zoneId: String?
    var measureModeRaw: String
    var quantity: Double
    var unitRaw: String
    var fuzzyLevelRaw: String
    var remainingPercent: Int
    var isOpened: Bool
    var openedAtMs: Int64?
    var addedAtMs: Int64
    var suggestedExpiryAtMs: Int64?
    var expiryAtMs: Int64?
    var expirySourceRaw: String
    var nutritionBasisRaw: String
    var gramsPerUnit: Double?
    var kcal: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var unitPrice: Double?
    var totalPrice: Double?
    var currencyCode: String
    var barcode: String?
    var coverFileName: String?
    var coverStyleRaw: String
    var bowlTemplateId: String?
    var statusRaw: String
    var notes: String
    var updatedAtMs: Int64
}

struct SyncRecipeDTO: Codable, Hashable, Sendable {
    var id: String
    var title: String
    var summary: String
    var sourceRaw: String
    var baseServings: Int
    var prepMinutes: Int
    var flavorTags: [String]
    var goalTags: [String]
    var includesInstantFood: Bool
    var requiredCookwareCodes: [String]
    var ingredients: [RecipeIngredient]
    var steps: [RecipeStep]
    var qualityStandards: RecipeQualityStandards?
    var perServingKcal: Double
    var perServingProteinG: Double
    var perServingCarbsG: Double
    var perServingFatG: Double
    var coverFileName: String?
    var isFavorite: Bool
    var cookedCount: Int
    var folderName: String
    var createdAtMs: Int64
    var updatedAtMs: Int64
}

struct SyncMealPlanEntryDTO: Codable, Hashable, Sendable {
    var id: String
    var dateKey: String
    var slotRaw: String
    var sortOrder: Int
    var isSkipped: Bool
    var recipeId: String?
    var customTitle: String?
    var servings: Double
    var kcal: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var isCompleted: Bool
    var inventoryDeducted: Bool
    var deductionSnapshot: [AppliedInventoryDeduction]
    var updatedAtMs: Int64
}

struct SyncCookwareItemDTO: Codable, Hashable, Sendable {
    var id: String
    var code: String
    var name: String
    var categoryRaw: String
    var iconName: String
    var isOwned: Bool
    var isBuiltIn: Bool
    var sortOrder: Int
    var updatedAtMs: Int64
}

struct SyncBarcodeCatalogDTO: Codable, Hashable, Sendable {
    var id: String
    var barcode: String
    var name: String
    var brand: String?
    var itemKindRaw: String
    var categoryTag: String
    var defaultQuantity: Double
    var defaultUnitRaw: String
    var defaultShelfLifeDays: Int?
    var openedShelfLifeDays: Int?
    var nutritionBasisRaw: String
    var kcal: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var lastKnownPrice: Double?
    var sourceRaw: String
    var updatedAtMs: Int64
}

struct SyncUserProfileDTO: Codable, Hashable, Sendable {
    var id: String
    var profileKey: String
    var defaultServings: Int
    var defaultGoalRaw: String
    var dailyKcalTarget: Double
    var dailyProteinTargetG: Double
    var dailyCarbsTargetG: Double
    var dailyFatTargetG: Double
    var fastingModeRaw: String
    var eatingWindowStartMinute: Int
    var eatingWindowEndMinute: Int
    var fastingRemindersEnabled: Bool
    var expiryRemindersEnabled: Bool
    var defaultLaunchTabRaw: String
    var expiryLeadDays: [Int]
    var reminderHour: Int
    var reminderMinute: Int
    var updatedAtMs: Int64
}

struct SyncActivityLogDTO: Codable, Hashable, Sendable {
    var id: String
    var itemId: String?
    var itemNameSnapshot: String
    var actionRaw: String
    var deltaQuantity: Double?
    var unitRaw: String?
    var priceSnapshot: Double?
    var createdAtMs: Int64
}

struct SyncConsumableDTO: Codable, Hashable, Sendable {
    var id: String
    var name: String
    var category: String
    var iconName: String
    var cycleDays: Int
    var lastReplacedAtMs: Int64
    var remindLeadDays: Int
    var reminderEnabled: Bool
    var replacedCount: Int
    var historyDatesMs: [Int64]
    var notes: String
    var updatedAtMs: Int64
}

struct SyncIngredientAliasDTO: Codable, Hashable, Sendable {
    var id: String
    var recipeTerm: String
    var inventoryTerm: String
    var createdAtMs: Int64
}

struct SyncAppPreferencesDTO: Codable, Hashable, Sendable {
    static let singletonId = "00000000-0000-4000-8400-000000000001"
    var id: String
    var recipeLibraryTitle: String
    var recipeFolders: [String]
    var seedRecipesClearedAtMs: Int64? = nil
    var themeColor: String
    var updatedAtMs: Int64
}

// MARK: - Date <-> Milliseconds & Model Conversion Helpers

enum SyncTimestamp {
    static func toMs(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000.0).rounded())
    }

    static func toMs(_ date: Date?) -> Int64? {
        date.map(toMs)
    }

    static func fromMs(_ ms: Int64) -> Date {
        Date(timeIntervalSince1970: Double(ms) / 1000.0)
    }

    static func fromMs(_ ms: Int64?) -> Date? {
        ms.map(fromMs)
    }

    static func nowMs() -> Int64 {
        toMs(Date())
    }
}

enum SyncEntityMapper {
    static func toDTO(_ zone: StorageZone) -> SyncStorageZoneDTO {
        SyncStorageZoneDTO(
            id: zone.id.uuidString,
            name: zone.name,
            zoneTypeRaw: zone.zoneTypeRaw,
            temperatureLabel: zone.temperatureLabel,
            sortOrder: zone.sortOrder,
            columnSpan: zone.columnSpan,
            heightWeight: zone.heightWeight,
            iconName: zone.iconName,
            isArchived: zone.isArchived,
            updatedAtMs: SyncTimestamp.toMs(zone.updatedAt)
        )
    }

    static func toDTO(_ item: InventoryItem) -> SyncInventoryItemDTO {
        SyncInventoryItemDTO(
            id: item.id.uuidString,
            name: item.name,
            brand: item.brand,
            itemKindRaw: item.itemKindRaw,
            foodGroupRaw: item.foodGroup.rawValue,
            categoryTag: item.categoryTag,
            zoneId: item.zone?.id.uuidString,
            measureModeRaw: item.measureModeRaw,
            quantity: item.quantity,
            unitRaw: item.unitRaw,
            fuzzyLevelRaw: item.fuzzyLevelRaw,
            remainingPercent: item.remainingPercent,
            isOpened: item.isOpened,
            openedAtMs: SyncTimestamp.toMs(item.openedAt),
            addedAtMs: SyncTimestamp.toMs(item.addedAt),
            suggestedExpiryAtMs: SyncTimestamp.toMs(item.suggestedExpiryAt),
            expiryAtMs: SyncTimestamp.toMs(item.expiryAt),
            expirySourceRaw: item.expirySourceRaw,
            nutritionBasisRaw: item.nutritionBasisRaw,
            gramsPerUnit: item.gramsPerUnit,
            kcal: item.kcal,
            proteinG: item.proteinG,
            carbsG: item.carbsG,
            fatG: item.fatG,
            unitPrice: item.unitPrice,
            totalPrice: item.totalPrice,
            currencyCode: item.currencyCode,
            barcode: item.barcode,
            coverFileName: item.coverFileName,
            coverStyleRaw: item.coverStyleRaw,
            bowlTemplateId: item.bowlTemplateId,
            statusRaw: item.statusRaw,
            notes: item.notes,
            updatedAtMs: SyncTimestamp.toMs(item.updatedAt)
        )
    }

    static func toDTO(_ recipe: Recipe) -> SyncRecipeDTO {
        SyncRecipeDTO(
            id: recipe.id.uuidString,
            title: recipe.title,
            summary: recipe.summary,
            sourceRaw: recipe.sourceRaw,
            baseServings: recipe.baseServings,
            prepMinutes: recipe.prepMinutes,
            flavorTags: recipe.flavorTags,
            goalTags: recipe.goalTags,
            includesInstantFood: recipe.includesInstantFood,
            requiredCookwareCodes: recipe.requiredCookwareCodes,
            ingredients: recipe.ingredients,
            steps: recipe.steps,
            qualityStandards: recipe.qualityStandards,
            perServingKcal: recipe.perServingKcal,
            perServingProteinG: recipe.perServingProteinG,
            perServingCarbsG: recipe.perServingCarbsG,
            perServingFatG: recipe.perServingFatG,
            coverFileName: recipe.coverFileName,
            isFavorite: recipe.isFavorite,
            cookedCount: recipe.cookedCount,
            folderName: recipe.folderName,
            createdAtMs: SyncTimestamp.toMs(recipe.createdAt),
            updatedAtMs: SyncTimestamp.toMs(recipe.updatedAt)
        )
    }

    static func toDTO(_ entry: MealPlanEntry) -> SyncMealPlanEntryDTO {
        SyncMealPlanEntryDTO(
            id: entry.id.uuidString,
            dateKey: entry.dateKey,
            slotRaw: entry.slotRaw,
            sortOrder: entry.sortOrder,
            isSkipped: entry.isSkipped,
            recipeId: entry.recipeId?.uuidString,
            customTitle: entry.customTitle,
            servings: entry.servings,
            kcal: entry.kcal,
            proteinG: entry.proteinG,
            carbsG: entry.carbsG,
            fatG: entry.fatG,
            isCompleted: entry.isCompleted,
            inventoryDeducted: entry.inventoryDeducted,
            deductionSnapshot: entry.deductionSnapshot,
            updatedAtMs: SyncTimestamp.toMs(entry.updatedAt)
        )
    }

    static func toDTO(_ cookware: CookwareItem) -> SyncCookwareItemDTO {
        SyncCookwareItemDTO(
            id: cookware.id.uuidString,
            code: cookware.code,
            name: cookware.name,
            categoryRaw: cookware.categoryRaw,
            iconName: cookware.iconName,
            isOwned: cookware.isOwned,
            isBuiltIn: cookware.isBuiltIn,
            sortOrder: cookware.sortOrder,
            updatedAtMs: SyncTimestamp.toMs(cookware.updatedAt)
        )
    }

    static func toDTO(_ barcode: BarcodeCatalogEntry) -> SyncBarcodeCatalogDTO {
        SyncBarcodeCatalogDTO(
            id: barcode.id.uuidString,
            barcode: barcode.barcode,
            name: barcode.name,
            brand: barcode.brand,
            itemKindRaw: barcode.itemKindRaw,
            categoryTag: barcode.categoryTag,
            defaultQuantity: barcode.defaultQuantity,
            defaultUnitRaw: barcode.defaultUnitRaw,
            defaultShelfLifeDays: barcode.defaultShelfLifeDays,
            openedShelfLifeDays: barcode.openedShelfLifeDays,
            nutritionBasisRaw: barcode.nutritionBasisRaw,
            kcal: barcode.kcal,
            proteinG: barcode.proteinG,
            carbsG: barcode.carbsG,
            fatG: barcode.fatG,
            lastKnownPrice: barcode.lastKnownPrice,
            sourceRaw: barcode.sourceRaw,
            updatedAtMs: SyncTimestamp.toMs(barcode.updatedAt)
        )
    }

    static func toDTO(_ profile: UserProfileSettings) -> SyncUserProfileDTO {
        SyncUserProfileDTO(
            id: profile.id.uuidString,
            profileKey: profile.profileKey,
            defaultServings: profile.defaultServings,
            defaultGoalRaw: profile.defaultGoalRaw,
            dailyKcalTarget: profile.dailyKcalTarget,
            dailyProteinTargetG: profile.dailyProteinTargetG,
            dailyCarbsTargetG: profile.dailyCarbsTargetG,
            dailyFatTargetG: profile.dailyFatTargetG,
            fastingModeRaw: profile.fastingModeRaw,
            eatingWindowStartMinute: profile.eatingWindowStartMinute,
            eatingWindowEndMinute: profile.eatingWindowEndMinute,
            fastingRemindersEnabled: profile.fastingRemindersEnabled,
            expiryRemindersEnabled: profile.expiryRemindersEnabled,
            defaultLaunchTabRaw: profile.defaultLaunchTabRaw,
            expiryLeadDays: profile.expiryLeadDays,
            reminderHour: profile.reminderHour,
            reminderMinute: profile.reminderMinute,
            updatedAtMs: SyncTimestamp.toMs(profile.updatedAt)
        )
    }

    static func toDTO(_ log: InventoryActivityLog) -> SyncActivityLogDTO {
        SyncActivityLogDTO(
            id: log.id.uuidString,
            itemId: log.itemId?.uuidString,
            itemNameSnapshot: log.itemNameSnapshot,
            actionRaw: log.actionRaw,
            deltaQuantity: log.deltaQuantity,
            unitRaw: log.unitRaw,
            priceSnapshot: log.priceSnapshot,
            createdAtMs: SyncTimestamp.toMs(log.createdAt)
        )
    }

    static func toDTO(_ item: ConsumableCountdown) -> SyncConsumableDTO {
        SyncConsumableDTO(
            id: item.id.uuidString,
            name: item.name,
            category: item.category.rawValue,
            iconName: item.iconName,
            cycleDays: item.cycleDays,
            lastReplacedAtMs: SyncTimestamp.toMs(item.lastReplacedAt),
            remindLeadDays: item.remindLeadDays,
            reminderEnabled: item.reminderEnabled,
            replacedCount: item.replacedCount,
            historyDatesMs: item.historyDates.map(SyncTimestamp.toMs),
            notes: item.notes,
            updatedAtMs: SyncTimestamp.toMs(item.updatedAt)
        )
    }

    static func fromDTO(_ dto: SyncConsumableDTO) -> ConsumableCountdown {
        ConsumableCountdown(
            id: UUID(uuidString: dto.id) ?? UUID(),
            name: dto.name,
            category: ConsumableCategory(rawValue: dto.category) ?? .kitchenSupply,
            iconName: dto.iconName,
            cycleDays: dto.cycleDays,
            lastReplacedAt: SyncTimestamp.fromMs(dto.lastReplacedAtMs),
            remindLeadDays: dto.remindLeadDays,
            reminderEnabled: dto.reminderEnabled,
            replacedCount: dto.replacedCount,
            historyDates: dto.historyDatesMs.map(SyncTimestamp.fromMs),
            notes: dto.notes,
            updatedAt: SyncTimestamp.fromMs(dto.updatedAtMs)
        )
    }

    static func toDTO(_ rule: IngredientAliasRule) -> SyncIngredientAliasDTO {
        SyncIngredientAliasDTO(
            id: rule.id.uuidString,
            recipeTerm: rule.recipeTerm,
            inventoryTerm: rule.inventoryTerm,
            createdAtMs: SyncTimestamp.toMs(rule.createdAt)
        )
    }

    static func fromDTO(_ dto: SyncIngredientAliasDTO) -> IngredientAliasRule {
        IngredientAliasRule(
            id: UUID(uuidString: dto.id) ?? UUID(),
            recipeTerm: dto.recipeTerm,
            inventoryTerm: dto.inventoryTerm,
            createdAt: SyncTimestamp.fromMs(dto.createdAtMs)
        )
    }
}

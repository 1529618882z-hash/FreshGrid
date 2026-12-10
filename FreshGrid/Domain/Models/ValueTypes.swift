import Foundation

struct NutritionSnapshot: Codable, Hashable, Sendable {
    var kcal: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double

    static let zero = NutritionSnapshot(kcal: 0, proteinG: 0, carbsG: 0, fatG: 0)

    func scaled(by factor: Double) -> NutritionSnapshot {
        NutritionSnapshot(
            kcal: max(0, kcal * factor),
            proteinG: max(0, proteinG * factor),
            carbsG: max(0, carbsG * factor),
            fatG: max(0, fatG * factor)
        )
    }

    static func + (lhs: NutritionSnapshot, rhs: NutritionSnapshot) -> NutritionSnapshot {
        NutritionSnapshot(
            kcal: lhs.kcal + rhs.kcal,
            proteinG: lhs.proteinG + rhs.proteinG,
            carbsG: lhs.carbsG + rhs.carbsG,
            fatG: lhs.fatG + rhs.fatG
        )
    }

    static func - (lhs: NutritionSnapshot, rhs: NutritionSnapshot) -> NutritionSnapshot {
        NutritionSnapshot(
            kcal: max(0, lhs.kcal - rhs.kcal),
            proteinG: max(0, lhs.proteinG - rhs.proteinG),
            carbsG: max(0, lhs.carbsG - rhs.carbsG),
            fatG: max(0, lhs.fatG - rhs.fatG)
        )
    }
}

struct RecipeIngredient: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var amount: Double
    var unit: String
    var group: String?
    var note: String?
    var isOptional: Bool
    var isPantrySeasoning: Bool
    var estimatedKcal: Double

    init(
        id: UUID = UUID(),
        name: String,
        amount: Double,
        unit: String,
        group: String? = nil,
        note: String? = nil,
        isOptional: Bool = false,
        isPantrySeasoning: Bool = false,
        estimatedKcal: Double = 0
    ) {
        self.id = id
        self.name = name
        self.amount = amount
        self.unit = unit
        self.group = group
        self.note = note
        self.isOptional = isOptional
        self.isPantrySeasoning = isPantrySeasoning
        self.estimatedKcal = estimatedKcal
    }

    enum CodingKeys: String, CodingKey {
        case id, name, amount, unit, group, note, isOptional, isPantrySeasoning, estimatedKcal
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        self.name = (try? container.decode(String.self, forKey: .name))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.amount = container.decodeFlexibleDouble(forKey: .amount) ?? 0
        self.unit = (try? container.decodeIfPresent(String.self, forKey: .unit)) ?? "g"
        self.group = try? container.decodeIfPresent(String.self, forKey: .group)
        self.note = try? container.decodeIfPresent(String.self, forKey: .note)
        self.isOptional = container.decodeFlexibleBool(forKey: .isOptional) ?? false
        self.isPantrySeasoning = container.decodeFlexibleBool(forKey: .isPantrySeasoning) ?? false
        self.estimatedKcal = container.decodeFlexibleDouble(forKey: .estimatedKcal) ?? 0
    }

    func formattedAmount(scale: Double) -> String {
        let scaled = amount * scale
        if (isPantrySeasoning && scaled <= 0) || unit == "适量" {
            return "适量"
        }
        let rounded = (scaled * 10).rounded() / 10
        let numberText = rounded.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(rounded))
            : String(format: "%.1f", rounded)
        return "\(numberText)\(unit)"
    }
}

struct RecipeStep: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var index: Int
    var phase: String?
    var instruction: String
    var timerSeconds: Int?

    init(id: UUID = UUID(), index: Int, phase: String? = nil, instruction: String, timerSeconds: Int? = nil) {
        self.id = id
        self.index = index
        self.phase = phase
        self.instruction = instruction
        self.timerSeconds = timerSeconds
    }

    enum CodingKeys: String, CodingKey {
        case id, index, phase, instruction, timerSeconds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        self.index = container.decodeFlexibleInt(forKey: .index) ?? 1
        self.phase = try? container.decodeIfPresent(String.self, forKey: .phase)
        self.instruction = (try? container.decode(String.self, forKey: .instruction))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.timerSeconds = container.decodeFlexibleInt(forKey: .timerSeconds)
    }
}

struct RecipeQualityStandards: Codable, Hashable, Sendable {
    var color: String
    var texture: String
    var taste: String
    var state: String

    init(color: String = "", texture: String = "", taste: String = "", state: String = "") {
        self.color = color
        self.texture = texture
        self.taste = taste
        self.state = state
    }

    enum CodingKeys: String, CodingKey {
        case color, texture, taste, state
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.color = (try? container.decodeIfPresent(String.self, forKey: .color)) ?? ""
        self.texture = (try? container.decodeIfPresent(String.self, forKey: .texture)) ?? ""
        self.taste = (try? container.decodeIfPresent(String.self, forKey: .taste)) ?? ""
        self.state = (try? container.decodeIfPresent(String.self, forKey: .state)) ?? ""
    }

    var isEmpty: Bool {
        color.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && texture.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && taste.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && state.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct ShelfLifeRule: Codable, Hashable, Sendable, Identifiable {
    var id: String { categoryTag }
    var categoryTag: String
    var displayName: String
    var keywords: [String]
    var defaultKind: String
    var foodGroup: String? = nil
    var chilledUnopened: Int?
    var chilledOpened: Int?
    var softFreezeUnopened: Int?
    var softFreezeOpened: Int?
    var frozenUnopened: Int?
    var frozenOpened: Int?
    var pantryUnopened: Int?
    var pantryOpened: Int?
    var defaultKcalPer100g: Double?
    var defaultProteinPer100g: Double?
    var defaultCarbsPer100g: Double?
    var defaultFatPer100g: Double?
    var defaultUnitHint: String? = nil
    var gramsPerPiece: Double? = nil

    var resolvedFoodGroup: FoodCategoryGroup {
        if let foodGroup, let parsed = FoodCategoryGroup(rawValue: foodGroup) {
            return parsed
        }
        let kind = InventoryItemKind(rawValue: defaultKind) ?? .fresh
        return FoodCategoryGroup.defaultGroup(for: kind)
    }

    var resolvedItemKind: InventoryItemKind {
        InventoryItemKind(rawValue: defaultKind) ?? resolvedFoodGroup.itemKind
    }

    var resolvedNutritionBasis: NutritionBasis {
        if let hint = defaultUnitHint, hint == "ml" || hint == "l" {
            return .per100ml
        }
        return .per100g
    }

    func days(for zoneType: StorageZoneType, isOpened: Bool) -> Int? {
        switch (zoneType, isOpened) {
        case (.chilled, false): return chilledUnopened
        case (.chilled, true): return chilledOpened ?? chilledUnopened
        case (.softFreeze, false): return softFreezeUnopened ?? chilledUnopened
        case (.softFreeze, true): return softFreezeOpened ?? softFreezeUnopened ?? chilledOpened
        case (.frozen, false): return frozenUnopened
        case (.frozen, true): return frozenOpened ?? frozenUnopened
        case (.pantry, false): return pantryUnopened
        case (.pantry, true): return pantryOpened ?? pantryUnopened
        }
    }
}

struct SeedRecipeDTO: Codable, Hashable, Sendable {
    var title: String
    var summary: String
    var baseServings: Int
    var prepMinutes: Int
    var flavorTags: [String]
    var goalTags: [String]
    var includesInstantFood: Bool
    var requiredCookwareCodes: [String]
    var ingredients: [RecipeIngredient]
    var steps: [RecipeStep]
    var perServingKcal: Double
    var perServingProteinG: Double
    var perServingCarbsG: Double
    var perServingFatG: Double
}

struct InventoryItemSnapshot: Hashable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var brand: String?
    var itemKind: InventoryItemKind
    var categoryTag: String
    var zoneName: String
    var zoneType: StorageZoneType
    var measureMode: MeasureMode
    var quantity: Double
    var unit: MeasurementUnit
    var fuzzyLevel: FuzzyRemainingLevel
    var remainingPercent: Int
    var isOpened: Bool
    var expiryAt: Date?
    var daysRemaining: Int?
    var urgency: ExpiryUrgency
    var nutrition: NutritionSnapshot
    var nutritionBasis: NutritionBasis

    var isAvailableForCooking: Bool {
        if urgency == .expired { return false }
        switch measureMode {
        case .exact: return quantity > 0
        case .fuzzyLevel: return fuzzyLevel != .empty
        case .percentage: return remainingPercent > 0
        }
    }

    var formattedAmount: String {
        switch measureMode {
        case .exact:
            let rounded = (quantity * 10).rounded() / 10
            let text = rounded.truncatingRemainder(dividingBy: 1) == 0
                ? String(Int(rounded))
                : String(format: "%.1f", rounded)
            return "\(text)\(unit.displaySymbol)"
        case .fuzzyLevel:
            return fuzzyLevel.title
        case .percentage:
            return "\(remainingPercent)%"
        }
    }
}

struct RecipeSnapshot: Hashable, Sendable, Identifiable {
    var id: UUID
    var title: String
    var summary: String
    var source: RecipeSource
    var baseServings: Int
    var prepMinutes: Int
    var flavorTags: [String]
    var goalTags: [String]
    var includesInstantFood: Bool
    var requiredCookwareCodes: [String]
    var ingredients: [RecipeIngredient]
    var steps: [RecipeStep]
    var qualityStandards: RecipeQualityStandards? = nil
    var perServingNutrition: NutritionSnapshot
    var isFavorite: Bool
    var cookedCount: Int
    var matchReason: String?
    var folderName: String = ""
}

struct RecommendationFilter: Hashable, Sendable {
    var flavor: FlavorPreference = .any
    var goal: DietGoal? = nil
    var strategy: InventoryMatchStrategy = .expiringFirst
    var mealStyle: MealStyleFilter = .any
    var maxPrepMinutes: PrepTimeLimit = .unlimited
    var servings: Int = 1
    var restrictToOwnedCookware: Bool = true
    var pinnedCookwareCode: String? = nil
    var maxKcalPerServing: Double? = nil
}

struct RecipeMatchResult: Hashable, Sendable, Identifiable {
    var id: UUID { recipe.id }
    var recipe: RecipeSnapshot
    var score: Double
    var mainMatchRatio: Double
    var matchedNames: [String]
    var expiringMatchedNames: [String]
    var missingNames: [String]
    var missingCookwareCodes: [String]
    var reasonText: String
}

enum IngredientStockMatchState: Hashable, Sendable {
    case abundant(itemName: String)
    case subtypeMatch(itemName: String, daysLeft: Int?)
    case expiringSoon(itemName: String, daysLeft: Int)
    case substitute(itemName: String, daysLeft: Int?)
    case lowStock(itemName: String)
    case alwaysAvailable
    case missing

    var label: String {
        switch self {
        case .abundant: return "在库充足"
        case .subtypeMatch(let name, let days):
            if let days, days <= 3 {
                return days <= 0 ? "有 \(name)·今日到期" : "有 \(name)·剩\(days)天"
            }
            return "有 \(name)"
        case .expiringSoon(_, let days):
            return days <= 0 ? "今日到期" : "剩 \(days) 天"
        case .substitute(let name, let days):
            if let days, days <= 3 {
                return "可用 \(name)·剩\(max(0, days))天"
            }
            return "可用 \(name)"
        case .lowStock: return "余量见底"
        case .alwaysAvailable: return "免计库存"
        case .missing: return "待补买"
        }
    }
}

struct AppliedInventoryDeduction: Codable, Hashable, Sendable, Identifiable {
    var id: UUID { itemId }
    var itemId: UUID
    var itemName: String
    var measureMode: MeasureMode
    var deductedQuantity: Double = 0
    var unit: MeasurementUnit = .gram
    var previousFuzzyLevel: FuzzyRemainingLevel? = nil
    var previousPercent: Int? = nil
    var wasExhausted: Bool = false
}

struct MealPlanSourceContext: Hashable, Sendable {
    var entryId: UUID
    var dateKey: String
    var slot: MealSlot
    var servings: Double
    var isCompleted: Bool
    var inventoryDeducted: Bool
}

struct SilentDeductionPlan: Hashable, Sendable {
    var allCandidates: [DeductionCandidate]
    var autoCandidates: [DeductionCandidate]
    var skippedManualCount: Int
}

struct MealSyncOutcome: Hashable, Sendable, Identifiable {
    var id: UUID = UUID()
    var entryId: UUID?
    var recipeId: UUID?
    var dateKey: String
    var slot: MealSlot
    var servings: Double
    var deductedItemsCount: Int = 0
    var restoredItemsCount: Int = 0
    var skippedManualCount: Int = 0
    var summaryText: String
    var canAdjust: Bool = false
    var canUndoComplete: Bool = false
}

struct DeductionCandidate: Hashable, Sendable, Identifiable {
    var id: UUID { itemId }
    var itemId: UUID
    var itemName: String
    var ingredientName: String
    var isFlexibleMatch: Bool = false
    var isSubstituteMatch: Bool = false
    var isUnitMismatch: Bool = false
    var recipeAmountText: String = ""
    var measureMode: MeasureMode
    var currentQuantity: Double
    var unit: MeasurementUnit
    var suggestedDeduction: Double
    var currentFuzzyLevel: FuzzyRemainingLevel
    var targetFuzzyLevel: FuzzyRemainingLevel
    var currentPercent: Int
    var targetPercent: Int
    var isSelected: Bool
}

struct MealSlotBudget: Hashable, Sendable, Identifiable {
    var id: MealSlot { slot }
    var slot: MealSlot
    var isSkipped: Bool
    var isCompleted: Bool
    var loggedNutrition: NutritionSnapshot
    var allocatedBudget: NutritionSnapshot
}

struct RecognizedItemDraft: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var brand: String?
    var itemKind: InventoryItemKind
    var categoryTag: String
    var quantity: Double
    var unit: MeasurementUnit
    var nutritionBasis: NutritionBasis
    var kcal: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var suggestedZoneType: StorageZoneType
    var suggestedShelfLifeDays: Int?
    var totalPrice: Double?
    var confidence: Double
    var barcode: String?
    var isSelected: Bool

    init(
        id: UUID = UUID(),
        name: String,
        brand: String? = nil,
        itemKind: InventoryItemKind = .fresh,
        categoryTag: String = "other",
        quantity: Double = 1,
        unit: MeasurementUnit = .piece,
        nutritionBasis: NutritionBasis = .per100g,
        kcal: Double = 0,
        proteinG: Double = 0,
        carbsG: Double = 0,
        fatG: Double = 0,
        suggestedZoneType: StorageZoneType = .chilled,
        suggestedShelfLifeDays: Int? = nil,
        totalPrice: Double? = nil,
        confidence: Double = 0.8,
        barcode: String? = nil,
        isSelected: Bool = true
    ) {
        self.id = id
        self.name = name
        self.brand = brand
        self.itemKind = itemKind
        self.categoryTag = categoryTag
        self.quantity = quantity
        self.unit = unit
        self.nutritionBasis = nutritionBasis
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.suggestedZoneType = suggestedZoneType
        self.suggestedShelfLifeDays = suggestedShelfLifeDays
        self.totalPrice = totalPrice
        self.confidence = confidence
        self.barcode = barcode
        self.isSelected = isSelected
    }
}

struct BarcodeLookupResult: Hashable, Sendable {
    var barcode: String
    var name: String
    var brand: String?
    var itemKind: InventoryItemKind
    var categoryTag: String
    var defaultQuantity: Double
    var defaultUnit: MeasurementUnit
    var defaultShelfLifeDays: Int?
    var openedShelfLifeDays: Int?
    var nutritionBasis: NutritionBasis
    var nutrition: NutritionSnapshot
    var lastKnownPrice: Double?
    var source: BarcodeSource
}

struct BarcodeSourceTrace: Hashable, Sendable, Identifiable {
    var id: String { sourceName }
    var sourceName: String
    var detail: String
    var hit: Bool
}

struct BarcodeLookupOutcome: Hashable, Sendable {
    var barcode: String
    var result: BarcodeLookupResult?
    var traces: [BarcodeSourceTrace]
}

struct EstimatedFoodInfo: Hashable, Sendable {
    var nutrition: NutritionSnapshot
    var basis: NutritionBasis
    var suggestedFoodGroup: FoodCategoryGroup
    var suggestedShelfLifeDays: Int?
    var note: String?
}

enum JSONStringCodec {
    static func encode<T: Encodable>(_ value: T, fallback: String = "[]") -> String {
        guard let data = try? JSONEncoder().encode(value),
              let string = String(data: data, encoding: .utf8) else {
            return fallback
        }
        return string
    }

    static func decode<T: Decodable>(_ type: T.Type, from raw: String, fallback: T) -> T {
        guard let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(type, from: data) else {
            return fallback
        }
        return decoded
    }
}

extension KeyedDecodingContainer {
    func decodeFlexibleDouble(forKey key: Key) -> Double? {
        if let val = (try? decodeIfPresent(Double.self, forKey: key)) ?? nil {
            return val
        }
        if let intVal = (try? decodeIfPresent(Int.self, forKey: key)) ?? nil {
            return Double(intVal)
        }
        if let str = (try? decodeIfPresent(String.self, forKey: key)) ?? nil {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            if let direct = Double(trimmed) { return direct }
            var digits = ""
            var sawDot = false
            for ch in trimmed {
                if ch.isNumber {
                    digits.append(ch)
                } else if ch == "." && !sawDot && !digits.isEmpty {
                    digits.append(ch)
                    sawDot = true
                } else if !digits.isEmpty {
                    break
                }
            }
            return Double(digits)
        }
        return nil
    }

    func decodeFlexibleInt(forKey key: Key) -> Int? {
        if let val = (try? decodeIfPresent(Int.self, forKey: key)) ?? nil {
            return val
        }
        if let dbl = decodeFlexibleDouble(forKey: key) {
            return Int(dbl.rounded())
        }
        return nil
    }

    func decodeFlexibleBool(forKey key: Key) -> Bool? {
        if let val = (try? decodeIfPresent(Bool.self, forKey: key)) ?? nil {
            return val
        }
        if let intVal = (try? decodeIfPresent(Int.self, forKey: key)) ?? nil {
            return intVal != 0
        }
        if let str = (try? decodeIfPresent(String.self, forKey: key)) ?? nil {
            switch str.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "1", "yes", "是": return true
            case "false", "0", "no", "否": return false
            default: return nil
            }
        }
        return nil
    }
}

enum DateKeyFormatter {
    static func key(for date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 2026
        let month = components.month ?? 1
        let day = components.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    static func minuteText(_ minuteOfDay: Int) -> String {
        let clamped = ((minuteOfDay % 1440) + 1440) % 1440
        let hour = clamped / 60
        let minute = clamped % 60
        return String(format: "%02d:%02d", hour, minute)
    }
}

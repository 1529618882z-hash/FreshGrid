import Foundation
import SwiftData

@Model
final class InventoryItem {
    var id: UUID = UUID()
    var name: String = ""
    var brand: String? = nil
    var itemKindRaw: String = InventoryItemKind.fresh.rawValue
    var foodGroupRaw: String = ""
    var categoryTag: String = "other"
    var zone: StorageZone? = nil
    var measureModeRaw: String = MeasureMode.exact.rawValue
    var quantity: Double = 1.0
    var unitRaw: String = MeasurementUnit.gram.rawValue
    var fuzzyLevelRaw: String = FuzzyRemainingLevel.full.rawValue
    var remainingPercent: Int = 100
    var isOpened: Bool = false
    var openedAt: Date? = nil
    var addedAt: Date = Date()
    var suggestedExpiryAt: Date? = nil
    var expiryAt: Date? = nil
    var expirySourceRaw: String = ExpirySource.ruleTable.rawValue
    var nutritionBasisRaw: String = NutritionBasis.per100g.rawValue
    var gramsPerUnit: Double? = nil
    var kcal: Double = 0
    var proteinG: Double = 0
    var carbsG: Double = 0
    var fatG: Double = 0
    var unitPrice: Double? = nil
    var totalPrice: Double? = nil
    var currencyCode: String = "CNY"
    var barcode: String? = nil
    var coverFileName: String? = nil
    var coverStyleRaw: String = CoverStyle.symbol.rawValue
    var bowlTemplateId: String? = nil
    var statusRaw: String = InventoryStatus.active.rawValue
    var notes: String = ""
    var updatedAt: Date = Date()

    init(
        id: UUID = UUID(),
        name: String,
        brand: String? = nil,
        itemKind: InventoryItemKind = .fresh,
        foodGroup: FoodCategoryGroup? = nil,
        categoryTag: String = "other",
        zone: StorageZone? = nil,
        measureMode: MeasureMode? = nil,
        quantity: Double = 1.0,
        unit: MeasurementUnit? = nil,
        fuzzyLevel: FuzzyRemainingLevel = .full,
        remainingPercent: Int = 100,
        isOpened: Bool = false,
        openedAt: Date? = nil,
        addedAt: Date = Date(),
        suggestedExpiryAt: Date? = nil,
        expiryAt: Date? = nil,
        expirySource: ExpirySource = .ruleTable,
        nutritionBasis: NutritionBasis = .per100g,
        gramsPerUnit: Double? = nil,
        nutrition: NutritionSnapshot = .zero,
        unitPrice: Double? = nil,
        totalPrice: Double? = nil,
        currencyCode: String = "CNY",
        barcode: String? = nil,
        coverFileName: String? = nil,
        coverStyle: CoverStyle = .symbol,
        bowlTemplate: BowlTemplate? = nil,
        status: InventoryStatus = .active,
        notes: String = "",
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.brand = brand
        self.itemKindRaw = itemKind.rawValue
        self.foodGroupRaw = (foodGroup ?? FoodCategoryGroup.defaultGroup(for: itemKind)).rawValue
        self.categoryTag = categoryTag
        self.zone = zone
        self.measureModeRaw = (measureMode ?? itemKind.defaultMeasureMode).rawValue
        self.quantity = max(0, quantity)
        self.unitRaw = (unit ?? itemKind.defaultUnit).rawValue
        self.fuzzyLevelRaw = fuzzyLevel.rawValue
        self.remainingPercent = max(0, min(100, remainingPercent))
        self.isOpened = isOpened
        self.openedAt = openedAt
        self.addedAt = addedAt
        self.suggestedExpiryAt = suggestedExpiryAt
        self.expiryAt = expiryAt
        self.expirySourceRaw = expirySource.rawValue
        self.nutritionBasisRaw = nutritionBasis.rawValue
        self.gramsPerUnit = gramsPerUnit
        self.kcal = max(0, nutrition.kcal)
        self.proteinG = max(0, nutrition.proteinG)
        self.carbsG = max(0, nutrition.carbsG)
        self.fatG = max(0, nutrition.fatG)
        self.unitPrice = unitPrice
        self.totalPrice = totalPrice
        self.currencyCode = currencyCode
        self.barcode = barcode
        self.coverFileName = coverFileName
        self.coverStyleRaw = coverStyle.rawValue
        self.bowlTemplateId = bowlTemplate?.rawValue
        self.statusRaw = status.rawValue
        self.notes = notes
        self.updatedAt = updatedAt
    }

    var itemKind: InventoryItemKind {
        get { InventoryItemKind(rawValue: itemKindRaw) ?? .fresh }
        set { itemKindRaw = newValue.rawValue }
    }

    var foodGroup: FoodCategoryGroup {
        get { FoodCategoryGroup(rawValue: foodGroupRaw) ?? FoodCategoryGroup.defaultGroup(for: itemKind) }
        set {
            foodGroupRaw = newValue.rawValue
            itemKindRaw = newValue.itemKind.rawValue
        }
    }

    var measureMode: MeasureMode {
        get { MeasureMode(rawValue: measureModeRaw) ?? .exact }
        set { measureModeRaw = newValue.rawValue }
    }

    var unit: MeasurementUnit {
        get { MeasurementUnit(rawValue: unitRaw) ?? .gram }
        set { unitRaw = newValue.rawValue }
    }

    var fuzzyLevel: FuzzyRemainingLevel {
        get { FuzzyRemainingLevel(rawValue: fuzzyLevelRaw) ?? .full }
        set {
            fuzzyLevelRaw = newValue.rawValue
            remainingPercent = newValue.approximatePercent
        }
    }

    var expirySource: ExpirySource {
        get { ExpirySource(rawValue: expirySourceRaw) ?? .manual }
        set { expirySourceRaw = newValue.rawValue }
    }

    var nutritionBasis: NutritionBasis {
        get { NutritionBasis(rawValue: nutritionBasisRaw) ?? .per100g }
        set { nutritionBasisRaw = newValue.rawValue }
    }

    var nutrition: NutritionSnapshot {
        get { NutritionSnapshot(kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG) }
        set {
            kcal = max(0, newValue.kcal)
            proteinG = max(0, newValue.proteinG)
            carbsG = max(0, newValue.carbsG)
            fatG = max(0, newValue.fatG)
        }
    }

    var coverStyle: CoverStyle {
        get { CoverStyle(rawValue: coverStyleRaw) ?? .symbol }
        set { coverStyleRaw = newValue.rawValue }
    }

    var bowlTemplate: BowlTemplate {
        get { BowlTemplate(rawValue: bowlTemplateId ?? "") ?? .ceramicWhite }
        set { bowlTemplateId = newValue.rawValue }
    }

    var status: InventoryStatus {
        get { InventoryStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }

    func daysRemaining(referenceDate: Date = Date(), calendar: Calendar = .current) -> Int? {
        ShelfLifeCalculator.daysRemaining(expiryAt: expiryAt, referenceDate: referenceDate, calendar: calendar)
    }

    func urgency(referenceDate: Date = Date(), calendar: Calendar = .current) -> ExpiryUrgency {
        ShelfLifeCalculator.urgency(expiryAt: expiryAt, referenceDate: referenceDate, calendar: calendar)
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

    func expiryBadgeText(referenceDate: Date = Date(), calendar: Calendar = .current) -> String {
        guard let days = daysRemaining(referenceDate: referenceDate, calendar: calendar) else {
            return "未设期限"
        }
        if days < 0 {
            return "过期 \(-days) 天"
        }
        if days == 0 {
            return "今日到期"
        }
        return "剩 \(days) 天"
    }

    func makeSnapshot(referenceDate: Date = Date(), calendar: Calendar = .current) -> InventoryItemSnapshot {
        InventoryItemSnapshot(
            id: id,
            name: name,
            brand: brand,
            itemKind: itemKind,
            categoryTag: categoryTag,
            zoneName: zone?.name ?? "未分区",
            zoneType: zone?.zoneType ?? .chilled,
            measureMode: measureMode,
            quantity: quantity,
            unit: unit,
            fuzzyLevel: fuzzyLevel,
            remainingPercent: remainingPercent,
            isOpened: isOpened,
            expiryAt: expiryAt,
            daysRemaining: daysRemaining(referenceDate: referenceDate, calendar: calendar),
            urgency: urgency(referenceDate: referenceDate, calendar: calendar),
            nutrition: nutrition,
            nutritionBasis: nutritionBasis
        )
    }
}

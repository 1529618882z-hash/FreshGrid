import Foundation
import SwiftData

@Model
final class BarcodeCatalogEntry {
    var id: UUID = UUID()
    var barcode: String = ""
    var name: String = ""
    var brand: String? = nil
    var itemKindRaw: String = InventoryItemKind.instantMeal.rawValue
    var categoryTag: String = "other"
    var defaultQuantity: Double = 1.0
    var defaultUnitRaw: String = MeasurementUnit.pack.rawValue
    var defaultShelfLifeDays: Int? = nil
    var openedShelfLifeDays: Int? = nil
    var nutritionBasisRaw: String = NutritionBasis.per100g.rawValue
    var kcal: Double = 0
    var proteinG: Double = 0
    var carbsG: Double = 0
    var fatG: Double = 0
    var lastKnownPrice: Double? = nil
    var sourceRaw: String = BarcodeSource.manual.rawValue
    var updatedAt: Date = Date()

    init(
        id: UUID = UUID(),
        barcode: String,
        name: String,
        brand: String? = nil,
        itemKind: InventoryItemKind = .instantMeal,
        categoryTag: String = "other",
        defaultQuantity: Double = 1.0,
        defaultUnit: MeasurementUnit = .pack,
        defaultShelfLifeDays: Int? = nil,
        openedShelfLifeDays: Int? = nil,
        nutritionBasis: NutritionBasis = .per100g,
        nutrition: NutritionSnapshot = .zero,
        lastKnownPrice: Double? = nil,
        source: BarcodeSource = .localHistory,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.barcode = barcode
        self.name = name
        self.brand = brand
        self.itemKindRaw = itemKind.rawValue
        self.categoryTag = categoryTag
        self.defaultQuantity = defaultQuantity
        self.defaultUnitRaw = defaultUnit.rawValue
        self.defaultShelfLifeDays = defaultShelfLifeDays
        self.openedShelfLifeDays = openedShelfLifeDays
        self.nutritionBasisRaw = nutritionBasis.rawValue
        self.kcal = nutrition.kcal
        self.proteinG = nutrition.proteinG
        self.carbsG = nutrition.carbsG
        self.fatG = nutrition.fatG
        self.lastKnownPrice = lastKnownPrice
        self.sourceRaw = source.rawValue
        self.updatedAt = updatedAt
    }

    func toLookupResult() -> BarcodeLookupResult {
        BarcodeLookupResult(
            barcode: barcode,
            name: name,
            brand: brand,
            itemKind: InventoryItemKind(rawValue: itemKindRaw) ?? .instantMeal,
            categoryTag: categoryTag,
            defaultQuantity: defaultQuantity,
            defaultUnit: MeasurementUnit(rawValue: defaultUnitRaw) ?? .pack,
            defaultShelfLifeDays: defaultShelfLifeDays,
            openedShelfLifeDays: openedShelfLifeDays,
            nutritionBasis: NutritionBasis(rawValue: nutritionBasisRaw) ?? .per100g,
            nutrition: NutritionSnapshot(kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG),
            lastKnownPrice: lastKnownPrice,
            source: BarcodeSource(rawValue: sourceRaw) ?? .localHistory
        )
    }
}

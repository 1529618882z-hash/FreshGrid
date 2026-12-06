import Foundation
import SwiftData

@Model
final class MealPlanEntry {
    var id: UUID = UUID()
    var dateKey: String = ""
    var slotRaw: String = MealSlot.lunch.rawValue
    var sortOrder: Int = 0
    var isSkipped: Bool = false
    var recipeId: UUID? = nil
    var customTitle: String? = nil
    var servings: Double = 1.0
    var kcal: Double = 0
    var proteinG: Double = 0
    var carbsG: Double = 0
    var fatG: Double = 0
    var isCompleted: Bool = false
    var inventoryDeducted: Bool = false
    var deductionSnapshotJSON: String = ""
    var updatedAt: Date = Date()

    init(
        id: UUID = UUID(),
        dateKey: String,
        slot: MealSlot,
        sortOrder: Int = 0,
        isSkipped: Bool = false,
        recipeId: UUID? = nil,
        customTitle: String? = nil,
        servings: Double = 1.0,
        nutrition: NutritionSnapshot = .zero,
        isCompleted: Bool = false,
        inventoryDeducted: Bool = false,
        deductionSnapshot: [AppliedInventoryDeduction] = [],
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.dateKey = dateKey
        self.slotRaw = slot.rawValue
        self.sortOrder = sortOrder
        self.isSkipped = isSkipped
        self.recipeId = recipeId
        self.customTitle = customTitle
        self.servings = max(0.25, servings)
        self.kcal = max(0, nutrition.kcal)
        self.proteinG = max(0, nutrition.proteinG)
        self.carbsG = max(0, nutrition.carbsG)
        self.fatG = max(0, nutrition.fatG)
        self.isCompleted = isCompleted
        self.inventoryDeducted = inventoryDeducted
        if deductionSnapshot.isEmpty {
            self.deductionSnapshotJSON = ""
        } else if let data = try? JSONEncoder().encode(deductionSnapshot),
                  let text = String(data: data, encoding: .utf8) {
            self.deductionSnapshotJSON = text
        } else {
            self.deductionSnapshotJSON = ""
        }
        self.updatedAt = updatedAt
    }

    var slot: MealSlot {
        get { MealSlot(rawValue: slotRaw) ?? .lunch }
        set { slotRaw = newValue.rawValue }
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

    var deductionSnapshot: [AppliedInventoryDeduction] {
        get {
            guard !deductionSnapshotJSON.isEmpty,
                  let data = deductionSnapshotJSON.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode([AppliedInventoryDeduction].self, from: data) else {
                return []
            }
            return decoded
        }
        set {
            if newValue.isEmpty {
                deductionSnapshotJSON = ""
            } else if let data = try? JSONEncoder().encode(newValue),
                      let text = String(data: data, encoding: .utf8) {
                deductionSnapshotJSON = text
            } else {
                deductionSnapshotJSON = ""
            }
        }
    }

    var hasAssignedMeal: Bool {
        recipeId != nil || !(customTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func makeSourceContext() -> MealPlanSourceContext {
        MealPlanSourceContext(
            entryId: id,
            dateKey: dateKey,
            slot: slot,
            servings: servings,
            isCompleted: isCompleted,
            inventoryDeducted: inventoryDeducted
        )
    }
}

import Foundation
import SwiftData

@MainActor
enum RecipeLibrary {
    static func isClearedSeed(_ recipe: Recipe, through cutoff: Int64) -> Bool {
        recipe.sourceRaw == RecipeSource.seed.rawValue && SyncTimestamp.toMs(recipe.createdAt) <= cutoff
    }

    @discardableResult
    static func clearSeeds(in context: ModelContext, folders: RecipeFolderStore) throws -> Int {
        let targets = try context.fetch(FetchDescriptor<Recipe>()).filter {
            $0.sourceRaw == RecipeSource.seed.rawValue
        }
        let cutoff = targets.reduce(SyncTimestamp.nowMs()) { max($0, SyncTimestamp.toMs($1.createdAt)) }
        for recipe in targets { context.delete(recipe) }
        try context.save()
        folders.rememberSeedCleanup(cutoff)
        return targets.count
    }

    // cookedCount tracks inventory deductions and standalone cooking. Count the
    // other completed meals from their records so undo and replacements are reversible.
    static func additionalCounts(in context: ModelContext) throws -> [UUID: Int] {
        let query = FetchDescriptor<MealPlanEntry>(predicate: #Predicate {
            $0.isCompleted && !$0.isSkipped && !$0.inventoryDeducted
        })
        var counts: [UUID: Int] = [:]
        for entry in try context.fetch(query) {
            if let id = entry.recipeId { counts[id, default: 0] += 1 }
        }
        return counts
    }
}

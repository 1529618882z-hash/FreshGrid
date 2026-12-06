import Foundation

@MainActor
enum MealInventoryCoordinator {
    static func inferredCurrentSlot(at date: Date = Date()) -> MealSlot {
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 5..<10: return .breakfast
        case 10..<15: return .lunch
        case 15..<17: return .snack
        default: return .dinner
        }
    }

    static func findMatchingPendingEntry(
        recipeId: UUID,
        dateKey: String,
        mealPlanRepo: any MealPlanRepositoryProtocol
    ) -> MealPlanEntry? {
        let entries = (try? mealPlanRepo.fetchEntries(for: dateKey)) ?? []
        return entries.first { $0.recipeId == recipeId && !$0.isCompleted && !$0.isSkipped }
    }

    static func previewInventoryForAdjustment(
        inventoryRepo: any InventoryRepositoryProtocol,
        existingSnapshot: [AppliedInventoryDeduction]
    ) -> [InventoryItemSnapshot] {
        var snapshots = ((try? inventoryRepo.fetchActiveItems()) ?? []).map { $0.makeSnapshot() }
        guard !existingSnapshot.isEmpty else { return snapshots }

        var indexById: [UUID: Int] = [:]
        for (idx, snap) in snapshots.enumerated() {
            indexById[snap.id] = idx
        }

        for record in existingSnapshot {
            if let idx = indexById[record.itemId] {
                snapshots[idx] = applyingVirtualRestore(to: snapshots[idx], record: record)
            } else if let model = try? inventoryRepo.fetchItem(id: record.itemId),
                      model.status != .discarded {
                let revived = applyingVirtualRestore(to: model.makeSnapshot(), record: record)
                indexById[revived.id] = snapshots.count
                snapshots.append(revived)
            }
        }
        return snapshots
    }

    static func buildAdjustmentCandidates(
        recipe: RecipeSnapshot,
        servings: Double,
        inventoryRepo: any InventoryRepositoryProtocol,
        existingSnapshot: [AppliedInventoryDeduction]
    ) -> [DeductionCandidate] {
        let preview = previewInventoryForAdjustment(
            inventoryRepo: inventoryRepo,
            existingSnapshot: existingSnapshot
        )
        var candidates = RecipeMatcher.buildDeductionCandidates(
            recipe: recipe,
            servings: servings,
            inventory: preview,
            skipSubstitutes: false
        )
        guard !existingSnapshot.isEmpty else { return candidates }

        let snapshotById = Dictionary(uniqueKeysWithValues: existingSnapshot.map { ($0.itemId, $0) })
        var seenIds = Set<UUID>()

        for idx in candidates.indices {
            let itemId = candidates[idx].itemId
            seenIds.insert(itemId)
            if let record = snapshotById[itemId] {
                candidates[idx].isSelected = true
                switch record.measureMode {
                case .exact:
                    let restoredAmount = RecipeMatcher.convertAmountIfCompatible(
                        amount: record.deductedQuantity,
                        from: record.unit,
                        to: candidates[idx].unit
                    ) ?? record.deductedQuantity
                    candidates[idx].suggestedDeduction = min(
                        candidates[idx].currentQuantity,
                        (restoredAmount * 10).rounded() / 10
                    )
                case .fuzzyLevel:
                    if let live = try? inventoryRepo.fetchItem(id: itemId) {
                        candidates[idx].targetFuzzyLevel = live.fuzzyLevel
                    }
                case .percentage:
                    if let live = try? inventoryRepo.fetchItem(id: itemId) {
                        candidates[idx].targetPercent = live.remainingPercent
                    }
                }
            } else {
                candidates[idx].isSelected = false
            }
        }

        for record in existingSnapshot where !seenIds.contains(record.itemId) {
            guard let live = try? inventoryRepo.fetchItem(id: record.itemId),
                  live.status != .discarded else { continue }
            let virtualSnap = applyingVirtualRestore(to: live.makeSnapshot(), record: record)
            candidates.append(
                DeductionCandidate(
                    itemId: record.itemId,
                    itemName: live.name,
                    ingredientName: "上次已扣条目",
                    isFlexibleMatch: false,
                    isSubstituteMatch: false,
                    isUnitMismatch: false,
                    recipeAmountText: "",
                    measureMode: record.measureMode,
                    currentQuantity: virtualSnap.quantity,
                    unit: live.unit,
                    suggestedDeduction: record.deductedQuantity,
                    currentFuzzyLevel: virtualSnap.fuzzyLevel,
                    targetFuzzyLevel: live.fuzzyLevel,
                    currentPercent: virtualSnap.remainingPercent,
                    targetPercent: live.remainingPercent,
                    isSelected: true
                )
            )
        }

        return candidates
    }

    @discardableResult
    static func completeEntrySilently(
        entry: MealPlanEntry,
        deductInventory: Bool,
        inventoryRepo: any InventoryRepositoryProtocol,
        recipeRepo: any RecipeRepositoryProtocol,
        mealPlanRepo: any MealPlanRepositoryProtocol
    ) throws -> MealSyncOutcome {
        if entry.isCompleted {
            return MealSyncOutcome(
                entryId: entry.id,
                recipeId: entry.recipeId,
                dateKey: entry.dateKey,
                slot: entry.slot,
                servings: entry.servings,
                summaryText: "该餐次已完成打卡",
                canAdjust: entry.recipeId != nil,
                canUndoComplete: false
            )
        }

        if deductInventory,
           !entry.inventoryDeducted,
           let recipeId = entry.recipeId,
           let recipeModel = try recipeRepo.fetchRecipe(id: recipeId) {
            let recipeSnap = recipeModel.makeSnapshot()
            let activeSnaps = try inventoryRepo.fetchActiveItems().map { $0.makeSnapshot() }
            let plan = RecipeMatcher.buildSilentDeductionPlan(
                recipe: recipeSnap,
                servings: entry.servings,
                inventory: activeSnaps
            )
            let applied = try inventoryRepo.applyDeductionsReturningSnapshot(plan.autoCandidates)
            if !applied.isEmpty {
                try recipeRepo.incrementCookedCount(id: recipeId)
            }
            try mealPlanRepo.updateDeductionState(
                entry: entry,
                isCompleted: true,
                deducted: !applied.isEmpty,
                snapshot: applied
            )

            let text: String
            if !applied.isEmpty && plan.skippedManualCount > 0 {
                text = "已扣 \(applied.count) 项库存，另有 \(plan.skippedManualCount) 项待核对"
            } else if !applied.isEmpty {
                text = "已扣 \(applied.count) 项库存并计入\(entry.slot.title)"
            } else if plan.skippedManualCount > 0 {
                text = "已记入\(entry.slot.title)，\(plan.skippedManualCount) 项替代或酱料待核对"
            } else {
                text = "已记入\(entry.slot.title)，库内暂无可自动扣减主料"
            }

            return MealSyncOutcome(
                entryId: entry.id,
                recipeId: recipeId,
                dateKey: entry.dateKey,
                slot: entry.slot,
                servings: entry.servings,
                deductedItemsCount: applied.count,
                skippedManualCount: plan.skippedManualCount,
                summaryText: text,
                canAdjust: true,
                canUndoComplete: true
            )
        }

        try mealPlanRepo.updateDeductionState(
            entry: entry,
            isCompleted: true,
            deducted: entry.inventoryDeducted,
            snapshot: entry.deductionSnapshot
        )
        let label = entry.recipeId != nil ? "已仅记热量，未扣减库存" : "已记入\(entry.slot.title)热量"
        return MealSyncOutcome(
            entryId: entry.id,
            recipeId: entry.recipeId,
            dateKey: entry.dateKey,
            slot: entry.slot,
            servings: entry.servings,
            summaryText: label,
            canAdjust: entry.recipeId != nil,
            canUndoComplete: true
        )
    }

    @discardableResult
    static func uncompleteEntry(
        entry: MealPlanEntry,
        inventoryRepo: any InventoryRepositoryProtocol,
        recipeRepo: any RecipeRepositoryProtocol,
        mealPlanRepo: any MealPlanRepositoryProtocol
    ) throws -> MealSyncOutcome {
        guard entry.isCompleted else {
            return MealSyncOutcome(
                entryId: entry.id,
                recipeId: entry.recipeId,
                dateKey: entry.dateKey,
                slot: entry.slot,
                servings: entry.servings,
                summaryText: "该餐次尚未打卡"
            )
        }

        var restored = 0
        if entry.inventoryDeducted {
            restored = try inventoryRepo.restoreDeductions(entry.deductionSnapshot)
            if let recipeId = entry.recipeId {
                try recipeRepo.decrementCookedCount(id: recipeId)
            }
        }
        try mealPlanRepo.updateDeductionState(
            entry: entry,
            isCompleted: false,
            deducted: false,
            snapshot: []
        )

        let text = restored > 0
            ? "已取消勾选并退回 \(restored) 项库存"
            : "已取消\(entry.slot.title)食用标记"
        return MealSyncOutcome(
            entryId: entry.id,
            recipeId: entry.recipeId,
            dateKey: entry.dateKey,
            slot: entry.slot,
            servings: entry.servings,
            restoredItemsCount: restored,
            summaryText: text
        )
    }

    @discardableResult
    static func rollbackAndRemoveEntry(
        entry: MealPlanEntry,
        inventoryRepo: any InventoryRepositoryProtocol,
        recipeRepo: any RecipeRepositoryProtocol,
        mealPlanRepo: any MealPlanRepositoryProtocol
    ) throws -> MealSyncOutcome {
        let slot = entry.slot
        let dateKey = entry.dateKey
        let servings = entry.servings
        var restored = 0
        if entry.inventoryDeducted {
            restored = try inventoryRepo.restoreDeductions(entry.deductionSnapshot)
            if let recipeId = entry.recipeId {
                try recipeRepo.decrementCookedCount(id: recipeId)
            }
        }
        try mealPlanRepo.removeMeal(entry: entry)
        let text = restored > 0
            ? "已移除该菜并退回 \(restored) 项库存"
            : "已从\(slot.title)移除该菜"
        return MealSyncOutcome(
            entryId: nil,
            recipeId: nil,
            dateKey: dateKey,
            slot: slot,
            servings: servings,
            restoredItemsCount: restored,
            summaryText: text
        )
    }

    @discardableResult
    static func rollbackAndSetSlotSkipped(
        dateKey: String,
        slot: MealSlot,
        isSkipped: Bool,
        inventoryRepo: any InventoryRepositoryProtocol,
        recipeRepo: any RecipeRepositoryProtocol,
        mealPlanRepo: any MealPlanRepositoryProtocol
    ) throws -> MealSyncOutcome? {
        var restoredTotal = 0
        if isSkipped {
            let entries = try mealPlanRepo.fetchEntries(for: dateKey).filter { $0.slot == slot }
            for entry in entries where entry.inventoryDeducted {
                restoredTotal += try inventoryRepo.restoreDeductions(entry.deductionSnapshot)
                if let recipeId = entry.recipeId {
                    try recipeRepo.decrementCookedCount(id: recipeId)
                }
                try mealPlanRepo.updateDeductionState(
                    entry: entry,
                    isCompleted: false,
                    deducted: false,
                    snapshot: []
                )
            }
        }
        try mealPlanRepo.setSkipped(dateKey: dateKey, slot: slot, isSkipped: isSkipped)
        guard restoredTotal > 0 else { return nil }
        return MealSyncOutcome(
            entryId: nil,
            recipeId: nil,
            dateKey: dateKey,
            slot: slot,
            servings: 1.0,
            restoredItemsCount: restoredTotal,
            summaryText: "已跳过\(slot.title)并退回 \(restoredTotal) 项库存"
        )
    }

    @discardableResult
    static func assignAndOptionallyCompleteRecipe(
        dateKey: String,
        slot: MealSlot,
        targetEntryId: UUID?,
        recipe: RecipeSnapshot,
        servings: Double,
        markCompleted: Bool,
        deductInventory: Bool,
        inventoryRepo: any InventoryRepositoryProtocol,
        recipeRepo: any RecipeRepositoryProtocol,
        mealPlanRepo: any MealPlanRepositoryProtocol
    ) throws -> MealSyncOutcome {
        var restoredOld = 0
        if let targetEntryId,
           let existing = try mealPlanRepo.fetchEntry(id: targetEntryId),
           existing.inventoryDeducted {
            restoredOld = try inventoryRepo.restoreDeductions(existing.deductionSnapshot)
            if let oldRecipeId = existing.recipeId {
                try recipeRepo.decrementCookedCount(id: oldRecipeId)
            }
        }

        if (try recipeRepo.fetchRecipe(id: recipe.id)) == nil {
            _ = try recipeRepo.saveGeneratedRecipe(recipe, favorite: recipe.isFavorite)
        }

        let entry = try mealPlanRepo.addOrFillRecipe(
            dateKey: dateKey,
            slot: slot,
            targetEntryId: targetEntryId,
            recipe: recipe,
            servings: servings,
            markCompleted: false,
            deducted: false,
            snapshot: []
        )

        if markCompleted {
            var outcome = try completeEntrySilently(
                entry: entry,
                deductInventory: deductInventory,
                inventoryRepo: inventoryRepo,
                recipeRepo: recipeRepo,
                mealPlanRepo: mealPlanRepo
            )
            outcome.restoredItemsCount = restoredOld
            if restoredOld > 0 {
                outcome.summaryText = "已退回原餐 \(restoredOld) 项，" + outcome.summaryText
            }
            return outcome
        }

        let text = restoredOld > 0
            ? "已更换为\(recipe.title)并退回原餐 \(restoredOld) 项库存"
            : "已排入\(slot.title)：\(recipe.title)"
        return MealSyncOutcome(
            entryId: entry.id,
            recipeId: recipe.id,
            dateKey: dateKey,
            slot: slot,
            servings: servings,
            restoredItemsCount: restoredOld,
            summaryText: text
        )
    }

    @discardableResult
    static func assignCustomMealWithRollback(
        dateKey: String,
        slot: MealSlot,
        targetEntryId: UUID?,
        title: String,
        nutrition: NutritionSnapshot,
        markCompleted: Bool,
        inventoryRepo: any InventoryRepositoryProtocol,
        recipeRepo: any RecipeRepositoryProtocol,
        mealPlanRepo: any MealPlanRepositoryProtocol
    ) throws -> MealSyncOutcome {
        var restoredOld = 0
        if let targetEntryId,
           let existing = try mealPlanRepo.fetchEntry(id: targetEntryId),
           existing.inventoryDeducted {
            restoredOld = try inventoryRepo.restoreDeductions(existing.deductionSnapshot)
            if let oldRecipeId = existing.recipeId {
                try recipeRepo.decrementCookedCount(id: oldRecipeId)
            }
        }
        let saved = try mealPlanRepo.addOrFillCustomMeal(
            dateKey: dateKey,
            slot: slot,
            targetEntryId: targetEntryId,
            title: title,
            nutrition: nutrition,
            markCompleted: markCompleted
        )
        let text = restoredOld > 0
            ? "已更换为\(saved.customTitle ?? title)并退回原餐 \(restoredOld) 项库存"
            : (markCompleted ? "已记入\(slot.title)热量" : "已排入\(slot.title)")
        return MealSyncOutcome(
            entryId: saved.id,
            recipeId: nil,
            dateKey: dateKey,
            slot: slot,
            servings: 1.0,
            restoredItemsCount: restoredOld,
            summaryText: text,
            canAdjust: false,
            canUndoComplete: markCompleted
        )
    }

    @discardableResult
    static func completeRecipeFromSheet(
        recipe: RecipeSnapshot,
        dateKey: String,
        slot: MealSlot,
        targetEntryId: UUID?,
        loggedServings: Double,
        logToPlan: Bool,
        candidates: [DeductionCandidate],
        inventoryRepo: any InventoryRepositoryProtocol,
        recipeRepo: any RecipeRepositoryProtocol,
        mealPlanRepo: any MealPlanRepositoryProtocol
    ) throws -> MealSyncOutcome {
        let existingEntry = targetEntryId.flatMap { try? mealPlanRepo.fetchEntry(id: $0) }
        let wasAlreadyDeducted = existingEntry?.inventoryDeducted ?? false
        let oldRecipeId = existingEntry?.recipeId

        if wasAlreadyDeducted, let existingEntry {
            _ = try inventoryRepo.restoreDeductions(existingEntry.deductionSnapshot)
        }

        if (try recipeRepo.fetchRecipe(id: recipe.id)) == nil {
            _ = try recipeRepo.saveGeneratedRecipe(recipe, favorite: recipe.isFavorite)
        }

        let applied = try inventoryRepo.applyDeductionsReturningSnapshot(candidates)

        if wasAlreadyDeducted {
            if let oldRecipeId, oldRecipeId != recipe.id {
                try recipeRepo.decrementCookedCount(id: oldRecipeId)
                if !applied.isEmpty {
                    try recipeRepo.incrementCookedCount(id: recipe.id)
                }
            } else if applied.isEmpty {
                try recipeRepo.decrementCookedCount(id: recipe.id)
            }
        } else if !applied.isEmpty || !logToPlan {
            try recipeRepo.incrementCookedCount(id: recipe.id)
        }

        var savedEntryId: UUID? = existingEntry?.id
        if logToPlan {
            let saved = try mealPlanRepo.addOrFillRecipe(
                dateKey: dateKey,
                slot: slot,
                targetEntryId: existingEntry?.id,
                recipe: recipe,
                servings: loggedServings,
                markCompleted: true,
                deducted: !applied.isEmpty,
                snapshot: applied
            )
            savedEntryId = saved.id
        }

        let text: String
        if logToPlan {
            if wasAlreadyDeducted {
                text = applied.isEmpty
                    ? "已退回扣减，保留\(slot.title)热量记录"
                    : "已更新\(slot.title)扣减，共 \(applied.count) 项库存"
            } else if !applied.isEmpty {
                text = "已扣 \(applied.count) 项库存，并记入\(slot.title)"
            } else {
                text = "已记入\(slot.title)，未扣减库存"
            }
        } else {
            text = applied.isEmpty
                ? "已完成烹饪记录"
                : "已扣 \(applied.count) 项库存"
        }

        return MealSyncOutcome(
            entryId: savedEntryId,
            recipeId: recipe.id,
            dateKey: dateKey,
            slot: slot,
            servings: loggedServings,
            deductedItemsCount: applied.count,
            summaryText: text,
            canAdjust: savedEntryId != nil,
            canUndoComplete: savedEntryId != nil && !wasAlreadyDeducted
        )
    }

    private static func applyingVirtualRestore(
        to snapshot: InventoryItemSnapshot,
        record: AppliedInventoryDeduction
    ) -> InventoryItemSnapshot {
        var copy = snapshot
        switch record.measureMode {
        case .exact:
            let delta = RecipeMatcher.convertAmountIfCompatible(
                amount: record.deductedQuantity,
                from: record.unit,
                to: copy.unit
            ) ?? record.deductedQuantity
            copy.quantity = max(0, ((copy.quantity + delta) * 10).rounded() / 10)
        case .fuzzyLevel:
            if let prev = record.previousFuzzyLevel {
                copy.fuzzyLevel = prev
            }
        case .percentage:
            if let prev = record.previousPercent {
                copy.remainingPercent = max(0, min(100, prev))
            }
        }
        return copy
    }
}

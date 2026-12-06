import SwiftUI

private struct AssignSlotTarget: Identifiable {
    let id = UUID()
    let slot: MealSlot
    let replacingEntryId: UUID?
}

private struct AdjustDeductionTarget: Identifiable {
    let id = UUID()
    let recipe: RecipeSnapshot
    let context: MealPlanSourceContext
}

private struct PlanRecipeDetailTarget: Hashable, Identifiable {
    var id: UUID { context.entryId }
    let recipe: RecipeSnapshot
    let context: MealPlanSourceContext
}

struct PlanView: View {
    @Environment(AppContainer.self) private var container

    @State private var selectedDate: Date = Date()
    @State private var profile: UserProfileSettings? = nil
    @State private var entries: [MealPlanEntry] = []
    @State private var allRecipes: [Recipe] = []

    @State private var showGoalSheet = false
    @State private var assignTarget: AssignSlotTarget? = nil
    @State private var adjustTarget: AdjustDeductionTarget? = nil
    @State private var recipeDetailTarget: PlanRecipeDetailTarget? = nil
    @State private var syncToast: MealSyncOutcome? = nil
    @State private var toastDismissTask: Task<Void, Never>? = nil

    private var dateKey: String {
        DateKeyFormatter.key(for: selectedDate)
    }

    private var isToday: Bool {
        Calendar.current.isDateInToday(selectedDate)
    }

    private var dailyTarget: NutritionSnapshot {
        profile?.dailyTargetNutrition ?? NutritionSnapshot(kcal: 1600, proteinG: 100, carbsG: 160, fatG: 55)
    }

    private var entriesBySlot: [MealSlot: [MealPlanEntry]] {
        Dictionary(grouping: entries, by: \.slot)
    }

    private var slotBudgets: [MealSlotBudget] {
        let grouped = entriesBySlot
        var partialCompleted = NutritionSnapshot.zero
        var inputs: [NutritionBudgetCalculator.SlotInput] = []

        for slot in MealSlot.allCases {
            let rows = grouped[slot] ?? []
            let skipped = !rows.isEmpty && rows.allSatisfy(\.isSkipped)
            let assigned = rows.filter(\.hasAssignedMeal)
            let allDone = !assigned.isEmpty && assigned.allSatisfy(\.isCompleted)
            let completedNutrition = assigned
                .filter(\.isCompleted)
                .reduce(NutritionSnapshot.zero) { $0 + $1.nutrition }

            if !skipped && !allDone && completedNutrition.kcal > 0 {
                partialCompleted = partialCompleted + completedNutrition
            }
            inputs.append(
                NutritionBudgetCalculator.SlotInput(
                    slot: slot,
                    isSkipped: skipped,
                    isCompleted: allDone,
                    loggedNutrition: allDone ? completedNutrition : .zero
                )
            )
        }

        let effectiveTarget = dailyTarget - partialCompleted
        return NutritionBudgetCalculator.allocateBudgets(dailyTarget: effectiveTarget, slots: inputs)
    }

    private var consumedNutrition: NutritionSnapshot {
        entries
            .filter { $0.hasAssignedMeal && $0.isCompleted && !$0.isSkipped }
            .reduce(NutritionSnapshot.zero) { $0 + $1.nutrition }
    }

    private var remainingNutrition: NutritionSnapshot {
        dailyTarget - consumedNutrition
    }

    private var allSlotsSkipped: Bool {
        !entries.isEmpty && MealSlot.allCases.allSatisfy { slot in
            let rows = entriesBySlot[slot] ?? []
            return !rows.isEmpty && rows.allSatisfy(\.isSkipped)
        }
    }

    private var fastingStatus: FastingWindowStatus {
        guard let profile else {
            return NutritionBudgetCalculator.fastingStatus(mode: .none, startMinute: 720, endMinute: 1200)
        }
        return NutritionBudgetCalculator.fastingStatus(
            mode: profile.fastingMode,
            startMinute: profile.eatingWindowStartMinute,
            endMinute: profile.eatingWindowEndMinute
        )
    }

    var body: some View {
        NavigationStack {
            mainScrollCanvas
                .navigationTitle("计划")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showGoalSheet = true
                        } label: {
                            Label("目标与断食", systemImage: "target")
                        }
                    }
                }
                .safeAreaInset(edge: .top) {
                    if let toast = syncToast {
                        syncToastBanner(toast)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .sheet(isPresented: $showGoalSheet, onDismiss: reload) {
                    NutritionGoalSheet()
                }
                .sheet(item: $assignTarget, onDismiss: reload) { target in
                    AssignMealSheet(
                        dateKey: dateKey,
                        slot: target.slot,
                        replacingEntryId: target.replacingEntryId,
                        recipes: allRecipes,
                        suggestedKcal: slotBudgets.first(where: { $0.slot == target.slot })?.allocatedBudget.kcal ?? 450
                    ) { outcome in
                        reload()
                        if let outcome {
                            presentToast(outcome)
                        }
                    }
                }
                .sheet(item: $adjustTarget, onDismiss: reload) { target in
                    DeductionConfirmSheet(
                        recipe: target.recipe,
                        cookingServings: target.context.servings,
                        targetDateKey: target.context.dateKey,
                        planContext: target.context
                    ) { outcome in
                        reload()
                        presentToast(outcome)
                    }
                }
                .navigationDestination(item: $recipeDetailTarget) { target in
                    RecipeDetailView(initialRecipe: target.recipe, planContext: target.context)
                }
                .onAppear(perform: reload)
                .onDisappear {
                    toastDismissTask?.cancel()
                }
                .onChange(of: selectedDate) { _, _ in
                    reload()
                }
                .onChange(of: container.dataRevision) { _, _ in
                    reload()
                }
        }
    }

    private var mainScrollCanvas: some View {
        ZStack {
            Color.appCanvas.ignoresSafeArea()

            ScrollView {
                VStack(spacing: AppSpacing.sectionGap) {
                    dateNavigationRow
                    fastingAndNutritionCard

                    if let profile, profile.fastingMode != .none {
                        fastingSkipSuggestionBar(profile: profile)
                    }

                    if allSlotsSkipped {
                        allSkippedBanner
                    }

                    slotCardsStack
                }
                .padding(.horizontal, AppSpacing.screenHorizontal)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
        }
    }

    private var slotCardsStack: some View {
        let grouped = entriesBySlot
        let budgets = slotBudgets
        return VStack(spacing: 10) {
            ForEach(MealSlot.allCases) { slot in
                let rows = grouped[slot] ?? []
                let isSkipped = !rows.isEmpty && rows.allSatisfy(\.isSkipped)
                let assigned = rows.filter(\.hasAssignedMeal)
                let budget = budgets.first(where: { $0.slot == slot })

                MealSlotGroupCard(
                    slot: slot,
                    isSkipped: isSkipped,
                    assignedEntries: assigned,
                    budget: budget,
                    onToggleSkip: {
                        handleToggleSkip(slot: slot, currentlySkipped: isSkipped)
                    },
                    onAddMeal: {
                        assignTarget = AssignSlotTarget(slot: slot, replacingEntryId: nil)
                    },
                    onToggleComplete: handleToggleComplete,
                    onCompleteWithoutDeduction: handleCompleteWithoutDeduction,
                    onAdjustDeduction: openAdjustDeduction,
                    onReplaceMeal: { entry in
                        assignTarget = AssignSlotTarget(slot: slot, replacingEntryId: entry.id)
                    },
                    onRemoveMeal: handleRemoveMeal,
                    onOpenRecipe: openRecipeDetail
                )
            }
        }
    }

    private func syncToastBanner(_ toast: MealSyncOutcome) -> some View {
        HStack(spacing: 8) {
            Image(systemName: toast.restoredItemsCount > 0 && toast.deductedItemsCount == 0
                  ? "arrow.uturn.backward.circle.fill"
                  : "checkmark.circle.fill")
                .font(.subheadline)
                .foregroundStyle(toast.restoredItemsCount > 0 && toast.deductedItemsCount == 0
                                 ? Color.statusSoon
                                 : Color.statusFresh)

            Text(toast.summaryText)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)

            Spacer(minLength: 4)

            if toast.canAdjust, let entryId = toast.entryId {
                Button("调整") {
                    dismissToast()
                    if let entry = try? container.mealPlan.fetchEntry(id: entryId) {
                        openAdjustDeduction(entry)
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.appAccent)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.appAccentSoft, in: Capsule())
                .buttonStyle(.plain)
            }

            if toast.canUndoComplete, let entryId = toast.entryId {
                Button("撤销") {
                    dismissToast()
                    if let entry = try? container.mealPlan.fetchEntry(id: entryId) {
                        withAnimation(.snappy(duration: 0.25)) {
                            let undoOutcome = container.uncompletePlanEntry(entry)
                            reload()
                            if let undoOutcome {
                                presentToast(undoOutcome)
                            }
                        }
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.appSurfaceSecondary, in: Capsule())
                .buttonStyle(.plain)
            }

            Button {
                dismissToast()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.appSurface, in: RoundedRectangle(cornerRadius: AppRadius.compactCard, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.compactCard, style: .continuous)
                .strokeBorder(Color.appBorderSubtle, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.08), radius: 8, y: 3)
        .padding(.horizontal, AppSpacing.screenHorizontal)
        .padding(.top, 4)
    }

    private var dateNavigationRow: some View {
        HStack {
            Button {
                shiftDate(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.glass)

            Spacer()

            VStack(spacing: 2) {
                Text(isToday ? "今日餐次" : selectedDate.formatted(.dateTime.month().day().weekday(.abbreviated)))
                    .font(.headline.weight(.semibold))
                Text(dateKey)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            if !isToday {
                Button("回今天") {
                    selectedDate = Date()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.appAccent)
                .padding(.leading, 4)
            }

            Spacer()

            Button {
                shiftDate(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.glass)
        }
    }

    private var fastingAndNutritionCard: some View {
        let kcalRatio = dailyTarget.kcal > 0 ? min(1.0, consumedNutrition.kcal / dailyTarget.kcal) : 0
        let overTarget = consumedNutrition.kcal > dailyTarget.kcal * 1.05

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(fastingStatus.mode.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.appAccent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.appAccentSoft, in: Capsule())

                        if fastingStatus.mode != .none {
                            Text(fastingStatus.windowRangeText)
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text(fastingStatus.statusTitle)
                        .font(.headline.weight(.semibold))
                        .padding(.top, 2)

                    if fastingStatus.mode != .none {
                        Text(fastingStatus.countdownText)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("剩余热量")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(Int(remainingNutrition.kcal.rounded()))")
                        .font(.title.weight(.bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(overTarget ? Color.statusUrgent : Color.primary)
                    Text("/ \(Int(dailyTarget.kcal.rounded())) kcal")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.appSurfaceSecondary)
                    Capsule()
                        .fill(overTarget ? Color.statusUrgent : Color.appAccent)
                        .frame(width: geo.size.width * kcalRatio)
                }
            }
            .frame(height: 8)

            HStack(spacing: 8) {
                MacroMetricChip(
                    title: "蛋白质",
                    value: consumedNutrition.proteinG,
                    unit: "g",
                    target: dailyTarget.proteinG,
                    tint: .appAccent
                )
                MacroMetricChip(
                    title: "碳水",
                    value: consumedNutrition.carbsG,
                    unit: "g",
                    target: dailyTarget.carbsG,
                    tint: .zoneChilledTint
                )
                MacroMetricChip(
                    title: "脂肪",
                    value: consumedNutrition.fatG,
                    unit: "g",
                    target: dailyTarget.fatG,
                    tint: .statusSoon
                )
            }
        }
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 16)
    }

    private func fastingSkipSuggestionBar(profile: UserProfileSettings) -> some View {
        let suggested = NutritionBudgetCalculator.suggestedSkippedSlots(
            mode: profile.fastingMode,
            startMinute: profile.eatingWindowStartMinute,
            endMinute: profile.eatingWindowEndMinute
        )
        let currentlySkipped = Set(MealSlot.allCases.filter { slot in
            let rows = entriesBySlot[slot] ?? []
            return !rows.isEmpty && rows.allSatisfy(\.isSkipped)
        })
        let mismatch = !suggested.isEmpty && !suggested.isSubset(of: currentlySkipped)

        return Group {
            if mismatch {
                let names = MealSlot.allCases.filter { suggested.contains($0) }.map(\.title).joined(separator: "、")
                HStack(spacing: 10) {
                    Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                        .foregroundStyle(Color.appAccent)
                    Text("按 \(profile.fastingMode.title) 窗口建议跳过：\(names)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("一键应用") {
                        withAnimation(.snappy(duration: 0.25)) {
                            var restoredTotal = 0
                            for slot in MealSlot.allCases {
                                if let outcome = container.setPlanSlotSkippedWithRollback(
                                    dateKey: dateKey,
                                    slot: slot,
                                    isSkipped: suggested.contains(slot)
                                ) {
                                    restoredTotal += outcome.restoredItemsCount
                                }
                            }
                            reload()
                            if restoredTotal > 0 {
                                presentToast(
                                    MealSyncOutcome(
                                        entryId: nil,
                                        recipeId: nil,
                                        dateKey: dateKey,
                                        slot: .breakfast,
                                        servings: 1.0,
                                        restoredItemsCount: restoredTotal,
                                        summaryText: "已应用断食跳过并退回 \(restoredTotal) 项库存"
                                    )
                                )
                            }
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
                }
                .appContentCard(cornerRadius: AppRadius.compactCard, padding: 12)
            }
        }
    }

    private var allSkippedBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.statusSoon)
            Text("当日全部餐次均已跳过，热量预算暂未分配。请开启至少一个餐次。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .appContentCard(cornerRadius: AppRadius.compactCard, padding: 12)
    }

    // MARK: - Actions

    private func handleToggleSkip(slot: MealSlot, currentlySkipped: Bool) {
        withAnimation(.snappy(duration: 0.28)) {
            let outcome = container.setPlanSlotSkippedWithRollback(
                dateKey: dateKey,
                slot: slot,
                isSkipped: !currentlySkipped
            )
            reload()
            if let outcome {
                presentToast(outcome)
            }
        }
    }

    private func handleToggleComplete(_ entry: MealPlanEntry) {
        withAnimation(.snappy(duration: 0.25)) {
            let outcome: MealSyncOutcome?
            if entry.isCompleted {
                outcome = container.uncompletePlanEntry(entry)
            } else {
                outcome = container.completePlanEntrySilently(entry, deductInventory: true)
            }
            reload()
            if let outcome {
                presentToast(outcome)
            }
        }
    }

    private func handleCompleteWithoutDeduction(_ entry: MealPlanEntry) {
        withAnimation(.snappy(duration: 0.25)) {
            let outcome = container.completePlanEntrySilently(entry, deductInventory: false)
            reload()
            if let outcome {
                presentToast(outcome)
            }
        }
    }

    private func handleRemoveMeal(_ entry: MealPlanEntry) {
        withAnimation(.snappy(duration: 0.25)) {
            let outcome = container.removePlanEntryWithRollback(entry)
            reload()
            if let outcome, outcome.restoredItemsCount > 0 {
                presentToast(outcome)
            }
        }
    }

    private func openAdjustDeduction(_ entry: MealPlanEntry) {
        guard let recipeId = entry.recipeId,
              let recipe = allRecipes.first(where: { $0.id == recipeId })
                ?? (try? container.recipe.fetchRecipe(id: recipeId)) else {
            return
        }
        adjustTarget = AdjustDeductionTarget(
            recipe: recipe.makeSnapshot(),
            context: entry.makeSourceContext()
        )
    }

    private func openRecipeDetail(_ entry: MealPlanEntry) {
        guard let recipeId = entry.recipeId,
              let recipe = allRecipes.first(where: { $0.id == recipeId })
                ?? (try? container.recipe.fetchRecipe(id: recipeId)) else {
            return
        }
        recipeDetailTarget = PlanRecipeDetailTarget(
            recipe: recipe.makeSnapshot(),
            context: entry.makeSourceContext()
        )
    }

    private func presentToast(_ outcome: MealSyncOutcome) {
        toastDismissTask?.cancel()
        withAnimation(.snappy(duration: 0.25)) {
            syncToast = outcome
        }
        toastDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.25)) {
                syncToast = nil
            }
        }
    }

    private func dismissToast() {
        toastDismissTask?.cancel()
        toastDismissTask = nil
        withAnimation(.snappy(duration: 0.2)) {
            syncToast = nil
        }
    }

    private func shiftDate(by days: Int) {
        if let next = Calendar.current.date(byAdding: .day, value: days, to: selectedDate) {
            selectedDate = next
        }
    }

    private func reload() {
        profile = try? container.settings.fetchOrCreateSettings()
        entries = (try? container.mealPlan.ensureDefaultSlots(for: dateKey)) ?? []
        allRecipes = (try? container.recipe.fetchAll()) ?? []
    }
}

private struct MealSlotGroupCard: View {
    let slot: MealSlot
    let isSkipped: Bool
    let assignedEntries: [MealPlanEntry]
    let budget: MealSlotBudget?
    let onToggleSkip: () -> Void
    let onAddMeal: () -> Void
    let onToggleComplete: (MealPlanEntry) -> Void
    let onCompleteWithoutDeduction: (MealPlanEntry) -> Void
    let onAdjustDeduction: (MealPlanEntry) -> Void
    let onReplaceMeal: (MealPlanEntry) -> Void
    let onRemoveMeal: (MealPlanEntry) -> Void
    let onOpenRecipe: (MealPlanEntry) -> Void

    private var allCompleted: Bool {
        !assignedEntries.isEmpty && assignedEntries.allSatisfy(\.isCompleted)
    }

    private var slotTotalKcal: Double {
        assignedEntries.reduce(0) { $0 + $1.kcal }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow

            if !isSkipped {
                if assignedEntries.isEmpty {
                    emptySlotTile
                } else {
                    VStack(spacing: 8) {
                        ForEach(assignedEntries, id: \.id) { entry in
                            mealEntryTile(entry)
                        }
                    }
                }
            }
        }
        .opacity(isSkipped ? 0.68 : 1.0)
        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Image(systemName: slot.iconName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isSkipped ? Color.secondary : Color.appAccent)
                .frame(width: 24)

            Text(slot.title)
                .font(.headline.weight(.semibold))
                .foregroundStyle(isSkipped ? .secondary : .primary)

            if isSkipped {
                Text("已跳过")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.appSurfaceSecondary, in: Capsule())
            } else if assignedEntries.count > 1 {
                Text("\(assignedEntries.count) 道 · \(Int(slotTotalKcal.rounded())) kcal")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(allCompleted ? Color.secondary : Color.appAccent)
            } else if let allocated = budget?.allocatedBudget, !allCompleted {
                Text("建议 \(Int(allocated.kcal.rounded())) kcal")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(Color.appAccent)
            }

            Spacer(minLength: 4)

            if !isSkipped && !assignedEntries.isEmpty {
                Button(action: onAddMeal) {
                    Label("加菜", systemImage: "plus")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.appAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.appAccentSoft, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            Button(isSkipped ? "恢复此餐" : "跳过此餐", action: onToggleSkip)
                .font(.caption.weight(.medium))
                .foregroundStyle(isSkipped ? Color.appAccent : Color.secondary)
                .buttonStyle(.plain)
        }
    }

    private var emptySlotTile: some View {
        HStack {
            if let allocated = budget?.allocatedBudget, allocated.kcal > 0 {
                Text("预算：蛋 \(Int(allocated.proteinG.rounded()))g · 碳 \(Int(allocated.carbsG.rounded()))g · 脂 \(Int(allocated.fatG.rounded()))g")
                    .font(.caption)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.secondary)
            } else {
                Text("暂未安排餐食")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: onAddMeal) {
                Label("安排", systemImage: "plus")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.appAccentSoft, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .appConcentricTile(minimumRadius: 12)
    }

    private func mealEntryTile(_ entry: MealPlanEntry) -> some View {
        HStack(spacing: 10) {
            Button {
                onToggleComplete(entry)
            } label: {
                Image(systemName: entry.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(entry.isCompleted ? Color.statusFresh : Color.secondary)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.customTitle ?? "已安排食谱")
                        .font(.body.weight(.medium))
                        .strikethrough(entry.isCompleted, color: .secondary)
                        .lineLimit(1)

                    if abs(entry.servings - 1.0) > 0.01 {
                        Text("\(formatServings(entry.servings))份")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    if entry.isCompleted && entry.inventoryDeducted {
                        statusTag("已扣库存", color: .statusFresh)
                    } else if entry.isCompleted && entry.recipeId != nil {
                        statusTag("仅记热量", color: .secondary)
                    }
                }

                Text("\(Int(entry.kcal.rounded())) kcal · 蛋 \(Int(entry.proteinG.rounded()))g · 碳 \(Int(entry.carbsG.rounded()))g · 脂 \(Int(entry.fatG.rounded()))g")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if entry.recipeId != nil {
                    onOpenRecipe(entry)
                }
            }

            Spacer(minLength: 4)

            entryActionMenu(entry)
        }
        .padding(10)
        .appConcentricTile(minimumRadius: 12)
    }

    private func entryActionMenu(_ entry: MealPlanEntry) -> some View {
        Menu {
            if entry.recipeId != nil {
                Button("查看食谱详情") {
                    onOpenRecipe(entry)
                }
                if entry.isCompleted {
                    Button(entry.inventoryDeducted ? "调整库存扣减" : "补扣库存") {
                        onAdjustDeduction(entry)
                    }
                } else {
                    Button("仅记已吃不扣库存") {
                        onCompleteWithoutDeduction(entry)
                    }
                }
            }
            Button("更换此菜") {
                onReplaceMeal(entry)
            }
            Button(entry.inventoryDeducted ? "删除并退回库存" : "删除此菜", role: .destructive) {
                onRemoveMeal(entry)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
        }
    }

    private func statusTag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule())
    }

    private func formatServings(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(format: "%.1f", value)
    }
}

private struct AssignMealSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let dateKey: String
    let slot: MealSlot
    let replacingEntryId: UUID?
    let recipes: [Recipe]
    let suggestedKcal: Double
    let onSaved: (MealSyncOutcome?) -> Void

    @State private var mode: Int = 0
    @State private var searchText: String = ""
    @State private var servings: Double = 1.0

    @State private var customTitle: String = ""
    @State private var customKcal: String = ""
    @State private var customProtein: String = ""
    @State private var customCarbs: String = ""
    @State private var customFat: String = ""
    @State private var markCompleted: Bool = false
    @State private var deductInventory: Bool = true

    private var filteredRecipes: [Recipe] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = trimmed.isEmpty ? recipes : recipes.filter { rec in
            rec.title.lowercased().contains(trimmed)
                || rec.summary.lowercased().contains(trimmed)
                || rec.folderName.lowercased().contains(trimmed)
                || rec.ingredients.contains(where: {
                    $0.name.lowercased().contains(trimmed)
                        || RecipeMatcher.matchesSearchQuery(trimmed, itemName: $0.name)
                })
        }
        return base.sorted {
            abs($0.perServingKcal - suggestedKcal) < abs($1.perServingKcal - suggestedKcal)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("方式", selection: $mode) {
                    Text("从食谱选择").tag(0)
                    Text("自定义快记").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                if mode == 0 {
                    recipePickerList
                } else {
                    customMealForm
                }
            }
            .navigationTitle(replacingEntryId == nil ? "安排\(slot.title)" : "更换\(slot.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                if mode == 1 {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") { saveCustomMeal() }
                            .fontWeight(.semibold)
                            .disabled(customTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }

    private var recipePickerList: some View {
        List {
            Section {
                Stepper(value: $servings, in: 0.5...4.0, step: 0.5) {
                    Text("食用份数：\(servings.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(servings)) : String(format: "%.1f", servings)) 份")
                        .monospacedDigit()
                }
                Toggle("直接标记已食用", isOn: $markCompleted)
                    .tint(Color.appAccent)
                if markCompleted {
                    Toggle("同时扣减冰箱库存", isOn: $deductInventory)
                        .tint(Color.appAccent)
                }
            } footer: {
                if markCompleted && deductInventory {
                    Text("将自动扣减可换算单位的精确同名与子部位库存，吃剩菜或外食时可关闭。")
                }
            }

            Section("按热量接近度排序 · 本餐建议 \(Int(suggestedKcal.rounded())) kcal") {
                ForEach(filteredRecipes, id: \.id) { recipe in
                    Button {
                        let outcome = container.assignRecipeToPlan(
                            dateKey: dateKey,
                            slot: slot,
                            targetEntryId: replacingEntryId,
                            recipe: recipe.makeSnapshot(),
                            servings: servings,
                            markCompleted: markCompleted,
                            deductInventory: deductInventory
                        )
                        onSaved(outcome)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(recipe.title)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text("\(recipe.prepMinutes) 分钟 · 蛋 \(Int((recipe.perServingProteinG * servings).rounded()))g")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(Int((recipe.perServingKcal * servings).rounded())) kcal")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color.appAccent)
                        }
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "筛选食谱名称或食材")
    }

    private var customMealForm: some View {
        Form {
            Section("临时餐食") {
                TextField("名称，如 全家饭团加美式", text: $customTitle)
                TextField("热量 kcal", text: $customKcal)
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                TextField("蛋白质 g（选填）", text: $customProtein)
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                TextField("碳水 g（选填）", text: $customCarbs)
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                TextField("脂肪 g（选填）", text: $customFat)
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                Toggle("直接标记已食用", isOn: $markCompleted)
                    .tint(Color.appAccent)
            }
        }
    }

    private func saveCustomMeal() {
        let nutrition = NutritionSnapshot(
            kcal: Double(customKcal) ?? 0,
            proteinG: Double(customProtein) ?? 0,
            carbsG: Double(customCarbs) ?? 0,
            fatG: Double(customFat) ?? 0
        )
        let outcome = container.assignCustomMealToPlan(
            dateKey: dateKey,
            slot: slot,
            targetEntryId: replacingEntryId,
            title: customTitle,
            nutrition: nutrition,
            markCompleted: markCompleted
        )
        onSaved(outcome)
        dismiss()
    }
}

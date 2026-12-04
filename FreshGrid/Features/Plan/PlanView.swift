import SwiftUI

struct PlanView: View {
    @Environment(AppContainer.self) private var container

    @State private var selectedDate: Date = Date()
    @State private var profile: UserProfileSettings? = nil
    @State private var entries: [MealPlanEntry] = []
    @State private var allRecipes: [Recipe] = []

    @State private var showGoalSheet = false
    @State private var assigningSlot: MealSlot? = nil
    @State private var selectedRecipeDetail: RecipeSnapshot? = nil

    private var dateKey: String {
        DateKeyFormatter.key(for: selectedDate)
    }

    private var isToday: Bool {
        Calendar.current.isDateInToday(selectedDate)
    }

    private var dailyTarget: NutritionSnapshot {
        profile?.dailyTargetNutrition ?? NutritionSnapshot(kcal: 1600, proteinG: 100, carbsG: 160, fatG: 55)
    }

    private var slotBudgets: [MealSlotBudget] {
        let inputs = entries.map { entry in
            NutritionBudgetCalculator.SlotInput(
                slot: entry.slot,
                isSkipped: entry.isSkipped,
                isCompleted: entry.isCompleted,
                loggedNutrition: entry.nutrition
            )
        }
        return NutritionBudgetCalculator.allocateBudgets(dailyTarget: dailyTarget, slots: inputs)
    }

    private var consumedNutrition: NutritionSnapshot {
        entries
            .filter { $0.isCompleted && !$0.isSkipped }
            .reduce(NutritionSnapshot.zero) { $0 + $1.nutrition }
    }

    private var remainingNutrition: NutritionSnapshot {
        dailyTarget - consumedNutrition
    }

    private var allSlotsSkipped: Bool {
        !entries.isEmpty && entries.allSatisfy(\.isSkipped)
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

                        let currentBudgets = slotBudgets
                        VStack(spacing: 10) {
                            ForEach(entries, id: \.id) { entry in
                                let budget = currentBudgets.first(where: { $0.slot == entry.slot })
                                MealSlotCard(
                                    entry: entry,
                                    budget: budget,
                                    onToggleSkip: {
                                        withAnimation(.snappy(duration: 0.28)) {
                                            try? container.mealPlan.setSkipped(dateKey: dateKey, slot: entry.slot, isSkipped: !entry.isSkipped)
                                            reload()
                                        }
                                    },
                                    onToggleComplete: {
                                        withAnimation(.snappy(duration: 0.25)) {
                                            try? container.mealPlan.setCompleted(entry: entry, isCompleted: !entry.isCompleted)
                                            reload()
                                        }
                                    },
                                    onAssign: {
                                        assigningSlot = entry.slot
                                    },
                                    onClear: {
                                        try? container.mealPlan.clearMeal(entry: entry)
                                        reload()
                                    },
                                    onOpenRecipe: {
                                        if let id = entry.recipeId,
                                           let recipe = allRecipes.first(where: { $0.id == id }) {
                                            selectedRecipeDetail = recipe.makeSnapshot()
                                        }
                                    }
                                )
                            }
                        }
                    }
                    .padding(.horizontal, AppSpacing.screenHorizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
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
            .sheet(isPresented: $showGoalSheet, onDismiss: reload) {
                NutritionGoalSheet()
            }
            .sheet(item: $assigningSlot, onDismiss: reload) { slot in
                AssignMealSheet(
                    dateKey: dateKey,
                    slot: slot,
                    recipes: allRecipes,
                    suggestedKcal: slotBudgets.first(where: { $0.slot == slot })?.allocatedBudget.kcal ?? 450
                )
            }
            .navigationDestination(item: $selectedRecipeDetail) { snapshot in
                RecipeDetailView(initialRecipe: snapshot)
            }
            .onAppear(perform: reload)
            .onChange(of: selectedDate) { _, _ in
                reload()
            }
            .onChange(of: container.dataRevision) { _, _ in
                reload()
            }
        }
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
        let currentlySkipped = Set(entries.filter(\.isSkipped).map(\.slot))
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
                            for slot in MealSlot.allCases {
                                try? container.mealPlan.setSkipped(
                                    dateKey: dateKey,
                                    slot: slot,
                                    isSkipped: suggested.contains(slot)
                                )
                            }
                            reload()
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

private struct MealSlotCard: View {
    let entry: MealPlanEntry
    let budget: MealSlotBudget?
    let onToggleSkip: () -> Void
    let onToggleComplete: () -> Void
    let onAssign: () -> Void
    let onClear: () -> Void
    let onOpenRecipe: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: entry.slot.iconName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(entry.isSkipped ? Color.secondary : Color.appAccent)
                    .frame(width: 24)

                Text(entry.slot.title)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(entry.isSkipped ? .secondary : .primary)

                if entry.isSkipped {
                    Text("已跳过")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.appSurfaceSecondary, in: Capsule())
                } else if let allocated = budget?.allocatedBudget, !entry.isCompleted {
                    Text("建议 \(Int(allocated.kcal.rounded())) kcal")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(Color.appAccent)
                }

                Spacer()

                Button(entry.isSkipped ? "恢复此餐" : "跳过此餐") {
                    onToggleSkip()
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(entry.isSkipped ? Color.appAccent : Color.secondary)
                .buttonStyle(.plain)
            }

            if !entry.isSkipped {
                if entry.hasAssignedMeal {
                    HStack(spacing: 10) {
                        Button(action: onToggleComplete) {
                            Image(systemName: entry.isCompleted ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(entry.isCompleted ? Color.statusFresh : Color.secondary)
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.customTitle ?? "已安排食谱")
                                .font(.body.weight(.medium))
                                .strikethrough(entry.isCompleted, color: .secondary)
                            Text("\(Int(entry.kcal.rounded())) kcal · 蛋 \(Int(entry.proteinG.rounded()))g · 碳 \(Int(entry.carbsG.rounded()))g · 脂 \(Int(entry.fatG.rounded()))g")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .onTapGesture {
                            if entry.recipeId != nil {
                                onOpenRecipe()
                            }
                        }

                        Spacer()

                        Menu {
                            if entry.recipeId != nil {
                                Button("查看食谱详情", action: onOpenRecipe)
                            }
                            Button("更换餐食", action: onAssign)
                            Button("清空此餐", role: .destructive, action: onClear)
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundStyle(.secondary)
                                .frame(width: 32, height: 32)
                        }
                    }
                    .padding(10)
                    .appConcentricTile(minimumRadius: 12)
                } else {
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
                        Button {
                            onAssign()
                        } label: {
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
            }
        }
        .opacity(entry.isSkipped ? 0.68 : 1.0)
        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
    }
}

private struct AssignMealSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let dateKey: String
    let slot: MealSlot
    let recipes: [Recipe]
    let suggestedKcal: Double

    @State private var mode: Int = 0
    @State private var searchText: String = ""
    @State private var servings: Double = 1.0

    @State private var customTitle: String = ""
    @State private var customKcal: String = ""
    @State private var customProtein: String = ""
    @State private var customCarbs: String = ""
    @State private var customFat: String = ""
    @State private var markCompleted: Bool = false

    private var filteredRecipes: [Recipe] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = trimmed.isEmpty ? recipes : recipes.filter {
            $0.title.lowercased().contains(trimmed) || $0.summary.lowercased().contains(trimmed)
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
                    List {
                        Section {
                            Stepper(value: $servings, in: 0.5...4.0, step: 0.5) {
                                Text("食用份数：\(servings.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(servings)) : String(format: "%.1f", servings)) 份")
                                    .monospacedDigit()
                            }
                            Toggle("直接标记已食用", isOn: $markCompleted)
                                .tint(Color.appAccent)
                        }

                        Section("按热量接近度排序 · 本餐建议 \(Int(suggestedKcal.rounded())) kcal") {
                            ForEach(filteredRecipes, id: \.id) { recipe in
                                Button {
                                    try? container.mealPlan.assignRecipe(
                                        dateKey: dateKey,
                                        slot: slot,
                                        recipe: recipe.makeSnapshot(),
                                        servings: servings,
                                        markCompleted: markCompleted,
                                        deducted: false
                                    )
                                    container.notifyDataChanged()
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
                    .searchable(text: $searchText, prompt: "筛选食谱名称")
                } else {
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
            }
            .navigationTitle("安排\(slot.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                if mode == 1 {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            let nutrition = NutritionSnapshot(
                                kcal: Double(customKcal) ?? 0,
                                proteinG: Double(customProtein) ?? 0,
                                carbsG: Double(customCarbs) ?? 0,
                                fatG: Double(customFat) ?? 0
                            )
                            try? container.mealPlan.assignCustomMeal(
                                dateKey: dateKey,
                                slot: slot,
                                title: customTitle,
                                nutrition: nutrition,
                                markCompleted: markCompleted
                            )
                            container.notifyDataChanged()
                            dismiss()
                        }
                        .fontWeight(.semibold)
                        .disabled(customTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }
}

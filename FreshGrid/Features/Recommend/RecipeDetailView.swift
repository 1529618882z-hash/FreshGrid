import SwiftUI

struct RecipeDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let initialRecipe: RecipeSnapshot
    @State private var recipe: RecipeSnapshot
    @State private var servings: Int
    @State private var inventorySnapshots: [InventoryItemSnapshot] = []
    @State private var showDeductionSheet = false
    @State private var showEditSheet = false
    @State private var showAddToPlanDialog = false
    @State private var bannerNote: String? = nil

    // Simple step countdown timer
    @State private var activeTimerStepIndex: Int? = nil
    @State private var timerRemainingSeconds: Int = 0
    @State private var timerTask: Task<Void, Never>? = nil

    init(initialRecipe: RecipeSnapshot, initialServings: Int = 1) {
        self.initialRecipe = initialRecipe
        _recipe = State(initialValue: initialRecipe)
        _servings = State(initialValue: max(1, initialServings))
    }

    private var scaleFactor: Double {
        Double(servings) / Double(max(1, recipe.baseServings))
    }

    private var totalNutrition: NutritionSnapshot {
        recipe.perServingNutrition.scaled(by: Double(servings))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                summaryCard

                if let bannerNote {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.statusFresh)
                        Text(bannerNote)
                            .font(.footnote.weight(.medium))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .appContentCard(cornerRadius: AppRadius.compactCard, padding: 12)
                }

                nutritionAndServingsCard
                ingredientsCard
                stepsCard
            }
            .padding(AppSpacing.screenHorizontal)
            .padding(.bottom, 92)
        }
        .background(Color.appCanvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                Button {
                    showAddToPlanDialog = true
                } label: {
                    Label("记入今日", systemImage: "calendar.badge.plus")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.glass)

                Button {
                    showDeductionSheet = true
                } label: {
                    Label("我做好了", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.glassProminent)
                .tint(Color.appAccent)
            }
            .padding(.horizontal, AppSpacing.screenHorizontal)
            .padding(.vertical, 10)
        }
        .navigationTitle(recipe.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("编辑") {
                    showEditSheet = true
                }
                Button {
                    toggleFavorite()
                } label: {
                    Image(systemName: recipe.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(recipe.isFavorite ? Color.appAccent : Color.primary)
                }
                .accessibilityLabel(recipe.isFavorite ? "取消收藏" : "收藏食谱")
            }
        }
        .sheet(isPresented: $showEditSheet) {
            RecipeEditorSheet(
                seed: RecipeEditorSeed(recipe: recipe, isEditingExisting: true),
                onSaved: { updated in
                    recipe = updated
                    bannerNote = "菜谱已更新。"
                },
                onDeleted: {
                    dismiss()
                }
            )
        }
        .confirmationDialog("添加到今日哪一餐", isPresented: $showAddToPlanDialog, titleVisibility: .visible) {
            ForEach(MealSlot.allCases) { slot in
                Button(slot.title) {
                    assignToToday(slot: slot, completed: false)
                }
            }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: $showDeductionSheet, onDismiss: reloadState) {
            DeductionConfirmSheet(
                recipe: recipe,
                servings: servings,
                inventory: inventorySnapshots
            ) { loggedSlot in
                if let slot = loggedSlot {
                    bannerNote = "已更新库存，并同步记入今日\(slot.title)。"
                } else {
                    bannerNote = "已完成烹饪记录与库存扣减。"
                }
                reloadState()
            }
        }
        .onAppear(perform: reloadState)
        .onDisappear {
            timerTask?.cancel()
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(recipe.title)
                .font(.title2.weight(.bold))

            if !recipe.summary.isEmpty {
                Text(recipe.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let reason = recipe.matchReason, !reason.isEmpty {
                Text(reason)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.appAccent)
            }

            FlowChipsLayout(spacing: 6) {
                metaTag(recipe.source.title, icon: recipe.source == .aiGenerated ? "sparkles" : "book.closed")
                metaTag("\(recipe.prepMinutes) 分钟", icon: "timer")
                ForEach(recipe.requiredCookwareCodes, id: \.self) { code in
                    metaTag(
                        SeedDataBootstrap.cookwareDisplayName(for: code),
                        icon: SeedDataBootstrap.cookwareIconName(for: code)
                    )
                }
                ForEach(recipe.flavorTags, id: \.self) { tag in
                    metaTag(tag, icon: nil)
                }
                ForEach(recipe.goalTags, id: \.self) { tag in
                    metaTag(tag, icon: nil)
                }
                if recipe.includesInstantFood {
                    metaTag("速食混搭", icon: "takeoutbag.and.cup.and.straw")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 16)
    }

    private var nutritionAndServingsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("营养与份量")
                    .font(.headline.weight(.semibold))
                Spacer()
                Stepper(value: $servings, in: 1...6) {
                    Text("\(servings) 人份")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                .fixedSize()
            }

            HStack(spacing: 8) {
                MacroMetricChip(title: "总热量", value: totalNutrition.kcal, unit: "kcal")
                MacroMetricChip(title: "蛋白质", value: totalNutrition.proteinG, unit: "g")
                MacroMetricChip(title: "碳水", value: totalNutrition.carbsG, unit: "g")
                MacroMetricChip(title: "脂肪", value: totalNutrition.fatG, unit: "g")
            }

            if servings > 1 {
                Text("单人份约 \(Int(recipe.perServingNutrition.kcal.rounded())) kcal · 蛋白 \(Int(recipe.perServingNutrition.proteinG.rounded()))g")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
    }

    private var ingredientsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("量化食材清单")
                .font(.headline.weight(.semibold))

            ForEach(recipe.ingredients) { ingredient in
                let matchState = RecipeMatcher.ingredientMatchState(ingredient: ingredient, inventory: inventorySnapshots)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(ingredient.name)
                                .font(.body.weight(.medium))
                            if ingredient.isOptional {
                                Text("可选")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            if ingredient.isPantrySeasoning {
                                Text("调味")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if ingredient.estimatedKcal > 0 {
                            Text("约 \(Int((ingredient.estimatedKcal * scaleFactor).rounded())) kcal")
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    Text(ingredient.formattedAmount(scale: scaleFactor))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()

                    stockBadge(matchState)
                }
                .padding(.vertical, 7)
                .padding(.horizontal, 10)
                .appConcentricTile(minimumRadius: 10)
            }
        }
        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
    }

    private var stepsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("烹饪步骤")
                .font(.headline.weight(.semibold))

            ForEach(recipe.steps.sorted(by: { $0.index < $1.index })) { step in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(step.index)")
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Color.appAccent, in: Circle())
                        Text(step.instruction)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let seconds = step.timerSeconds, seconds > 0 {
                        let isActive = activeTimerStepIndex == step.index
                        Button {
                            if isActive {
                                stopStepTimer()
                            } else {
                                startStepTimer(stepIndex: step.index, seconds: seconds)
                            }
                        } label: {
                            Label(
                                isActive ? "计时中 \(formatTimer(timerRemainingSeconds))" : "开始计时 \(formatTimer(seconds))",
                                systemImage: isActive ? "stop.circle.fill" : "timer"
                            )
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(isActive ? Color.white : Color.appAccent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(isActive ? Color.appAccent : Color.appAccentSoft, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, 32)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .appConcentricTile(minimumRadius: 12)
            }
        }
        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
    }

    private func stockBadge(_ state: IngredientStockMatchState) -> some View {
        let color: Color
        switch state {
        case .abundant: color = .statusFresh
        case .expiringSoon: color = .statusSoon
        case .lowStock: color = .statusSoon
        case .missing: color = .secondary
        }
        return Text(state.label)
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }

    private func metaTag(_ text: String, icon: String?) -> some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon).font(.caption2)
            }
            Text(text).font(.caption.weight(.medium))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Color.appSurfaceSecondary, in: Capsule())
    }

    private func toggleFavorite() {
        if (try? container.recipe.fetchRecipe(id: recipe.id)) != nil {
            try? container.recipe.toggleFavorite(id: recipe.id)
            recipe.isFavorite.toggle()
        } else {
            _ = try? container.recipe.saveGeneratedRecipe(recipe, favorite: true)
            recipe.isFavorite = true
        }
        container.notifyDataChanged()
    }

    private func assignToToday(slot: MealSlot, completed: Bool) {
        if (try? container.recipe.fetchRecipe(id: recipe.id)) == nil {
            _ = try? container.recipe.saveGeneratedRecipe(recipe, favorite: recipe.isFavorite)
        }
        let key = DateKeyFormatter.key(for: Date())
        try? container.mealPlan.assignRecipe(
            dateKey: key,
            slot: slot,
            recipe: recipe,
            servings: Double(servings),
            markCompleted: completed,
            deducted: false
        )
        container.notifyDataChanged()
        bannerNote = "已加入今日\(slot.title)计划。"
    }

    private func reloadState() {
        let items = (try? container.inventory.fetchActiveItems()) ?? []
        inventorySnapshots = items.map { $0.makeSnapshot() }
        if let saved = try? container.recipe.fetchRecipe(id: recipe.id) {
            recipe.isFavorite = saved.isFavorite
            recipe.cookedCount = saved.cookedCount
        }
    }

    private func startStepTimer(stepIndex: Int, seconds: Int) {
        timerTask?.cancel()
        activeTimerStepIndex = stepIndex
        timerRemainingSeconds = seconds
        timerTask = Task { @MainActor in
            while timerRemainingSeconds > 0 && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { break }
                timerRemainingSeconds = max(0, timerRemainingSeconds - 1)
            }
            if !Task.isCancelled && timerRemainingSeconds == 0 {
                activeTimerStepIndex = nil
                bannerNote = "第 \(stepIndex) 步计时结束。"
            }
        }
    }

    private func stopStepTimer() {
        timerTask?.cancel()
        timerTask = nil
        activeTimerStepIndex = nil
        timerRemainingSeconds = 0
    }

    private func formatTimer(_ totalSeconds: Int) -> String {
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        if secs == 0 {
            return "\(mins) 分"
        }
        return String(format: "%d:%02d", mins, secs)
    }
}

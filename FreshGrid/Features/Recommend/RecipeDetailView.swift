import SwiftUI
import UIKit

struct RecipeDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let initialRecipe: RecipeSnapshot
    let initialPlanContext: MealPlanSourceContext?
    @State private var recipe: RecipeSnapshot
    @State private var servings: Int
    @State private var exactPlanServings: Double? = nil
    @State private var livePlanContext: MealPlanSourceContext? = nil
    @State private var inventorySnapshots: [InventoryItemSnapshot] = []
    @State private var showDeductionSheet = false
    @State private var showEditSheet = false
    @State private var editDraftRecipe: RecipeSnapshot? = nil
    @State private var isOptimizingWithAI = false
    @State private var aiOptimizeError: String? = nil
    @State private var showAddToPlanDialog = false
    @State private var bannerNote: String? = nil

    // Simple step countdown timer
    @State private var activeTimerStepIndex: Int? = nil
    @State private var timerRemainingSeconds: Int = 0
    @State private var timerTask: Task<Void, Never>? = nil

    init(
        initialRecipe: RecipeSnapshot,
        initialServings: Int = 1,
        planContext: MealPlanSourceContext? = nil
    ) {
        self.initialRecipe = initialRecipe
        self.initialPlanContext = planContext
        _recipe = State(initialValue: initialRecipe)
        let resolvedServings = planContext.map { max(1, Int($0.servings.rounded())) } ?? max(1, initialServings)
        _servings = State(initialValue: resolvedServings)
        _exactPlanServings = State(initialValue: planContext?.servings)
        _livePlanContext = State(initialValue: planContext)
    }

    private var activeCookingServings: Double {
        if let exact = exactPlanServings, max(1, Int(exact.rounded())) == servings {
            return exact
        }
        return Double(servings)
    }

    private var isAlreadyDeductedInPlan: Bool {
        livePlanContext?.isCompleted == true && livePlanContext?.inventoryDeducted == true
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
                if let standards = recipe.qualityStandards, !standards.isEmpty {
                    qualityStandardsCard(standards)
                }
            }
            .padding(AppSpacing.screenHorizontal)
            .padding(.bottom, 92)
        }
        .background(Color.appCanvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            bottomActionBar
        }
        .navigationTitle(recipe.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if container.currentAIConfiguration().isConfigured {
                    Button {
                        Task { await runAIOptimize() }
                    } label: {
                        if isOptimizingWithAI {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "sparkles")
                        }
                    }
                    .disabled(isOptimizingWithAI)
                    .accessibilityLabel("AI 优化 SOP 分组与热量")
                }

                Button {
                    UIPasteboard.general.string = LocalRecipeTextParser.formatAsSOP(recipe, servings: servings)
                    bannerNote = "已按当前 \(servings) 份复制标准 SOP 文本。"
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .accessibilityLabel("复制 SOP 文本")

                Button("编辑") {
                    editDraftRecipe = recipe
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
        .sheet(isPresented: $showEditSheet, onDismiss: { editDraftRecipe = nil }) {
            RecipeEditorSheet(
                seed: RecipeEditorSeed(recipe: editDraftRecipe ?? recipe, isEditingExisting: true),
                onSaved: { updated in
                    recipe = updated
                    editDraftRecipe = nil
                    bannerNote = "菜谱已更新。"
                },
                onDeleted: {
                    dismiss()
                }
            )
        }
        .alert("AI 优化失败", isPresented: Binding(
            get: { aiOptimizeError != nil },
            set: { if !$0 { aiOptimizeError = nil } }
        )) {
            Button("确定", role: .cancel) { aiOptimizeError = nil }
        } message: {
            Text(aiOptimizeError ?? "")
        }
        .sheet(isPresented: $showDeductionSheet, onDismiss: reloadState) {
            DeductionConfirmSheet(
                recipe: recipe,
                cookingServings: activeCookingServings,
                targetDateKey: livePlanContext?.dateKey ?? DateKeyFormatter.key(for: Date()),
                planContext: livePlanContext
            ) { outcome in
                bannerNote = outcome.summaryText
                if let entryId = outcome.entryId,
                   let updated = try? container.mealPlan.fetchEntry(id: entryId) {
                    livePlanContext = updated.makeSourceContext()
                    exactPlanServings = updated.servings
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

            RecipeShareButton(recipe: recipe, servings: servings)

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
        let groups = LocalRecipeTextParser.groupedIngredients(recipe.ingredients)
        return VStack(alignment: .leading, spacing: 12) {
            Text("量化食材清单")
                .font(.headline.weight(.semibold))

            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                VStack(alignment: .leading, spacing: 6) {
                    if groups.count > 1 || group.title != "主料" {
                        Text(group.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.appAccent)
                            .padding(.top, 2)
                    }

                    ForEach(group.items) { ingredient in
                        let matchState = RecipeMatcher.ingredientMatchState(ingredient: ingredient, inventory: inventorySnapshots)
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(ingredient.name)
                                        .font(.body.weight(.medium))
                                    if ingredient.isOptional {
                                        Text("可选")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                HStack(spacing: 6) {
                                    if let note = ingredient.note, !note.isEmpty {
                                        Text(note)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    if ingredient.estimatedKcal > 0 {
                                        Text("约 \(Int((ingredient.estimatedKcal * scaleFactor).rounded())) kcal")
                                            .font(.caption2)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }

                            Spacer(minLength: 4)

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
            }
        }
        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
    }

    private var stepsCard: some View {
        let phases = LocalRecipeTextParser.groupedSteps(recipe.steps)
        return VStack(alignment: .leading, spacing: 12) {
            Text("烹饪步骤")
                .font(.headline.weight(.semibold))

            ForEach(Array(phases.enumerated()), id: \.offset) { _, phase in
                VStack(alignment: .leading, spacing: 8) {
                    if phases.count > 1 || phase.title != "烹饪步骤" {
                        Text(phase.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.appAccent)
                            .padding(.top, 2)
                    }

                    ForEach(phase.items) { step in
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
            }
        }
        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
    }

    private func qualityStandardsCard(_ standards: RecipeQualityStandards) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("成品标准")
                .font(.headline.weight(.semibold))

            VStack(spacing: 8) {
                if !standards.color.isEmpty { qualityRow("色泽", text: standards.color) }
                if !standards.texture.isEmpty { qualityRow("口感", text: standards.texture) }
                if !standards.taste.isEmpty { qualityRow("味道", text: standards.taste) }
                if !standards.state.isEmpty { qualityRow("状态", text: standards.state) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
    }

    private func qualityRow(_ label: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.appAccent)
                .frame(width: 34, alignment: .leading)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .appConcentricTile(minimumRadius: 10)
    }

    private func stockBadge(_ state: IngredientStockMatchState) -> some View {
        let color: Color
        switch state {
        case .abundant: color = .statusFresh
        case .subtypeMatch(_, let days):
            color = (days != nil && days! <= 3) ? .statusSoon : .statusFresh
        case .expiringSoon: color = .statusSoon
        case .substitute(_, let days):
            color = (days != nil && days! <= 3) ? .statusSoon : .appAccent
        case .lowStock: color = .statusSoon
        case .alwaysAvailable: color = .secondary
        case .missing: color = .secondary
        }
        return Text(state.label)
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(state == .alwaysAvailable ? 0.08 : 0.14), in: Capsule())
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

    private func runAIOptimize() async {
        isOptimizingWithAI = true
        aiOptimizeError = nil
        defer { isOptimizingWithAI = false }
        do {
            let optimized = try await container.aiService.optimizeRecipeSOP(recipe)
            editDraftRecipe = optimized
            showEditSheet = true
        } catch {
            aiOptimizeError = error.localizedDescription
        }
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

    private var bottomActionBar: some View {
        HStack(spacing: 10) {
            Button {
                showAddToPlanDialog = true
            } label: {
                Label(livePlanContext == nil ? "排入计划" : "另排一餐", systemImage: "calendar.badge.plus")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 46)
            }
            .buttonStyle(.glass)
            .confirmationDialog("排入今日哪一餐（仅待吃，不扣库存）", isPresented: $showAddToPlanDialog, titleVisibility: .visible) {
                ForEach(MealSlot.allCases) { slot in
                    Button(slot.title) {
                        assignToToday(slot: slot)
                    }
                }
                Button("取消", role: .cancel) {}
            }

            Button {
                showDeductionSheet = true
            } label: {
                Label(
                    isAlreadyDeductedInPlan ? "调整库存扣减" : "做好并记入",
                    systemImage: isAlreadyDeductedInPlan ? "slider.horizontal.3" : "checkmark.circle.fill"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 46)
            }
            .buttonStyle(.glassProminent)
            .tint(Color.appAccent)
        }
        .padding(.horizontal, AppSpacing.screenHorizontal)
        .padding(.vertical, 10)
    }

    private func assignToToday(slot: MealSlot) {
        let key = DateKeyFormatter.key(for: Date())
        if let outcome = container.assignRecipeToPlan(
            dateKey: key,
            slot: slot,
            targetEntryId: nil,
            recipe: recipe,
            servings: Double(servings),
            markCompleted: false,
            deductInventory: false
        ) {
            bannerNote = "\(outcome.summaryText)（勾选已食用时自动扣库存）"
            if livePlanContext == nil,
               let entryId = outcome.entryId,
               let saved = try? container.mealPlan.fetchEntry(id: entryId) {
                livePlanContext = saved.makeSourceContext()
                exactPlanServings = saved.servings
            }
        }
    }

    private func reloadState() {
        let items = (try? container.inventory.fetchActiveItems()) ?? []
        inventorySnapshots = items.map { $0.makeSnapshot() }
        if let saved = try? container.recipe.fetchRecipe(id: recipe.id) {
            recipe.isFavorite = saved.isFavorite
            recipe.cookedCount = saved.cookedCount
        }
        if let ctxId = livePlanContext?.entryId {
            if let entry = try? container.mealPlan.fetchEntry(id: ctxId),
               entry.recipeId == recipe.id {
                livePlanContext = entry.makeSourceContext()
            } else {
                livePlanContext = nil
            }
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

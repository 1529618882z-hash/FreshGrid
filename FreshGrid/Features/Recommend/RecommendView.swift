import SwiftUI

struct RecommendView: View {
    @Environment(AppContainer.self) private var container

    @State private var filter = RecommendationFilter()
    @State private var showDecisionSheet = false
    @State private var randomOnlyMode = false
    @State private var showFavoritesOnly = false

    @State private var inventorySnapshots: [InventoryItemSnapshot] = []
    @State private var allCookware: [CookwareItem] = []
    @State private var localResults: [RecipeMatchResult] = []
    @State private var aiResults: [RecipeMatchResult] = []
    @State private var isGeneratingAI = false
    @State private var aiErrorMessage: String? = nil

    @State private var selectedRecipe: RecipeSnapshot? = nil

    private var hasAIConfig: Bool {
        container.currentAIConfiguration().isConfigured
    }

    private var ownedCookwareCodes: Set<String> {
        Set(allCookware.filter(\.isOwned).map { $0.code.isEmpty ? $0.name : $0.code })
    }

    private var ownedCookwareNames: [String] {
        allCookware.filter(\.isOwned).map(\.name)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.appCanvas.ignoresSafeArea()

                ScrollView {
                    LazyVStack(spacing: AppSpacing.sectionGap) {
                        decisionHeroCard
                        modeStatusBar

                        if let aiErrorMessage {
                            Text(aiErrorMessage)
                                .font(.footnote)
                                .foregroundStyle(Color.statusUrgent)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .appContentCard(cornerRadius: AppRadius.compactCard, padding: 12)
                        }

                        if !aiResults.isEmpty && !showFavoritesOnly {
                            recipeSection(title: "AI 实时推荐", badge: "本次生成", list: aiResults)
                        }

                        if displayedLocalResults.isEmpty {
                            AppEmptyPlaceholder(
                                icon: "fork.knife.circle",
                                title: showFavoritesOnly ? "暂无收藏食谱" : "当前筛选无匹配食谱",
                                subtitle: showFavoritesOnly
                                    ? "在食谱详情页轻点星标即可收藏，AI 生成的食谱也可一键保存。"
                                    : "尝试放宽耗时、口味或厨具筛选，或直接用 AI 根据当前条件即时生成。",
                                actionTitle: "重置筛选条件"
                            ) {
                                showFavoritesOnly = false
                                randomOnlyMode = false
                                filter = RecommendationFilter(servings: defaultServings())
                                refreshLocalMatches()
                            }
                            .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 16)
                        } else {
                            recipeSection(
                                title: showFavoritesOnly ? "我的收藏" : (randomOnlyMode ? "免库存随机灵感" : "精选食谱匹配"),
                                badge: "\(displayedLocalResults.count) 道",
                                list: displayedLocalResults
                            )
                        }
                    }
                    .padding(.horizontal, AppSpacing.screenHorizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("推荐")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        withAnimation(.snappy(duration: 0.25)) {
                            randomOnlyMode.toggle()
                            filter.strategy = randomOnlyMode ? .randomNoInventory : .expiringFirst
                            refreshLocalMatches()
                        }
                    } label: {
                        Label(
                            randomOnlyMode ? "免库存" : "按库存",
                            systemImage: randomOnlyMode ? "shuffle" : "refrigerator"
                        )
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            showFavoritesOnly.toggle()
                        }
                    } label: {
                        Image(systemName: showFavoritesOnly ? "star.fill" : "star")
                            .foregroundStyle(showFavoritesOnly ? Color.appAccent : Color.primary)
                    }
                    .accessibilityLabel("仅看收藏")
                }
            }
            .sheet(isPresented: $showDecisionSheet) {
                QuickDecisionSheet(
                    filter: $filter,
                    cookware: allCookware,
                    hasAIConfig: hasAIConfig,
                    onApplyLocal: {
                        randomOnlyMode = filter.strategy == .randomNoInventory
                        showFavoritesOnly = false
                        refreshLocalMatches()
                    },
                    onGenerateAI: {
                        randomOnlyMode = filter.strategy == .randomNoInventory
                        showFavoritesOnly = false
                        Task { await generateWithAI() }
                    }
                )
            }
            .navigationDestination(item: $selectedRecipe) { recipe in
                RecipeDetailView(initialRecipe: recipe, initialServings: filter.servings)
            }
            .onAppear {
                loadInitialContext()
                consumePendingIntentIfNeeded()
            }
            .onChange(of: container.dataRevision) { _, _ in
                loadInitialContext()
            }
            .onChange(of: container.pendingRandomRecommendTrigger) { _, _ in
                consumePendingIntentIfNeeded()
            }
        }
    }

    private var displayedLocalResults: [RecipeMatchResult] {
        if showFavoritesOnly {
            return localResults.filter { $0.recipe.isFavorite }
        }
        return localResults
    }

    private var decisionHeroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("不知道吃什么")
                        .font(.title3.weight(.bold))
                    Text(heroSubtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    filter.strategy = .randomNoInventory
                    randomOnlyMode = true
                    refreshLocalMatches()
                } label: {
                    Image(systemName: "dice")
                        .font(.title3)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("换一批随机推荐")
            }

            HStack(spacing: 8) {
                activeFilterTag("\(filter.servings) 人食")
                if filter.flavor != .any { activeFilterTag(filter.flavor.rawValue) }
                if let goal = filter.goal { activeFilterTag(goal.title) }
                if filter.mealStyle != .any { activeFilterTag(filter.mealStyle.rawValue) }
                if filter.maxPrepMinutes != .unlimited { activeFilterTag(filter.maxPrepMinutes.title) }
            }

            HStack(spacing: 10) {
                Button {
                    showDecisionSheet = true
                } label: {
                    Label("打开选餐条件", systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 42)
                }
                .buttonStyle(.glassProminent)
                .tint(Color.appAccent)

                if hasAIConfig {
                    Button {
                        Task { await generateWithAI() }
                    } label: {
                        if isGeneratingAI {
                            ProgressView().controlSize(.small)
                                .frame(width: 88, height: 42)
                        } else {
                            Label("AI 生成", systemImage: "sparkles")
                                .font(.subheadline.weight(.medium))
                                .frame(minWidth: 88, minHeight: 42)
                        }
                    }
                    .buttonStyle(.glass)
                    .disabled(isGeneratingAI)
                }
            }
        }
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 16)
    }

    private var modeStatusBar: some View {
        HStack(spacing: 8) {
            Image(systemName: hasAIConfig ? "sparkles" : "internaldrive")
                .font(.caption)
                .foregroundStyle(Color.appAccent)
            Text(hasAIConfig ? "已连接 AI 模型，支持实时生成与本地种子库双模式" : "当前为本地推荐模式，配置 AI Key 后可按冰箱实时生成")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 4)
    }

    private func recipeSection(title: String, badge: String, list: [RecipeMatchResult]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.headline.weight(.semibold))
                Spacer()
                Text(badge)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 2)

            ForEach(list) { result in
                RecipeMatchCard(result: result, servings: filter.servings) {
                    selectedRecipe = result.recipe
                }
            }
        }
    }

    private func activeFilterTag(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(Color.appAccent)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.appAccentSoft, in: Capsule())
    }

    private var heroSubtitle: String {
        let expiringCount = inventorySnapshots.filter { $0.urgency == .urgent || $0.urgency == .soon }.count
        if randomOnlyMode {
            return "当前已切换免库存随机灵感，直接按口味与厨具探索"
        }
        if expiringCount > 0 {
            return "冰箱有 \(expiringCount) 项临期食材待优先消耗，已关联 \(ownedCookwareNames.count) 件厨具"
        }
        if inventorySnapshots.isEmpty {
            return "尚未录入库存，可先浏览内置一人食与电饭煲食谱或切换随机灵感"
        }
        return "已同步 \(inventorySnapshots.count) 项在库食材与 \(ownedCookwareNames.count) 件已拥有厨具"
    }

    private func defaultServings() -> Int {
        (try? container.settings.fetchOrCreateSettings().defaultServings) ?? 1
    }

    private func loadInitialContext() {
        let items = (try? container.inventory.fetchActiveItems()) ?? []
        inventorySnapshots = items.map { $0.makeSnapshot() }
        allCookware = (try? container.cookware.fetchAll()) ?? []
        if filter.servings < 1 {
            filter.servings = defaultServings()
        }
        refreshLocalMatches()
    }

    private func refreshLocalMatches() {
        let savedRecipes = (try? container.recipe.fetchAll()) ?? []
        let snapshots = savedRecipes.map { $0.makeSnapshot() }
        localResults = RecipeMatcher.match(
            recipes: snapshots,
            inventory: inventorySnapshots,
            ownedCookwareCodes: ownedCookwareCodes,
            filter: filter
        )
    }

    private func generateWithAI() async {
        isGeneratingAI = true
        aiErrorMessage = nil
        defer { isGeneratingAI = false }
        do {
            let remaining = container.todayRemainingNutritionBudget()
            let generated = try await container.aiService.recommendRecipes(
                inventory: inventorySnapshots,
                ownedCookwareNames: ownedCookwareNames,
                filter: filter,
                remainingDailyBudget: remaining
            )
            let available = inventorySnapshots.filter(\.isAvailableForCooking)
            aiResults = generated.map { RecipeMatcher.evaluate(recipe: $0, availableItems: available) }
        } catch {
            aiErrorMessage = error.localizedDescription
        }
    }

    private func consumePendingIntentIfNeeded() {
        if container.pendingRandomRecommendTrigger {
            container.pendingRandomRecommendTrigger = false
            randomOnlyMode = true
            filter.strategy = .randomNoInventory
            refreshLocalMatches()
        }
    }
}

private struct RecipeMatchCard: View {
    let result: RecipeMatchResult
    let servings: Int
    let action: () -> Void

    var body: some View {
        let recipe = result.recipe
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(recipe.title)
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            if recipe.isFavorite {
                                Image(systemName: "star.fill")
                                    .font(.caption)
                                    .foregroundStyle(Color.appAccent)
                            }
                        }
                        if !recipe.summary.isEmpty {
                            Text(recipe.summary)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }

                    Spacer(minLength: 6)

                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(Int(recipe.perServingNutrition.kcal.rounded()))")
                            .font(.title3.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                        Text("kcal / 份")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if !result.expiringMatchedNames.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "clock.badge.exclamationmark")
                            .font(.caption2)
                        Text("消耗临期：\(result.expiringMatchedNames.joined(separator: "、"))")
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.statusSoon)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.statusSoon.opacity(0.14), in: Capsule())
                }

                Text(result.reasonText)
                    .font(.caption)
                    .foregroundStyle(Color.appAccent)

                HStack(spacing: 10) {
                    Label("\(recipe.prepMinutes) 分钟", systemImage: "timer")
                        .monospacedDigit()

                    if let firstTool = recipe.requiredCookwareCodes.first {
                        Label(
                            SeedDataBootstrap.cookwareDisplayName(for: firstTool),
                            systemImage: SeedDataBootstrap.cookwareIconName(for: firstTool)
                        )
                    }

                    if recipe.includesInstantFood {
                        Text("速食混搭")
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.appSurfaceSecondary, in: Capsule())
                    }

                    Spacer()

                    if recipe.source == .aiGenerated {
                        Text("AI")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.appAccent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.appAccentSoft, in: Capsule())
                    } else if result.mainMatchRatio > 0 {
                        Text("匹配 \(Int((result.mainMatchRatio * 100).rounded()))%")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(result.mainMatchRatio >= 0.7 ? Color.statusFresh : Color.secondary)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
        }
        .buttonStyle(.plain)
    }
}

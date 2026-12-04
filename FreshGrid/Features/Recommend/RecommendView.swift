import SwiftUI

private enum RecipeLibraryCategory: String, CaseIterable, Identifiable {
    case all = "全部"
    case mine = "我的菜谱"
    case favorite = "收藏"
    case riceCooker = "电饭煲"
    case steamer = "电蒸锅"
    case instant = "速食混搭"
    case noCook = "免开火"
    case fatLoss = "减脂"
    case stockMatch = "按库存排序"

    var id: String { rawValue }
}

struct RecommendView: View {
    @Environment(AppContainer.self) private var container

    @State private var selectedCategory: RecipeLibraryCategory = .all
    @State private var filterText: String = ""

    @State private var allRecipes: [RecipeSnapshot] = []
    @State private var inventorySnapshots: [InventoryItemSnapshot] = []
    @State private var allCookware: [CookwareItem] = []

    @State private var showImportSheet = false
    @State private var editorSeed: RecipeEditorSeed? = nil
    @State private var selectedRecipe: RecipeSnapshot? = nil

    // Secondary recommendation/AI sheet (used when user wants random pick or later connects AI)
    @State private var decisionFilter = RecommendationFilter()
    @State private var showDecisionSheet = false
    @State private var aiResults: [RecipeMatchResult] = []
    @State private var isGeneratingAI = false
    @State private var aiErrorMessage: String? = nil

    private var hasAIConfig: Bool {
        container.currentAIConfiguration().isConfigured
    }

    private var ownedCookwareNames: [String] {
        allCookware.filter(\.isOwned).map(\.name)
    }

    private var myRecipesCount: Int {
        allRecipes.filter { $0.source != .seed }.count
    }

    private var displayedResults: [RecipeMatchResult] {
        let available = inventorySnapshots.filter(\.isAvailableForCooking)
        let keyword = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let filtered = allRecipes.filter { rec in
            let matchesCategory: Bool
            switch selectedCategory {
            case .all, .stockMatch:
                matchesCategory = true
            case .mine:
                matchesCategory = rec.source != .seed
            case .favorite:
                matchesCategory = rec.isFavorite
            case .riceCooker:
                matchesCategory = rec.requiredCookwareCodes.contains("rice_cooker")
            case .steamer:
                matchesCategory = rec.requiredCookwareCodes.contains("steamer")
            case .instant:
                matchesCategory = rec.includesInstantFood
            case .noCook:
                matchesCategory = rec.requiredCookwareCodes.contains("no_cook") || rec.requiredCookwareCodes.contains("microwave")
            case .fatLoss:
                matchesCategory = rec.goalTags.contains("减脂")
            }
            guard matchesCategory else { return false }

            if keyword.isEmpty { return true }
            return rec.title.lowercased().contains(keyword)
                || rec.summary.lowercased().contains(keyword)
                || rec.flavorTags.contains(where: { $0.lowercased().contains(keyword) })
                || rec.goalTags.contains(where: { $0.lowercased().contains(keyword) })
                || rec.ingredients.contains(where: { $0.name.lowercased().contains(keyword) })
        }

        let evaluated = filtered.map { RecipeMatcher.evaluate(recipe: $0, availableItems: available) }

        if selectedCategory == .stockMatch {
            return evaluated.sorted { lhs, rhs in
                if lhs.expiringMatchedNames.count != rhs.expiringMatchedNames.count {
                    return lhs.expiringMatchedNames.count > rhs.expiringMatchedNames.count
                }
                if abs(lhs.score - rhs.score) > 0.001 {
                    return lhs.score > rhs.score
                }
                return lhs.recipe.prepMinutes < rhs.recipe.prepMinutes
            }
        }

        // Default library order: user's own recipes first, then favorites, then built-in recipes
        return evaluated.sorted { lhs, rhs in
            let lMine = lhs.recipe.source != .seed
            let rMine = rhs.recipe.source != .seed
            if lMine != rMine { return lMine }
            if lhs.recipe.isFavorite != rhs.recipe.isFavorite { return lhs.recipe.isFavorite }
            return lhs.recipe.prepMinutes < rhs.recipe.prepMinutes
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                Color.appCanvas.ignoresSafeArea()

                ScrollView {
                    LazyVStack(spacing: AppSpacing.sectionGap) {
                        quickImportBar
                        categoryStrip

                        if let aiErrorMessage {
                            Text(aiErrorMessage)
                                .font(.footnote)
                                .foregroundStyle(Color.statusUrgent)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .appContentCard(cornerRadius: AppRadius.compactCard, padding: 12)
                        }

                        if !aiResults.isEmpty {
                            recipeSection(title: "AI 推荐结果", countText: "\(aiResults.count) 道", list: aiResults)
                        }

                        if displayedResults.isEmpty {
                            emptyLibraryView
                        } else {
                            recipeSection(
                                title: sectionHeaderTitle,
                                countText: "\(displayedResults.count) 道",
                                list: displayedResults
                            )
                        }
                    }
                    .padding(.horizontal, AppSpacing.screenHorizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 96)
                }

                floatingAddButton
                    .padding(.trailing, AppSpacing.screenHorizontal)
                    .padding(.bottom, 16)
            }
            .navigationTitle("菜谱")
            .searchable(text: $filterText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "筛选菜名、食材或口味")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        pickRandomRecipe()
                    } label: {
                        Image(systemName: "dice")
                    }
                    .accessibilityLabel("随机抽一道菜")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showDecisionSheet = true
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("按条件筛选与推荐")
                }
            }
            .sheet(isPresented: $showImportSheet) {
                RecipeImportSheet { parsedSnapshot in
                    editorSeed = RecipeEditorSeed(recipe: parsedSnapshot, isEditingExisting: false)
                }
            }
            .sheet(item: $editorSeed, onDismiss: reloadData) { seed in
                RecipeEditorSheet(seed: seed) { saved in
                    selectedCategory = .all
                    reloadData()
                    selectedRecipe = saved
                }
            }
            .sheet(isPresented: $showDecisionSheet) {
                QuickDecisionSheet(
                    filter: $decisionFilter,
                    cookware: allCookware,
                    hasAIConfig: hasAIConfig,
                    onApplyLocal: {
                        selectedCategory = decisionFilter.strategy == .randomNoInventory ? .all : .stockMatch
                        if decisionFilter.strategy == .randomNoInventory {
                            pickRandomRecipe()
                        }
                    },
                    onGenerateAI: {
                        Task { await generateWithAI() }
                    }
                )
            }
            .navigationDestination(item: $selectedRecipe) { recipe in
                RecipeDetailView(initialRecipe: recipe, initialServings: defaultServings())
            }
            .onAppear {
                reloadData()
                consumePendingIntentIfNeeded()
            }
            .onChange(of: container.dataRevision) { _, _ in
                reloadData()
            }
            .onChange(of: container.pendingRandomRecommendTrigger) { _, _ in
                consumePendingIntentIfNeeded()
            }
        }
    }

    private var sectionHeaderTitle: String {
        switch selectedCategory {
        case .all: return "全部菜谱"
        case .mine: return "我的导入与自建"
        default: return selectedCategory.rawValue
        }
    }

    private var quickImportBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("我的统一菜谱库")
                        .font(.headline.weight(.bold))
                    Text("共 \(allRecipes.count) 道 · 自建与导入 \(myRecipesCount) 道")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isGeneratingAI {
                    ProgressView().controlSize(.small)
                }
            }

            HStack(spacing: 8) {
                Button {
                    showImportSheet = true
                } label: {
                    Label("导入转化", systemImage: "doc.text.magnifyingglass")
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.appAccent)

                Button {
                    editorSeed = RecipeEditorSeed(recipe: nil, isEditingExisting: false)
                } label: {
                    Label("手动新建", systemImage: "square.and.pencil")
                        .font(.footnote.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.bordered)

                if hasAIConfig {
                    Button {
                        Task { await generateWithAI() }
                    } label: {
                        Label("AI 推荐", systemImage: "sparkles")
                            .font(.footnote.weight(.medium))
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isGeneratingAI)
                }
            }
        }
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 14)
    }

    private var categoryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RecipeLibraryCategory.allCases) { cat in
                    let label = (cat == .mine && myRecipesCount > 0) ? "\(cat.rawValue) \(myRecipesCount)" : cat.rawValue
                    SelectableCapsuleChip(
                        title: label,
                        isSelected: selectedCategory == cat
                    ) {
                        withAnimation(.snappy(duration: 0.2)) {
                            selectedCategory = cat
                        }
                    }
                }
            }
        }
    }

    private var emptyLibraryView: some View {
        Group {
            if selectedCategory == .mine {
                AppEmptyPlaceholder(
                    icon: "doc.text.badge.plus",
                    title: "还没有导入或自建菜谱",
                    subtitle: "粘贴你写好的菜谱文案，离线即可自动拆解为带用量、热量与步骤计时的统一格式。",
                    actionTitle: "导入第一道菜谱"
                ) {
                    showImportSheet = true
                }
            } else if selectedCategory == .favorite {
                AppEmptyPlaceholder(
                    icon: "star",
                    title: "暂无收藏菜谱",
                    subtitle: "点开任意菜谱，点击右上角星标即可加入收藏。"
                )
            } else {
                AppEmptyPlaceholder(
                    icon: "book.closed",
                    title: "未找到匹配菜谱",
                    subtitle: "清空搜索关键词或直接导入自己的菜谱。",
                    actionTitle: "显示全部菜谱"
                ) {
                    filterText = ""
                    selectedCategory = .all
                }
            }
        }
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 16)
    }

    private func recipeSection(title: String, countText: String, list: [RecipeMatchResult]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.headline.weight(.semibold))
                Spacer()
                Text(countText)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 2)

            ForEach(list) { result in
                RecipeLibraryCard(result: result) {
                    selectedRecipe = result.recipe
                }
            }
        }
    }

    private var floatingAddButton: some View {
        Menu {
            Button {
                showImportSheet = true
            } label: {
                Label("导入菜谱文案自动转化", systemImage: "doc.text.magnifyingglass")
            }
            Button {
                editorSeed = RecipeEditorSeed(recipe: nil, isEditingExisting: false)
            } label: {
                Label("手动新建菜谱", systemImage: "square.and.pencil")
            }
            if hasAIConfig {
                Button {
                    Task { await generateWithAI() }
                } label: {
                    Label("AI 按库存推荐 3 道", systemImage: "sparkles")
                }
            }
        } label: {
            Label("添加菜谱", systemImage: "plus")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 6)
                .frame(height: 36)
        }
        .buttonStyle(.glassProminent)
        .tint(Color.appAccent)
    }

    private func pickRandomRecipe() {
        let pool = displayedResults.isEmpty ? allRecipes : displayedResults.map(\.recipe)
        if let picked = pool.randomElement() {
            selectedRecipe = picked
        }
    }

    private func defaultServings() -> Int {
        (try? container.settings.fetchOrCreateSettings().defaultServings) ?? 1
    }

    private func reloadData() {
        let items = (try? container.inventory.fetchActiveItems()) ?? []
        inventorySnapshots = items.map { $0.makeSnapshot() }
        allCookware = (try? container.cookware.fetchAll()) ?? []
        allRecipes = ((try? container.recipe.fetchAll()) ?? []).map { $0.makeSnapshot() }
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
                filter: decisionFilter,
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
            pickRandomRecipe()
        }
    }
}

private struct RecipeLibraryCard: View {
    let result: RecipeMatchResult
    let action: () -> Void

    var body: some View {
        let recipe = result.recipe
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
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
                        Text("可消耗临期：\(result.expiringMatchedNames.joined(separator: "、"))")
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.statusSoon)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.statusSoon.opacity(0.14), in: Capsule())
                }

                HStack(spacing: 8) {
                    Label("\(recipe.prepMinutes) 分钟", systemImage: "timer")
                        .monospacedDigit()

                    if let firstTool = recipe.requiredCookwareCodes.first {
                        Label(
                            SeedDataBootstrap.cookwareDisplayName(for: firstTool),
                            systemImage: SeedDataBootstrap.cookwareIconName(for: firstTool)
                        )
                    }

                    if recipe.includesInstantFood {
                        Text("速食")
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.appSurfaceSecondary, in: Capsule())
                    }

                    Spacer()

                    if recipe.source != .seed {
                        Text(recipe.source.title)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.appAccent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.appAccentSoft, in: Capsule())
                    } else if result.mainMatchRatio > 0 {
                        Text("库内 \(Int((result.mainMatchRatio * 100).rounded()))%")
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

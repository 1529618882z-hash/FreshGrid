import SwiftUI

private enum RecipeQuickFilter: String, CaseIterable, Identifiable {
    case all = "全部 · 常做优先"
    case riceCooker = "电饭煲"
    case steamer = "电蒸锅"
    case instant = "速食混搭"
    case noCook = "免开火"
    case fatLoss = "减脂"
    case stockMatch = "按库存排序"

    var id: String { rawValue }
}

private enum ActiveRecipeFolder: Hashable {
    case all
    case mine
    case favorite
    case unfiled
    case custom(String)

    var title: String {
        switch self {
        case .all: return "全部菜谱"
        case .mine: return "我的菜谱"
        case .favorite: return "收藏"
        case .unfiled: return "未分类"
        case .custom(let name): return name
        }
    }

    var customName: String? {
        if case .custom(let name) = self { return name }
        return nil
    }
}

struct RecommendView: View {
    @Environment(AppContainer.self) private var container

    @State private var activeFolder: ActiveRecipeFolder = .all
    @State private var selectedFilter: RecipeQuickFilter = .all
    @State private var filterText: String = ""
    @State private var debouncedFilterText: String = ""
    @State private var isFolderGridExpanded: Bool = true

    @State private var allRecipes: [RecipeSnapshot] = []
    @State private var evaluatedAll: [RecipeMatchResult] = []
    @State private var displayedResults: [RecipeMatchResult] = []
    @State private var inventorySnapshots: [InventoryItemSnapshot] = []
    @State private var allCookware: [CookwareItem] = []

    @State private var confirmSeedCleanup = false
    @State private var additionalCounts: [UUID: Int] = [:]
    @State private var myRecipesCount: Int = 0
    @State private var favoriteCount: Int = 0
    @State private var unfiledCount: Int = 0
    @State private var folderCounts: [String: Int] = [:]
    @State private var lastLoadedRevision: Int = -1

    @State private var showImportSheet = false
    @State private var editorSeed: RecipeEditorSeed? = nil
    @State private var missingCheckerSeed: MissingIngredientsSeed? = nil
    @State private var selectedRecipe: RecipeSnapshot? = nil

    // Library rename & folder management
    @State private var showRenameLibraryAlert = false
    @State private var libraryTitleDraft: String = ""

    @State private var showNewFolderAlert = false
    @State private var newFolderDraft: String = ""
    @State private var recipePendingMoveToNewFolder: RecipeSnapshot? = nil

    @State private var folderPendingRename: String? = nil
    @State private var renameFolderDraft: String = ""
    @State private var showActiveFolderDeleteConfirm = false
    @State private var batchAssignTargetFolder: String? = nil

    @State private var bannerMessage: String? = nil

    // Secondary recommendation/AI sheet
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

    private var folderColumns: [GridItem] {
        [
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10)
        ]
    }

    var body: some View {
        NavigationStack {
            attachLifecycle(to: attachDialogs(to: attachSheets(to: rootCanvas)))
        }
    }

    private var rootCanvas: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.appCanvas.ignoresSafeArea()
            mainScrollContent
            floatingAddButton
                .padding(.trailing, AppSpacing.screenHorizontal)
                .padding(.bottom, 16)
        }
        .navigationTitle("菜谱")
        .searchable(text: $filterText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "筛选菜名、食材、文件夹或口味")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    pickRandomRecipe()
                } label: {
                    Image(systemName: "dice")
                }
                .accessibilityLabel("随机抽一道菜")
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    missingCheckerSeed = MissingIngredientsSeed()
                } label: {
                    Image(systemName: "checklist")
                }
                .accessibilityLabel("选菜查缺料")

                Button {
                    showDecisionSheet = true
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
                .accessibilityLabel("按条件筛选与推荐")
            }
        }
    }

    private var mainScrollContent: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                quickImportBar
                foldersSection
                filterStrip
                if allRecipes.count > myRecipesCount {
                    Button(role: .destructive) {
                        confirmSeedCleanup = true
                    } label: {
                        Label("清理 \(allRecipes.count - myRecipesCount) 道内置菜谱", systemImage: "trash")
                            .font(.subheadline.weight(.medium))
                    }
                    .confirmationDialog("清理所有内置菜谱？", isPresented: $confirmSeedCleanup, titleVisibility: .visible) {
                        Button("清理内置菜谱", role: .destructive) { clearSeeds() }
                    } message: {
                        Text("同步后其他设备也会清理。自建、导入和 AI 菜谱会保留。")
                    }
                }

                if let bannerMessage {
                    bannerCard(bannerMessage)
                }

                if let aiErrorMessage {
                    aiErrorBanner(aiErrorMessage)
                }

                aiResultsContent
                libraryHeaderContent
                libraryResultsContent
            }
            .padding(.horizontal, AppSpacing.screenHorizontal)
            .padding(.top, 8)
            .padding(.bottom, 96)
        }
    }

    private func bannerCard(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.footnote)
                .foregroundStyle(Color.statusFresh)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.primary)
            Spacer()
            Button {
                self.bannerMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .appContentCard(cornerRadius: AppRadius.compactCard, padding: 11)
    }

    @ViewBuilder
    private var aiResultsContent: some View {
        if !aiResults.isEmpty {
            sectionHeaderRow(
                title: "AI 推荐结果",
                countText: "\(aiResults.count) 道",
                trailingActionTitle: "清空"
            ) {
                aiResults = []
            }

            ForEach(aiResults) { result in
                makeAIResultCard(for: result)
            }
        }
    }

    @ViewBuilder
    private var libraryHeaderContent: some View {
        if let customFolder = activeFolder.customName {
            activeCustomFolderBar(name: customFolder)
        } else {
            sectionHeaderRow(
                title: sectionHeaderTitle,
                countText: "\(displayedResults.count) 道"
            )
        }
    }

    @ViewBuilder
    private var libraryResultsContent: some View {
        if displayedResults.isEmpty {
            emptyLibraryView
        } else {
            ForEach(displayedResults) { result in
                makeSavedRecipeCard(for: result)
            }
        }
    }

    private func makeAIResultCard(for result: RecipeMatchResult) -> some View {
        let recipe = result.recipe
        let resultId = result.id
        return RecipeLibraryCard(
            result: result,
            isUnsavedAIResult: true,
            showFolderBadge: false,
            folders: container.recipeFolders,
            onOpen: { selectedRecipe = recipe },
            onCheckMissing: {
                missingCheckerSeed = MissingIngredientsSeed(preselectedRecipes: [recipe], startOnResult: true)
            },
            onToggleFavorite: { saveAIResult(recipe, favorite: true) },
            onSaveAI: { saveAIResult(recipe, favorite: false) },
            onEdit: {
                editorSeed = RecipeEditorSeed(
                    recipe: recipe,
                    isEditingExisting: false,
                    defaultFolderName: activeFolder.customName ?? ""
                )
            },
            onMoveToFolder: { folder in
                var copy = recipe
                copy.folderName = folder
                saveAIResult(copy, favorite: false)
            },
            onCreateFolderAndMove: {
                beginCreateFolder(moving: recipe)
            },
            onDelete: {
                aiResults.removeAll { $0.id == resultId }
            }
        )
    }

    private func makeSavedRecipeCard(for result: RecipeMatchResult) -> some View {
        let recipe = result.recipe
        let showBadge = activeFolder.customName == nil && activeFolder != .unfiled
        return RecipeLibraryCard(
            result: result,
            isUnsavedAIResult: false,
            timesCooked: cookCount(recipe),
            showFolderBadge: showBadge,
            folders: container.recipeFolders,
            onOpen: { selectedRecipe = recipe },
            onCheckMissing: {
                missingCheckerSeed = MissingIngredientsSeed(preselectedRecipes: [recipe], startOnResult: true)
            },
            onToggleFavorite: { toggleFavorite(recipe) },
            onSaveAI: nil,
            onEdit: {
                editorSeed = RecipeEditorSeed(recipe: recipe, isEditingExisting: true)
            },
            onMoveToFolder: { folder in
                moveRecipe(recipe, toFolder: folder)
            },
            onCreateFolderAndMove: {
                beginCreateFolder(moving: recipe)
            },
            onDelete: {
                deleteRecipe(recipe)
            }
        )
    }

    private func beginCreateFolder(moving recipe: RecipeSnapshot?) {
        recipePendingMoveToNewFolder = recipe
        newFolderDraft = ""
        showNewFolderAlert = true
    }

    private func attachSheets<Content: View>(to content: Content) -> some View {
        let batchTokenBinding = Binding<FolderSheetToken?>(
            get: { batchAssignTargetFolder.map(FolderSheetToken.init(name:)) },
            set: { if $0 == nil { batchAssignTargetFolder = nil } }
        )
        return content
            .sheet(item: $missingCheckerSeed, onDismiss: { reloadData(force: false) }) { seed in
                let savedIds = Set(allRecipes.map(\.id))
                let extraAI = aiResults.map(\.recipe).filter { !savedIds.contains($0.id) }
                MissingIngredientsSheet(
                    seed: seed,
                    recipes: allRecipes + extraAI,
                    initialInventory: inventorySnapshots
                )
            }
            .sheet(isPresented: $showImportSheet) {
                RecipeImportSheet { parsedSnapshot in
                    var draft = parsedSnapshot
                    if let currentFolder = activeFolder.customName, draft.folderName.isEmpty {
                        draft.folderName = currentFolder
                    }
                    editorSeed = RecipeEditorSeed(
                        recipe: draft,
                        isEditingExisting: false,
                        defaultFolderName: activeFolder.customName ?? ""
                    )
                }
            }
            .sheet(item: $editorSeed, onDismiss: { reloadData(force: false) }) { seed in
                RecipeEditorSheet(seed: seed) { saved in
                    if !saved.folderName.isEmpty {
                        container.addRecipeFolder(saved.folderName)
                    }
                    reloadData(force: true)
                    selectedRecipe = saved
                }
            }
            .sheet(isPresented: $showDecisionSheet) {
                QuickDecisionSheet(
                    filter: $decisionFilter,
                    cookware: allCookware,
                    hasAIConfig: hasAIConfig,
                    onApplyLocal: {
                        selectedFilter = decisionFilter.strategy == .randomNoInventory ? .all : .stockMatch
                        if decisionFilter.strategy == .randomNoInventory {
                            pickRandomRecipe()
                        }
                    },
                    onGenerateAI: {
                        Task { await generateWithAI() }
                    }
                )
            }
            .sheet(item: batchTokenBinding) { token in
                AssignRecipesToFolderSheet(
                    folderName: token.name,
                    recipes: allRecipes
                ) { selectedIds in
                    applyBatchFolderAssignment(folderName: token.name, selectedIds: selectedIds)
                }
            }
    }

    private func attachDialogs<Content: View>(to content: Content) -> some View {
        let renamePresented = Binding<Bool>(
            get: { folderPendingRename != nil },
            set: { if !$0 { folderPendingRename = nil } }
        )
        return content
            .alert("自定义菜谱库名称", isPresented: $showRenameLibraryAlert) {
                TextField("输入名称，如 我的减脂食谱", text: $libraryTitleDraft)
                Button("保存") {
                    container.updateRecipeLibraryTitle(libraryTitleDraft)
                }
                Button("恢复默认") {
                    container.updateRecipeLibraryTitle(RecipeFolderStore.defaultLibraryTitle)
                }
                Button("取消", role: .cancel) {}
            }
            .alert("新建菜谱文件夹", isPresented: $showNewFolderAlert) {
                TextField("如 减脂餐 / 盖浇饭 / 拌面", text: $newFolderDraft)
                Button("创建", action: commitCreateFolder)
                Button("取消", role: .cancel) {
                    recipePendingMoveToNewFolder = nil
                    newFolderDraft = ""
                }
            }
            .alert("重命名文件夹", isPresented: renamePresented) {
                TextField("输入新文件夹名", text: $renameFolderDraft)
                Button("保存", action: commitRenameFolder)
                Button("取消", role: .cancel) { folderPendingRename = nil }
            }
    }

    private func attachLifecycle<Content: View>(to content: Content) -> some View {
        content
            .navigationDestination(item: $selectedRecipe) { recipe in
                RecipeDetailView(initialRecipe: recipe, initialServings: defaultServings())
            }
            .onAppear {
                reloadData(force: lastLoadedRevision == -1)
                consumePendingIntentIfNeeded()
            }
            .onChange(of: container.dataRevision) { _, _ in
                reloadData(force: true)
            }
            .onChange(of: activeFolder) { _, _ in
                recomputeDisplayedResults()
            }
            .onChange(of: selectedFilter) { _, _ in
                recomputeDisplayedResults()
            }
            .task(id: filterText) {
                let trimmed = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed == debouncedFilterText { return }
                if !trimmed.isEmpty {
                    try? await Task.sleep(for: .milliseconds(120))
                    if Task.isCancelled { return }
                }
                debouncedFilterText = trimmed
                recomputeDisplayedResults()
            }
            .onChange(of: container.pendingRandomRecommendTrigger) { _, _ in
                consumePendingIntentIfNeeded()
            }
    }

    private func commitCreateFolder() {
        if let created = container.addRecipeFolder(newFolderDraft) {
            if let pending = recipePendingMoveToNewFolder {
                let isUnsavedAI = aiResults.contains(where: { $0.recipe.id == pending.id })
                    && !allRecipes.contains(where: { $0.id == pending.id })
                if isUnsavedAI {
                    var copy = pending
                    copy.folderName = created
                    saveAIResult(copy, favorite: false)
                } else {
                    moveRecipe(pending, toFolder: created)
                }
            } else {
                activeFolder = .custom(created)
                recomputeDisplayedResults()
                showBanner("已创建文件夹「\(created)」。")
            }
        }
        recipePendingMoveToNewFolder = nil
        newFolderDraft = ""
    }

    private func commitRenameFolder() {
        if let oldName = folderPendingRename,
           let updated = container.renameRecipeFolder(from: oldName, to: renameFolderDraft) {
            if activeFolder == .custom(oldName) {
                activeFolder = .custom(updated)
            }
            reloadData(force: true)
            showBanner("已重命名为「\(updated)」。")
        }
        folderPendingRename = nil
    }

    private func deleteFolder(named target: String) {
        container.deleteRecipeFolder(target)
        if activeFolder == .custom(target) {
            activeFolder = .all
        }
        reloadData(force: true)
        showBanner("已删除文件夹「\(target)」，菜谱已移回未分类。")
    }

    private var sectionHeaderTitle: String {
        let base = activeFolder.title
        if selectedFilter == .all {
            return base
        }
        return "\(base) · \(selectedFilter.rawValue)"
    }

    private var quickImportBar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Button {
                    libraryTitleDraft = container.recipeLibraryTitle
                    showRenameLibraryAlert = true
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(container.recipeLibraryTitle)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Image(systemName: "pencil")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text("共 \(allRecipes.count) 道 · 自建与导入 \(myRecipesCount) 道 · \(container.recipeFolders.count) 个文件夹")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("重命名菜谱库")

                Spacer(minLength: 6)

                Button {
                    missingCheckerSeed = MissingIngredientsSeed()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "checklist")
                            .font(.caption.weight(.semibold))
                        Text("选菜查缺")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.appAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.appAccentSoft, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("选定菜谱快速查看缺少食材")
            }

            HStack(spacing: 8) {
                libraryActionButton(
                    title: "导入转化",
                    systemImage: "doc.text.magnifyingglass",
                    prominent: true,
                    isLoading: false,
                    disabled: false
                ) {
                    showImportSheet = true
                }

                libraryActionButton(
                    title: "手动新建",
                    systemImage: "square.and.pencil",
                    prominent: false,
                    isLoading: false,
                    disabled: false
                ) {
                    editorSeed = RecipeEditorSeed(
                        recipe: nil,
                        isEditingExisting: false,
                        defaultFolderName: activeFolder.customName ?? ""
                    )
                }

                if hasAIConfig {
                    libraryActionButton(
                        title: isGeneratingAI ? "生成中" : "AI 推荐",
                        systemImage: "sparkles",
                        prominent: false,
                        isLoading: isGeneratingAI,
                        disabled: isGeneratingAI
                    ) {
                        Task { await generateWithAI() }
                    }
                }
            }
        }
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 14)
    }

    private func libraryActionButton(
        title: String,
        systemImage: String,
        prominent: Bool,
        isLoading: Bool,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if isLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(prominent ? .white : Color.appAccent)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 12.5, weight: .semibold))
                        .imageScale(.medium)
                }
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(
                prominent ? Color.appAccent : Color.appSurfaceSecondary,
                in: Capsule()
            )
            .opacity(disabled ? 0.65 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private var foldersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("文件夹")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                if !isFolderGridExpanded {
                    Text("当前：\(activeFolder.title)")
                        .font(.caption)
                        .foregroundStyle(Color.appAccent)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    recipePendingMoveToNewFolder = nil
                    newFolderDraft = ""
                    showNewFolderAlert = true
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "folder.badge.plus")
                        Text("新建")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.appAccentSoft, in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    isFolderGridExpanded.toggle()
                } label: {
                    Image(systemName: isFolderGridExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .background(Color.appSurfaceSecondary, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isFolderGridExpanded ? "收起文件夹" : "展开文件夹")
            }

            if isFolderGridExpanded {
                LazyVGrid(columns: folderColumns, spacing: 8) {
                    RecipeFolderTile(
                        title: "全部菜谱",
                        count: allRecipes.count,
                        systemImage: "tray.full.fill",
                        isSelected: activeFolder == .all,
                        isCustom: false,
                        onSelect: { activeFolder = .all },
                        onBatchAssign: nil,
                        onRename: nil,
                        onDelete: nil
                    )

                    RecipeFolderTile(
                        title: "我的菜谱",
                        count: myRecipesCount,
                        systemImage: "doc.text.fill",
                        isSelected: activeFolder == .mine,
                        isCustom: false,
                        onSelect: { activeFolder = .mine },
                        onBatchAssign: nil,
                        onRename: nil,
                        onDelete: nil
                    )

                    RecipeFolderTile(
                        title: "收藏",
                        count: favoriteCount,
                        systemImage: "star.fill",
                        isSelected: activeFolder == .favorite,
                        isCustom: false,
                        onSelect: { activeFolder = .favorite },
                        onBatchAssign: nil,
                        onRename: nil,
                        onDelete: nil
                    )

                    ForEach(container.recipeFolders, id: \.self) { name in
                        RecipeFolderTile(
                            title: name,
                            count: folderCounts[name, default: 0],
                            systemImage: "folder.fill",
                            isSelected: activeFolder == .custom(name),
                            isCustom: true,
                            onSelect: { activeFolder = .custom(name) },
                            onBatchAssign: { batchAssignTargetFolder = name },
                            onRename: {
                                renameFolderDraft = name
                                folderPendingRename = name
                            },
                            onDelete: { deleteFolder(named: name) }
                        )
                    }

                    if !container.recipeFolders.isEmpty {
                        RecipeFolderTile(
                            title: "未分类",
                            count: unfiledCount,
                            systemImage: "folder",
                            isSelected: activeFolder == .unfiled,
                            isCustom: false,
                            onSelect: { activeFolder = .unfiled },
                            onBatchAssign: nil,
                            onRename: nil,
                            onDelete: nil
                        )
                    } else {
                        Button {
                            recipePendingMoveToNewFolder = nil
                            newFolderDraft = ""
                            showNewFolderAlert = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(Color.appAccent)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("新建文件夹")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text("如 减脂 / 拌面")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(Color.appSurfaceSecondary.opacity(0.65), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                    .foregroundStyle(Color.appBorderSubtle)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 12)
    }

    private func activeCustomFolderBar(name: String) -> some View {
        HStack(spacing: 8) {
            Button {
                activeFolder = .all
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.left")
                        .font(.caption.weight(.bold))
                    Text("全部")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(Color.appAccent)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.appAccentSoft, in: Capsule())
            }
            .buttonStyle(.plain)

            Image(systemName: "folder.fill")
                .font(.subheadline)
                .foregroundStyle(Color.appAccent)

            Text(name)
                .font(.headline.weight(.semibold))
                .lineLimit(1)

            Text("\(displayedResults.count) 道")
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Spacer(minLength: 4)

            Button {
                batchAssignTargetFolder = name
            } label: {
                Text("移入菜谱")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.appSurface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.appBorderSubtle, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    renameFolderDraft = name
                    folderPendingRename = name
                } label: {
                    Label("重命名文件夹", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    showActiveFolderDeleteConfirm = true
                } label: {
                    Label("删除文件夹", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }
            .confirmationDialog(
                "删除文件夹「\(name)」？",
                isPresented: $showActiveFolderDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("删除文件夹", role: .destructive) {
                    deleteFolder(named: name)
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("仅删除文件夹本身，内部菜谱会保留并归入未分类。")
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, 2)
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RecipeQuickFilter.allCases) { item in
                    SelectableCapsuleChip(
                        title: item.rawValue,
                        isSelected: selectedFilter == item
                    ) {
                        selectedFilter = item
                    }
                }
            }
        }
    }

    private func aiErrorBanner(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Color.statusUrgent)
                    .padding(.top, 1)
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Color.statusUrgent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    aiErrorMessage = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                Button {
                    Task { await generateWithAI() }
                } label: {
                    Text("重新生成")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.appAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.appAccentSoft, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isGeneratingAI)

                Button {
                    showDecisionSheet = true
                } label: {
                    Text("调整推荐条件")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.appSurfaceSecondary, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .appContentCard(cornerRadius: AppRadius.compactCard, padding: 12)
    }

    private func sectionHeaderRow(
        title: String,
        countText: String,
        trailingActionTitle: String? = nil,
        trailingAction: (() -> Void)? = nil
    ) -> some View {
        HStack {
            Text(title)
                .font(.headline.weight(.semibold))
                .lineLimit(1)
            Spacer()
            Text(countText)
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if let trailingActionTitle, let trailingAction {
                Button(trailingActionTitle, action: trailingAction)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
                    .padding(.leading, 6)
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, 2)
    }

    private var emptyLibraryView: some View {
        Group {
            if let custom = activeFolder.customName {
                AppEmptyPlaceholder(
                    icon: "folder",
                    title: "「\(custom)」暂无菜谱",
                    subtitle: "点击下方按钮从现有菜谱勾选移入，或直接导入新菜谱到此文件夹。",
                    actionTitle: "移入已有菜谱"
                ) {
                    batchAssignTargetFolder = custom
                }
            } else if activeFolder == .mine {
                AppEmptyPlaceholder(
                    icon: "doc.text.badge.plus",
                    title: "还没有导入或自建菜谱",
                    subtitle: "粘贴菜谱文案即可转化为带用量、热量与步骤计时的统一格式。",
                    actionTitle: "导入第一道菜谱"
                ) {
                    showImportSheet = true
                }
            } else if activeFolder == .favorite {
                AppEmptyPlaceholder(
                    icon: "star",
                    title: "暂无收藏菜谱",
                    subtitle: "点开任意菜谱或点击卡片右上菜单即可加入收藏。"
                )
            } else {
                AppEmptyPlaceholder(
                    icon: "book.closed",
                    title: "未找到匹配菜谱",
                    subtitle: "清空搜索关键词或切回全部菜谱。",
                    actionTitle: "显示全部菜谱"
                ) {
                    filterText = ""
                    debouncedFilterText = ""
                    activeFolder = .all
                    selectedFilter = .all
                }
            }
        }
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 16)
    }

    private var floatingAddButton: some View {
        Menu {
            Button {
                missingCheckerSeed = MissingIngredientsSeed()
            } label: {
                Label("选菜查缺料", systemImage: "checklist")
            }
            Button {
                showImportSheet = true
            } label: {
                Label("导入菜谱文案自动转化", systemImage: "doc.text.magnifyingglass")
            }
            Button {
                editorSeed = RecipeEditorSeed(
                    recipe: nil,
                    isEditingExisting: false,
                    defaultFolderName: activeFolder.customName ?? ""
                )
            } label: {
                Label("手动新建菜谱", systemImage: "square.and.pencil")
            }
            Button {
                recipePendingMoveToNewFolder = nil
                newFolderDraft = ""
                showNewFolderAlert = true
            } label: {
                Label("新建菜谱文件夹", systemImage: "folder.badge.plus")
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
                .lineLimit(1)
                .padding(.horizontal, 6)
                .frame(height: 36)
        }
        .buttonStyle(.glassProminent)
        .tint(Color.appAccent)
    }

    // MARK: - Actions & Cached Recomputation

    private func reloadData(force: Bool) {
        let rev = container.dataRevision
        if !force && rev == lastLoadedRevision {
            return
        }
        lastLoadedRevision = rev

        let items = (try? container.inventory.fetchActiveItems()) ?? []
        let invSnaps = items.map { $0.makeSnapshot() }
        inventorySnapshots = invSnaps
        allCookware = (try? container.cookware.fetchAll()) ?? []

        let recipes = ((try? container.recipe.fetchAll()) ?? []).map { $0.makeSnapshot() }
        allRecipes = recipes
        additionalCounts = (try? RecipeLibrary.additionalCounts(in: container.modelContainer.mainContext)) ?? [:]
        container.syncRecipeFolders(with: recipes)

        // Precompute folder counts once per revision
        var mine = 0
        var fav = 0
        var unfiled = 0
        var counts: [String: Int] = [:]
        for rec in recipes {
            if rec.source != .seed { mine += 1 }
            if rec.isFavorite { fav += 1 }
            if rec.folderName.isEmpty {
                unfiled += 1
            } else {
                counts[rec.folderName, default: 0] += 1
            }
        }
        myRecipesCount = mine
        favoriteCount = fav
        unfiledCount = unfiled
        folderCounts = counts

        // Pre-normalize inventory once instead of repeating inside every recipe evaluation
        let available = invSnaps.filter(\.isAvailableForCooking)
        let prepared = RecipeMatcher.prepareInventory(available)
        evaluatedAll = recipes.map { RecipeMatcher.evaluate(recipe: $0, prepared: prepared) }

        recomputeDisplayedResults()
    }

    private func recomputeDisplayedResults() {
        let keyword = debouncedFilterText.lowercased()

        let filtered = evaluatedAll.filter { entry in
            let rec = entry.recipe
            switch activeFolder {
            case .all:
                break
            case .mine:
                if rec.source == .seed { return false }
            case .favorite:
                if !rec.isFavorite { return false }
            case .unfiled:
                if !rec.folderName.isEmpty { return false }
            case .custom(let folder):
                if rec.folderName != folder { return false }
            }

            switch selectedFilter {
            case .all, .stockMatch:
                break
            case .riceCooker:
                if !rec.requiredCookwareCodes.contains("rice_cooker") { return false }
            case .steamer:
                if !rec.requiredCookwareCodes.contains("steamer") { return false }
            case .instant:
                if !rec.includesInstantFood { return false }
            case .noCook:
                if !rec.requiredCookwareCodes.contains("no_cook") && !rec.requiredCookwareCodes.contains("microwave") {
                    return false
                }
            case .fatLoss:
                if !rec.goalTags.contains("减脂") { return false }
            }

            if keyword.isEmpty { return true }
            return rec.title.lowercased().contains(keyword)
                || rec.summary.lowercased().contains(keyword)
                || rec.folderName.lowercased().contains(keyword)
                || rec.flavorTags.contains(where: { $0.lowercased().contains(keyword) })
                || rec.goalTags.contains(where: { $0.lowercased().contains(keyword) })
                || rec.ingredients.contains(where: { $0.name.lowercased().contains(keyword) })
        }

        if selectedFilter == .stockMatch {
            displayedResults = filtered.sorted { lhs, rhs in
                if lhs.expiringMatchedNames.count != rhs.expiringMatchedNames.count {
                    return lhs.expiringMatchedNames.count > rhs.expiringMatchedNames.count
                }
                if abs(lhs.score - rhs.score) > 0.001 {
                    return lhs.score > rhs.score
                }
                return lhs.recipe.prepMinutes < rhs.recipe.prepMinutes
            }
        } else {
            displayedResults = filtered.sorted { lhs, rhs in
                let left = cookCount(lhs.recipe)
                let right = cookCount(rhs.recipe)
                if left != right { return left > right }
                let lMine = lhs.recipe.source != .seed
                let rMine = rhs.recipe.source != .seed
                if lMine != rMine { return lMine }
                if lhs.recipe.isFavorite != rhs.recipe.isFavorite { return lhs.recipe.isFavorite }
                return lhs.recipe.prepMinutes < rhs.recipe.prepMinutes
            }
        }
    }

    private func cookCount(_ recipe: RecipeSnapshot) -> Int {
        recipe.cookedCount + (additionalCounts[recipe.id] ?? 0)
    }

    private func clearSeeds() {
        do {
            let count = try RecipeLibrary.clearSeeds(in: container.modelContainer.mainContext, folders: container.recipeFolderStore)
            container.notifyDataChanged()
            showBanner("已清理 \(count) 道内置菜谱。")
        } catch {
            showBanner("清理失败：\(error.localizedDescription)")
        }
    }

    private func toggleFavorite(_ recipe: RecipeSnapshot) {
        try? container.recipe.toggleFavorite(id: recipe.id)
        container.notifyDataChanged()
    }

    private func moveRecipe(_ recipe: RecipeSnapshot, toFolder folder: String) {
        try? container.recipe.updateFolder(recipeId: recipe.id, folderName: folder)
        container.notifyDataChanged()
        let label = folder.isEmpty ? "未分类" : "「\(folder)」"
        showBanner("已将「\(recipe.title)」移入\(label)。")
    }

    private func deleteRecipe(_ recipe: RecipeSnapshot) {
        try? container.recipe.deleteRecipe(id: recipe.id)
        aiResults.removeAll { $0.recipe.id == recipe.id }
        container.notifyDataChanged()
        showBanner("已删除「\(recipe.title)」。")
    }

    private func saveAIResult(_ snapshot: RecipeSnapshot, favorite: Bool) {
        var toSave = snapshot
        if toSave.folderName.isEmpty, let custom = activeFolder.customName {
            toSave.folderName = custom
        }
        _ = try? container.recipe.saveGeneratedRecipe(toSave, favorite: favorite)
        if !toSave.folderName.isEmpty {
            container.addRecipeFolder(toSave.folderName)
        }
        aiResults.removeAll { $0.recipe.id == snapshot.id }
        container.notifyDataChanged()
        showBanner("已保存「\(toSave.title)」到菜谱库。")
    }

    private func applyBatchFolderAssignment(folderName: String, selectedIds: Set<UUID>) {
        var changed = 0
        for rec in allRecipes {
            let shouldBeInFolder = selectedIds.contains(rec.id)
            let isInFolder = rec.folderName == folderName
            if shouldBeInFolder && !isInFolder {
                try? container.recipe.updateFolder(recipeId: rec.id, folderName: folderName)
                changed += 1
            } else if !shouldBeInFolder && isInFolder {
                try? container.recipe.updateFolder(recipeId: rec.id, folderName: "")
                changed += 1
            }
        }
        if changed > 0 {
            container.notifyDataChanged()
            showBanner("已更新「\(folderName)」内的菜谱。")
        }
    }

    private func showBanner(_ text: String) {
        bannerMessage = text
        let captured = text
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            if bannerMessage == captured {
                bannerMessage = nil
            }
        }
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
            let prepared = RecipeMatcher.prepareInventory(available)
            aiResults = generated.map { RecipeMatcher.evaluate(recipe: $0, prepared: prepared) }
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

private struct FolderSheetToken: Identifiable {
    let name: String
    var id: String { name }
}

private struct RecipeFolderTile: View {
    let title: String
    let count: Int
    let systemImage: String
    let isSelected: Bool
    let isCustom: Bool
    let onSelect: () -> Void
    let onBatchAssign: (() -> Void)?
    let onRename: (() -> Void)?
    let onDelete: (() -> Void)?

    @State private var showDeleteConfirm = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.subheadline)
                .foregroundStyle(isSelected ? Color.white : Color.appAccent)
                .frame(width: 28, height: 28)
                .background(
                    isSelected ? Color.white.opacity(0.22) : Color.appAccentSoft,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)
                Text("\(count) 道")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
            }

            Spacer(minLength: 2)

            if isCustom {
                Menu {
                    if let onBatchAssign {
                        Button(action: onBatchAssign) {
                            Label("移入菜谱", systemImage: "checklist")
                        }
                    }
                    if let onRename {
                        Button(action: onRename) {
                            Label("重命名", systemImage: "pencil")
                        }
                    }
                    if onDelete != nil {
                        Divider()
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("删除文件夹", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                        .frame(width: 24, height: 28)
                        .contentShape(Rectangle())
                }
                .confirmationDialog(
                    "删除文件夹「\(title)」？",
                    isPresented: $showDeleteConfirm,
                    titleVisibility: .visible
                ) {
                    Button("删除文件夹", role: .destructive) {
                        onDelete?()
                    }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("仅删除文件夹本身，内部菜谱会保留并归入未分类。")
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .background(isSelected ? Color.appAccent : Color.appSurfaceSecondary, in: shape)
        .contentShape(shape)
        .onTapGesture(perform: onSelect)
        .contextMenu {
            if isCustom {
                if let onBatchAssign {
                    Button(action: onBatchAssign) {
                        Label("移入菜谱", systemImage: "checklist")
                    }
                }
                if let onRename {
                    Button(action: onRename) {
                        Label("重命名文件夹", systemImage: "pencil")
                    }
                }
                if onDelete != nil {
                    Divider()
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("删除文件夹", systemImage: "trash")
                    }
                }
            }
        }
        .accessibilityAddTraits(.isButton)
    }
}

private struct RecipeLibraryCard: View {
    let result: RecipeMatchResult
    let isUnsavedAIResult: Bool
    var timesCooked: Int = 0
    let showFolderBadge: Bool
    let folders: [String]
    let onOpen: () -> Void
    let onCheckMissing: () -> Void
    let onToggleFavorite: () -> Void
    let onSaveAI: (() -> Void)?
    let onEdit: () -> Void
    let onMoveToFolder: (String) -> Void
    let onCreateFolderAndMove: () -> Void
    let onDelete: () -> Void

    @State private var showDeleteConfirm = false

    var body: some View {
        let recipe = result.recipe
        let shape = RoundedRectangle(cornerRadius: AppRadius.secondaryCard, style: .continuous)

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
                    if timesCooked > 0 {
                        Label("做过 \(timesCooked) 次", systemImage: "flame.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.appAccent)
                    }
                    if !recipe.summary.isEmpty {
                        Text(recipe.summary)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 6)

                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(Int(recipe.perServingNutrition.kcal.rounded()))")
                            .font(.title3.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                        Text("kcal / 份")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Menu {
                        cardMenuItems(recipe: recipe)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .background(Color.appSurfaceSecondary, in: Circle())
                            .contentShape(Circle())
                    }
                    .accessibilityLabel("菜谱操作菜单")
                    .confirmationDialog(
                        "确认删除「\(recipe.title)」？",
                        isPresented: $showDeleteConfirm,
                        titleVisibility: .visible
                    ) {
                        Button("删除菜谱", role: .destructive, action: onDelete)
                        Button("取消", role: .cancel) {}
                    } message: {
                        Text("删除后无法恢复。")
                    }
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
                    .lineLimit(1)

                if let firstTool = recipe.requiredCookwareCodes.first {
                    Label(
                        SeedDataBootstrap.cookwareDisplayName(for: firstTool),
                        systemImage: SeedDataBootstrap.cookwareIconName(for: firstTool)
                    )
                    .lineLimit(1)
                }

                if showFolderBadge && !recipe.folderName.isEmpty {
                    HStack(spacing: 3) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 9))
                        Text(recipe.folderName)
                            .lineLimit(1)
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.appSurfaceSecondary, in: Capsule())
                }

                Spacer(minLength: 4)

                if isUnsavedAIResult, let onSaveAI {
                    Button(action: onSaveAI) {
                        Text("存入菜谱库")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.appAccent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                } else if recipe.source != .seed {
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
        .contentShape(shape)
        .onTapGesture(perform: onOpen)
        .contextMenu {
            cardMenuItems(recipe: recipe)
        }
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func cardMenuItems(recipe: RecipeSnapshot) -> some View {
        if isUnsavedAIResult, let onSaveAI {
            Button(action: onSaveAI) {
                Label("保存到菜谱库", systemImage: "square.and.arrow.down")
            }
        }

        Button(action: onCheckMissing) {
            Label("查缺什么食材", systemImage: "checklist")
        }

        Button(action: onToggleFavorite) {
            Label(
                recipe.isFavorite ? "取消收藏" : "加入收藏",
                systemImage: recipe.isFavorite ? "star.slash" : "star"
            )
        }

        Menu {
            Button {
                onMoveToFolder("")
            } label: {
                if recipe.folderName.isEmpty {
                    Label("未分类", systemImage: "checkmark")
                } else {
                    Text("未分类")
                }
            }
            if !folders.isEmpty {
                Divider()
                ForEach(folders, id: \.self) { folder in
                    Button {
                        onMoveToFolder(folder)
                    } label: {
                        if recipe.folderName == folder {
                            Label(folder, systemImage: "checkmark")
                        } else {
                            Text(folder)
                        }
                    }
                }
            }
            Divider()
            Button(action: onCreateFolderAndMove) {
                Label("新建文件夹并移入...", systemImage: "folder.badge.plus")
            }
        } label: {
            Label("移入文件夹", systemImage: "folder")
        }

        Button(action: onEdit) {
            Label("编辑菜谱", systemImage: "square.and.pencil")
        }

        Divider()

        Button(role: .destructive) {
            if isUnsavedAIResult {
                onDelete()
            } else {
                showDeleteConfirm = true
            }
        } label: {
            Label(isUnsavedAIResult ? "移除此推荐" : "删除菜谱", systemImage: "trash")
        }
    }
}

private struct AssignRecipesToFolderSheet: View {
    @Environment(\.dismiss) private var dismiss

    let folderName: String
    let recipes: [RecipeSnapshot]
    let onCommit: (Set<UUID>) -> Void

    @State private var selectedIds: Set<UUID> = []
    @State private var searchText: String = ""
    @State private var didInit = false

    private var filteredRecipes: [RecipeSnapshot] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = q.isEmpty
            ? recipes
            : recipes.filter { $0.title.lowercased().contains(q) || $0.folderName.lowercased().contains(q) }
        return base.sorted { lhs, rhs in
            let lMine = lhs.source != .seed
            let rMine = rhs.source != .seed
            if lMine != rMine { return lMine }
            return lhs.title < rhs.title
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filteredRecipes) { rec in
                    let isChecked = selectedIds.contains(rec.id)
                    Button {
                        if isChecked {
                            selectedIds.remove(rec.id)
                        } else {
                            selectedIds.insert(rec.id)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(isChecked ? Color.appAccent : Color.secondary)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(rec.title)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                HStack(spacing: 6) {
                                    Text("\(Int(rec.perServingNutrition.kcal.rounded())) kcal/份")
                                        .monospacedDigit()
                                    if !rec.folderName.isEmpty && rec.folderName != folderName {
                                        Text("· 当前在「\(rec.folderName)」")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("移入「\(folderName)」")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索菜谱名称")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成（\(selectedIds.count)）") {
                        onCommit(selectedIds)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                guard !didInit else { return }
                didInit = true
                selectedIds = Set(recipes.filter { $0.folderName == folderName }.map(\.id))
            }
        }
    }
}

import SwiftUI
import UIKit

struct MissingIngredientsSeed: Identifiable {
    let id = UUID()
    var preselectedRecipes: [RecipeSnapshot] = []
    var startOnResult: Bool = false
}

private enum GapCheckerTab: String, CaseIterable, Identifiable {
    case picker = "选菜"
    case result = "缺料清单"

    var id: String { rawValue }
}

private enum PickerScope: Hashable {
    case all
    case mine
    case favorite
    case folder(String)

    var title: String {
        switch self {
        case .all: return "全部"
        case .mine: return "我的菜谱"
        case .favorite: return "收藏"
        case .folder(let name): return name
        }
    }
}

struct MissingIngredientsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let seed: MissingIngredientsSeed
    let recipes: [RecipeSnapshot]
    let initialInventory: [InventoryItemSnapshot]

    @State private var activeTab: GapCheckerTab = .picker
    @State private var pickerScope: PickerScope = .all
    @State private var searchText: String = ""

    @State private var selectedOrder: [UUID] = []
    @State private var servingsByRecipeId: [UUID: Int] = [:]
    @State private var checkedGapIds: Set<String> = []
    @State private var includeSeasonings: Bool = false
    @State private var includeOptional: Bool = false
    @State private var showSufficientGroup: Bool = false

    @State private var inventorySnapshots: [InventoryItemSnapshot] = []
    @State private var zones: [StorageZone] = []
    @State private var quickRestockSeed: ItemEditorSeed? = nil
    @State private var bindingAliasEntry: IngredientGapEntry? = nil
    @State private var report: RecipeGapReport = RecipeGapReport(selections: [], entries: [])
    @State private var missingCountByRecipeId: [UUID: Int] = [:]
    @State private var copiedNotice: Bool = false
    @State private var didInit: Bool = false

    private var recipesById: [UUID: RecipeSnapshot] {
        Dictionary(uniqueKeysWithValues: recipes.map { ($0.id, $0) })
    }

    private var filteredPickerRecipes: [RecipeSnapshot] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = recipes.filter { rec in
            switch pickerScope {
            case .all: break
            case .mine: if rec.source == .seed { return false }
            case .favorite: if !rec.isFavorite { return false }
            case .folder(let name): if rec.folderName != name { return false }
            }
            if q.isEmpty { return true }
            return rec.title.lowercased().contains(q)
                || rec.folderName.lowercased().contains(q)
                || rec.ingredients.contains(where: {
                    $0.name.lowercased().contains(q)
                        || RecipeMatcher.matchesSearchQuery(q, itemName: $0.name)
                })
        }
        return base.sorted { lhs, rhs in
            let lSel = servingsByRecipeId[lhs.id] != nil
            let rSel = servingsByRecipeId[rhs.id] != nil
            if lSel != rSel { return lSel }
            let lMine = lhs.source != .seed
            let rMine = rhs.source != .seed
            if lMine != rMine { return lMine }
            if lhs.isFavorite != rhs.isFavorite { return lhs.isFavorite }
            return lhs.title < rhs.title
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                modeSegmentedHeader

                if activeTab == .picker {
                    pickerBody
                } else {
                    resultBody
                }
            }
            .background(Color.appCanvas.ignoresSafeArea())
            .navigationTitle("选菜查缺料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                if !selectedOrder.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("清空") {
                            clearSelections()
                        }
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .sheet(item: $quickRestockSeed, onDismiss: refreshInventoryAndReport) { itemSeed in
                ItemEditorSheet(seed: itemSeed, zones: zones)
            }
            .sheet(item: $bindingAliasEntry, onDismiss: refreshInventoryAndReport) { entry in
                BindInventoryAliasSheet(recipeTerm: entry.displayName, inventoryItems: inventorySnapshots)
            }
            .onAppear(perform: initializeIfNeeded)
            .onChange(of: container.dataRevision) { _, _ in
                refreshInventoryAndReport()
            }
        }
    }

    private var modeSegmentedHeader: some View {
        Picker("视图", selection: $activeTab) {
            Text(selectedOrder.isEmpty ? "选菜" : "选菜 · \(selectedOrder.count)").tag(GapCheckerTab.picker)
            Text(report.missingMainCount > 0 ? "缺料清单 · 缺\(report.missingMainCount)" : "缺料清单").tag(GapCheckerTab.result)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, AppSpacing.screenHorizontal)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    // MARK: - Picker Tab

    private var pickerBody: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                searchFieldRow
                scopeChipStrip

                if filteredPickerRecipes.isEmpty {
                    AppEmptyPlaceholder(
                        icon: "book.closed",
                        title: "未找到匹配菜谱",
                        subtitle: "清空搜索关键词或切换其他文件夹。",
                        actionTitle: "显示全部"
                    ) {
                        searchText = ""
                        pickerScope = .all
                    }
                    .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 16)
                } else {
                    ForEach(filteredPickerRecipes) { rec in
                        pickerRow(for: rec)
                    }
                }
            }
            .padding(.horizontal, AppSpacing.screenHorizontal)
            .padding(.bottom, 16)
        }
        .safeAreaInset(edge: .bottom) {
            pickerBottomBar
        }
    }

    private var searchFieldRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("搜索菜名、食材或文件夹", text: $searchText)
                .font(.subheadline)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.appSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.appBorderSubtle, lineWidth: 1)
        )
    }

    private var scopeChipStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                scopeChip(.all)
                scopeChip(.mine)
                scopeChip(.favorite)
                ForEach(container.recipeFolders, id: \.self) { folder in
                    scopeChip(.folder(folder))
                }
            }
        }
    }

    private func scopeChip(_ scope: PickerScope) -> some View {
        SelectableCapsuleChip(title: scope.title, isSelected: pickerScope == scope) {
            pickerScope = scope
        }
    }

    private func pickerRow(for recipe: RecipeSnapshot) -> some View {
        let selectedServings = servingsByRecipeId[recipe.id]
        let isSelected = selectedServings != nil
        let missCount = missingCountByRecipeId[recipe.id, default: 0]
        let shape = RoundedRectangle(cornerRadius: AppRadius.secondaryCard, style: .continuous)

        return HStack(spacing: 10) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isSelected ? Color.appAccent : Color.secondary)

            VStack(alignment: .leading, spacing: 3) {
                Text(recipe.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text("\(recipe.prepMinutes) 分钟")
                        .monospacedDigit()
                    if !recipe.folderName.isEmpty {
                        Text("· \(recipe.folderName)")
                            .lineLimit(1)
                    }
                    if missCount == 0 {
                        Text("· 主料齐备")
                            .foregroundStyle(Color.statusFresh)
                    } else {
                        Text("· 缺 \(missCount) 项")
                            .monospacedDigit()
                            .foregroundStyle(Color.statusSoon)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            if let servings = selectedServings {
                compactServingsControl(
                    servings: servings,
                    onDecrement: { updateServings(for: recipe.id, delta: -1) },
                    onIncrement: { updateServings(for: recipe.id, delta: 1) }
                )
            } else {
                Text("\(recipe.baseServings)份")
                    .font(.caption2.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.appSurfaceSecondary, in: Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(isSelected ? Color.appAccentSoft : Color.appSurface, in: shape)
        .overlay(
            shape.strokeBorder(isSelected ? Color.appAccent.opacity(0.45) : Color.appBorderSubtle, lineWidth: 1)
        )
        .contentShape(shape)
        .onTapGesture {
            toggleSelection(recipe)
        }
    }

    private func compactServingsControl(
        servings: Int,
        onDecrement: @escaping () -> Void,
        onIncrement: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 6) {
            Button(action: onDecrement) {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 24, height: 24)
                    .background(Color.appSurface, in: Circle())
            }
            .buttonStyle(.plain)

            Text("\(servings)份")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .frame(minWidth: 26)

            Button(action: onIncrement) {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 24, height: 24)
                    .background(Color.appSurface, in: Circle())
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.primary)
    }

    private var pickerBottomBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if selectedOrder.isEmpty {
                    Text("请选择 1 道或以上菜谱")
                        .font(.subheadline.weight(.semibold))
                    Text("自动合并同类克重并对比冰箱库存")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("已选 \(selectedOrder.count) 道菜")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    Text(livePickerStatusText)
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(report.missingMainCount > 0 ? Color.statusUrgent : Color.statusFresh)
                }
            }

            Spacer(minLength: 6)

            Button {
                activeTab = .result
            } label: {
                Text("查看缺料")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(height: 40)
            }
            .buttonStyle(.glassProminent)
            .tint(Color.appAccent)
            .disabled(selectedOrder.isEmpty)
        }
        .padding(.horizontal, AppSpacing.screenHorizontal)
        .padding(.vertical, 10)
        .background(Color.appSurface)
        .overlay(alignment: .top) {
            Divider().opacity(0.6)
        }
    }

    private var livePickerStatusText: String {
        if report.missingMainCount > 0 {
            if report.attentionMainCount > 0 {
                return "缺 \(report.missingMainCount) 项主料 · \(report.attentionMainCount) 项待核对"
            }
            return "缺 \(report.missingMainCount) 项主料需补买"
        }
        if report.attentionMainCount > 0 {
            return "主料齐备 · \(report.attentionMainCount) 项可替代或待核对"
        }
        return "主料全部齐备，可直接开做"
    }

    // MARK: - Result Tab

    private var resultBody: some View {
        Group {
            if report.selections.isEmpty {
                VStack {
                    AppEmptyPlaceholder(
                        icon: "checklist",
                        title: "尚未选定菜谱",
                        subtitle: "先勾选一两道想做的菜，系统会自动汇总用量并标出冰箱缺少的食材。",
                        actionTitle: "去选菜"
                    ) {
                        activeTab = .picker
                    }
                    .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 16)
                    .padding(AppSpacing.screenHorizontal)
                    Spacer()
                }
            } else {
                resultScrollContent
                    .safeAreaInset(edge: .bottom) {
                        resultBottomBar
                    }
            }
        }
    }

    private var resultScrollContent: some View {
        let visible = report.filtered(includeSeasonings: includeSeasonings, includeOptional: includeOptional)
        let missingEntries = visible.filter { $0.status.needsPurchase }
        let attentionEntries = visible.filter { $0.status.needsAttention }
        let sufficientEntries = visible.filter { $0.status == .sufficient }

        return ScrollView {
            LazyVStack(spacing: 12) {
                selectedRecipesStrip
                summaryMetricsCard(
                    missing: missingEntries.count,
                    attention: attentionEntries.count,
                    sufficient: sufficientEntries.count
                )
                resultOptionChips

                if missingEntries.isEmpty && attentionEntries.isEmpty {
                    allReadyCard
                }

                if !missingEntries.isEmpty {
                    gapSectionCard(
                        title: "缺失与余量不足",
                        subtitle: "共 \(missingEntries.count) 项",
                        tint: .statusUrgent,
                        entries: missingEntries,
                        showCheckbox: true,
                        showRestock: true
                    )
                }

                if !attentionEntries.isEmpty {
                    gapSectionCard(
                        title: "可替代与待核对",
                        subtitle: "共 \(attentionEntries.count) 项",
                        tint: .statusSoon,
                        entries: attentionEntries,
                        showCheckbox: false,
                        showRestock: true
                    )
                }

                if !sufficientEntries.isEmpty {
                    sufficientSectionCard(entries: sufficientEntries)
                }
            }
            .padding(.horizontal, AppSpacing.screenHorizontal)
            .padding(.bottom, 16)
        }
    }

    private var selectedRecipesStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(report.selections) { sel in
                    HStack(spacing: 6) {
                        Text(sel.recipe.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Button {
                            updateServings(for: sel.id, delta: -1)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        Text("\(sel.servings)份")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Color.appAccent)
                        Button {
                            updateServings(for: sel.id, delta: 1)
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        Button {
                            removeSelection(sel.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.secondary)
                                .padding(.leading, 2)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.appSurface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.appBorderSubtle, lineWidth: 1))
                }

                Button {
                    activeTab = .picker
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.caption2.weight(.bold))
                        Text("添菜")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(Color.appAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.appAccentSoft, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func summaryMetricsCard(missing: Int, attention: Int, sufficient: Int) -> some View {
        HStack(spacing: 10) {
            summaryTile(
                title: "需补买",
                value: missing,
                tint: missing > 0 ? .statusUrgent : .statusFresh
            )
            summaryTile(
                title: "待核对 / 替代",
                value: attention,
                tint: attention > 0 ? .statusSoon : .secondary
            )
            summaryTile(
                title: "库内充足",
                value: sufficient,
                tint: .statusFresh
            )
        }
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: AppRadius.zoneCardPadding)
    }

    private func summaryTile(title: String, value: Int, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text("\(value) 项")
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appConcentricTile(minimumRadius: AppRadius.zoneTileMinimum)
    }

    private var resultOptionChips: some View {
        HStack(spacing: 8) {
            let seasoningLabel = report.missingSeasoningCount > 0
                ? "含基础调料（缺\(report.missingSeasoningCount)）"
                : "含基础调料"
            SelectableCapsuleChip(title: seasoningLabel, isSelected: includeSeasonings) {
                includeSeasonings.toggle()
            }
            SelectableCapsuleChip(title: "含可省略配料", isSelected: includeOptional) {
                includeOptional.toggle()
            }
            Spacer(minLength: 0)
        }
    }

    private var allReadyCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.title2)
                .foregroundStyle(Color.statusFresh)
            VStack(alignment: .leading, spacing: 2) {
                Text("当前所选菜谱食材齐备")
                    .font(.subheadline.weight(.semibold))
                Text(
                    !includeSeasonings && report.missingSeasoningCount > 0
                        ? "另有 \(report.missingSeasoningCount) 项基础调料未在库中，可点上方「含基础调料」核对。"
                        : "可以直接开做，做完在菜谱详情点「我做好了」一键扣库存。"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
    }

    private func gapSectionCard(
        title: String,
        subtitle: String,
        tint: Color,
        entries: [IngredientGapEntry],
        showCheckbox: Bool,
        showRestock: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(tint)
                    .frame(width: 8, height: 8)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(subtitle)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            ForEach(entries) { entry in
                gapRow(entry: entry, showCheckbox: showCheckbox, showRestock: showRestock)
            }
        }
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: AppRadius.zoneCardPadding)
    }

    private func sufficientSectionCard(entries: [IngredientGapEntry]) -> some View {
        DisclosureGroup(isExpanded: $showSufficientGroup) {
            VStack(spacing: 8) {
                ForEach(entries) { entry in
                    gapRow(entry: entry, showCheckbox: false, showRestock: false)
                }
            }
            .padding(.top, 8)
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color.statusFresh)
                    .frame(width: 8, height: 8)
                Text("库内充足")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Text("共 \(entries.count) 项")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .tint(.secondary)
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: AppRadius.zoneCardPadding)
    }

    private func gapRow(entry: IngredientGapEntry, showCheckbox: Bool, showRestock: Bool) -> some View {
        let checked = checkedGapIds.contains(entry.id)
        let badgeColor = colorForStatus(entry.status)
        let usageLine = entry.usages.map { "\($0.recipeTitle) \($0.amountText)" }.joined(separator: " · ")

        return HStack(alignment: .top, spacing: 10) {
            if showCheckbox {
                Button {
                    if checked {
                        checkedGapIds.remove(entry.id)
                    } else {
                        checkedGapIds.insert(entry.id)
                    }
                } label: {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .font(.body)
                        .foregroundStyle(checked ? Color.statusFresh : Color.secondary)
                        .padding(.top, 2)
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.displayName)
                        .font(.subheadline.weight(.semibold))
                        .strikethrough(checked, color: .secondary)
                        .foregroundStyle(checked ? .secondary : .primary)

                    if entry.isPantrySeasoning {
                        tagPill("调料", color: .secondary)
                    }
                    if entry.isOptional {
                        tagPill("可选", color: .secondary)
                    }

                    tagPill(entry.status.badgeTitle, color: badgeColor)
                }

                if let stock = entry.stockSummaryText, !stock.isEmpty {
                    Text("共需 \(entry.requiredText) · \(stock)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } else {
                    Text("共需 \(entry.requiredText)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                if report.selections.count > 1 || entry.usages.count > 1 {
                    Text(usageLine)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 6) {
                if let missing = entry.missingText {
                    Text(missing)
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(checked ? .secondary : badgeColor)
                } else {
                    Text(entry.requiredText)
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                if showRestock {
                    rowActionButtons(for: entry)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .appConcentricTile(minimumRadius: AppRadius.zoneTileMinimum)
    }

    @ViewBuilder
    private func rowActionButtons(for entry: IngredientGapEntry) -> some View {
        HStack(spacing: 5) {
            if !inventorySnapshots.isEmpty {
                Button {
                    bindingAliasEntry = entry
                } label: {
                    Text("关联库内")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.appSurfaceSecondary, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            Button {
                openQuickRestock(for: entry)
            } label: {
                Text("+ 入库")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.appAccentSoft, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func tagPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule())
    }

    private func colorForStatus(_ status: IngredientGapStatus) -> Color {
        switch status {
        case .missing: return .statusUrgent
        case .insufficient, .lowStock, .verifyAmount: return .statusSoon
        case .substitute: return .appAccent
        case .sufficient: return .statusFresh
        }
    }

    private var resultBottomBar: some View {
        HStack(spacing: 10) {
            Button {
                activeTab = .picker
            } label: {
                Label("调整选菜", systemImage: "checklist")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 42)
            }
            .buttonStyle(.glass)

            Button {
                let text = RecipeGapAnalyzer.formatShoppingList(
                    report: report,
                    checkedIds: checkedGapIds,
                    includeSeasonings: includeSeasonings,
                    includeOptional: includeOptional
                )
                UIPasteboard.general.string = text
                copiedNotice = true
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    copiedNotice = false
                }
            } label: {
                Label(copiedNotice ? "已复制清单" : "复制采购清单", systemImage: copiedNotice ? "checkmark" : "doc.on.doc")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
            }
            .buttonStyle(.glassProminent)
            .tint(Color.appAccent)
        }
        .padding(.horizontal, AppSpacing.screenHorizontal)
        .padding(.vertical, 10)
        .background(Color.appSurface)
        .overlay(alignment: .top) {
            Divider().opacity(0.6)
        }
    }

    // MARK: - State Helpers

    private func initializeIfNeeded() {
        guard !didInit else { return }
        didInit = true
        inventorySnapshots = initialInventory
        zones = (try? container.inventory.fetchZones(includeArchived: false)) ?? []

        for rec in seed.preselectedRecipes {
            if servingsByRecipeId[rec.id] == nil {
                selectedOrder.append(rec.id)
                servingsByRecipeId[rec.id] = max(1, rec.baseServings)
            }
        }
        if seed.startOnResult && !selectedOrder.isEmpty {
            activeTab = .result
        }
        recomputeMissingCounts()
        recomputeReport()
        showSufficientGroup = report.missingMainCount == 0 && report.attentionMainCount == 0
    }

    private func refreshInventoryAndReport() {
        zones = (try? container.inventory.fetchZones(includeArchived: false)) ?? []
        let active = (try? container.inventory.fetchActiveItems()) ?? []
        inventorySnapshots = active.map { $0.makeSnapshot() }
        recomputeMissingCounts()
        recomputeReport()
    }

    private func recomputeMissingCounts() {
        let available = inventorySnapshots.filter(\.isAvailableForCooking)
        let prepared = RecipeMatcher.prepareInventory(available)
        var counts: [UUID: Int] = [:]
        counts.reserveCapacity(recipes.count)
        for rec in recipes {
            let evaluated = RecipeMatcher.evaluate(recipe: rec, prepared: prepared)
            counts[rec.id] = evaluated.missingNames.count
        }
        missingCountByRecipeId = counts
    }

    private func recomputeReport() {
        let lookup = recipesById
        let selections: [RecipeSelectionItem] = selectedOrder.compactMap { id in
            guard let rec = lookup[id], let servings = servingsByRecipeId[id] else { return nil }
            return RecipeSelectionItem(recipe: rec, servings: servings)
        }
        report = RecipeGapAnalyzer.analyze(selections: selections, inventory: inventorySnapshots)
    }

    private func toggleSelection(_ recipe: RecipeSnapshot) {
        if servingsByRecipeId[recipe.id] != nil {
            servingsByRecipeId.removeValue(forKey: recipe.id)
            selectedOrder.removeAll { $0 == recipe.id }
        } else {
            selectedOrder.append(recipe.id)
            servingsByRecipeId[recipe.id] = max(1, recipe.baseServings)
        }
        recomputeReport()
    }

    private func removeSelection(_ id: UUID) {
        servingsByRecipeId.removeValue(forKey: id)
        selectedOrder.removeAll { $0 == id }
        recomputeReport()
    }

    private func updateServings(for id: UUID, delta: Int) {
        guard let current = servingsByRecipeId[id] else { return }
        servingsByRecipeId[id] = max(1, min(12, current + delta))
        recomputeReport()
    }

    private func clearSelections() {
        selectedOrder.removeAll()
        servingsByRecipeId.removeAll()
        checkedGapIds.removeAll()
        recomputeReport()
    }

    private func openQuickRestock(for entry: IngredientGapEntry) {
        let targetZone: StorageZone?
        if entry.isPantrySeasoning {
            targetZone = zones.first(where: { $0.zoneType == .pantry }) ?? zones.first
        } else {
            targetZone = zones.first(where: { $0.zoneType == .chilled }) ?? zones.first
        }
        quickRestockSeed = ItemEditorSeed(
            presetName: entry.displayName,
            presetQuantity: entry.suggestedRestockAmount,
            presetUnit: entry.suggestedRestockUnit,
            defaultZone: targetZone
        )
    }
}

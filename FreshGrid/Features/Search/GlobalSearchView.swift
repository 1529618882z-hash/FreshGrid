import SwiftUI

struct GlobalSearchView: View {
    @Environment(AppContainer.self) private var container

    @State private var query: String = ""
    @State private var zones: [StorageZone] = []
    @State private var allItems: [InventoryItem] = []
    @State private var allRecipeSnapshots: [RecipeSnapshot] = []
    @State private var matchedItems: [InventoryItem] = []
    @State private var matchedRecipes: [RecipeSnapshot] = []
    @State private var lastLoadedRevision: Int = -1
    @State private var selectedItem: InventoryItem? = nil
    @State private var editingSeed: ItemEditorSeed? = nil
    @State private var selectedRecipe: RecipeSnapshot? = nil

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section("快捷检索建议") {
                        FlowChipsLayout(spacing: 8) {
                            ForEach(["牛肉", "鸡胸肉", "鸡蛋", "番茄", "电饭煲", "减脂", "速食"], id: \.self) { keyword in
                                SelectableCapsuleChip(title: keyword, isSelected: false) {
                                    query = keyword
                                }
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    }
                }

                if !matchedItems.isEmpty {
                    Section("冰箱库存 · \(matchedItems.count)") {
                        ForEach(matchedItems, id: \.id) { item in
                            Button {
                                selectedItem = item
                            } label: {
                                HStack(spacing: 12) {
                                    IngredientCoverView(
                                        coverFileName: item.coverFileName,
                                        coverStyle: item.coverStyle,
                                        bowlTemplate: item.bowlTemplate,
                                        itemKind: item.itemKind,
                                        foodGroup: item.foodGroup,
                                        size: 40
                                    )
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name)
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(.primary)
                                        Text("\(item.zone?.name ?? "未分区") · \(item.formattedAmount)")
                                            .font(.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    ExpiryPillBadge(text: item.expiryBadgeText(), urgency: item.urgency())
                                }
                            }
                        }
                    }
                }

                if !matchedRecipes.isEmpty {
                    Section("食谱 · \(matchedRecipes.count)") {
                        ForEach(matchedRecipes) { recipe in
                            Button {
                                selectedRecipe = recipe
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(recipe.title)
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(.primary)
                                        HStack(spacing: 6) {
                                            Text("\(recipe.prepMinutes) 分钟 · \(Int(recipe.perServingNutrition.kcal.rounded())) kcal/份")
                                                .monospacedDigit()
                                            if !recipe.folderName.isEmpty {
                                                Text("· \(recipe.folderName)")
                                            }
                                        }
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if recipe.isFavorite {
                                        Image(systemName: "star.fill")
                                            .font(.caption)
                                            .foregroundStyle(Color.appAccent)
                                    }
                                }
                            }
                        }
                    }
                }

                if matchedItems.isEmpty && matchedRecipes.isEmpty && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle("搜索")
            .searchable(text: $query, placement: .automatic, prompt: "搜索食材、酱料、速食、温区或食谱")
            .sheet(item: $selectedItem, onDismiss: { refreshCache(force: false) }) { item in
                ItemDetailSheet(item: item, zones: zones) { editing in
                    selectedItem = nil
                    Task { @MainActor in
                        editingSeed = ItemEditorSeed(editingItem: editing)
                    }
                }
            }
            .sheet(item: $editingSeed, onDismiss: { refreshCache(force: false) }) { seed in
                ItemEditorSheet(seed: seed, zones: zones)
            }
            .navigationDestination(item: $selectedRecipe) { snapshot in
                RecipeDetailView(initialRecipe: snapshot)
            }
            .onAppear {
                refreshCache(force: lastLoadedRevision == -1)
            }
            .task(id: query) {
                let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    try? await Task.sleep(for: .milliseconds(150))
                    if Task.isCancelled { return }
                }
                applyFilter()
            }
            .onChange(of: container.dataRevision) { _, _ in
                refreshCache(force: true)
            }
        }
    }

    private func refreshCache(force: Bool) {
        let rev = container.dataRevision
        if !force && rev == lastLoadedRevision { return }
        lastLoadedRevision = rev
        zones = (try? container.inventory.fetchZones(includeArchived: false)) ?? []
        allItems = (try? container.inventory.fetchActiveItems()) ?? []
        allRecipeSnapshots = ((try? container.recipe.fetchAll()) ?? []).map { $0.makeSnapshot() }
        applyFilter()
    }

    private func applyFilter() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty {
            matchedItems = Array(allItems.prefix(6))
            matchedRecipes = Array(allRecipeSnapshots.prefix(6))
        } else {
            matchedItems = allItems.filter { item in
                item.name.lowercased().contains(trimmed)
                    || (item.brand?.lowercased().contains(trimmed) ?? false)
                    || (item.zone?.name.lowercased().contains(trimmed) ?? false)
                    || (item.barcode?.contains(trimmed) ?? false)
                    || RecipeMatcher.matchesSearchQuery(trimmed, itemName: item.name, categoryTag: item.categoryTag)
            }
            matchedRecipes = allRecipeSnapshots.filter { rec in
                rec.title.lowercased().contains(trimmed)
                    || rec.summary.lowercased().contains(trimmed)
                    || rec.folderName.lowercased().contains(trimmed)
                    || rec.flavorTags.contains(where: { $0.lowercased().contains(trimmed) })
                    || rec.goalTags.contains(where: { $0.lowercased().contains(trimmed) })
                    || rec.ingredients.contains(where: {
                        $0.name.lowercased().contains(trimmed)
                            || RecipeMatcher.matchesSearchQuery(trimmed, itemName: $0.name)
                    })
            }
        }
    }
}

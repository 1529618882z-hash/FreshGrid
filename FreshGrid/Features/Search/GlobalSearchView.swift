import SwiftUI

struct GlobalSearchView: View {
    @Environment(AppContainer.self) private var container

    @State private var query: String = ""
    @State private var zones: [StorageZone] = []
    @State private var matchedItems: [InventoryItem] = []
    @State private var matchedRecipes: [Recipe] = []
    @State private var selectedItem: InventoryItem? = nil
    @State private var editingSeed: ItemEditorSeed? = nil
    @State private var selectedRecipe: RecipeSnapshot? = nil

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section("快捷检索建议") {
                        FlowChipsLayout(spacing: 8) {
                            ForEach(["鸡胸肉", "鸡蛋", "番茄", "电饭煲", "减脂", "速食"], id: \.self) { keyword in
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
                        ForEach(matchedRecipes, id: \.id) { recipe in
                            Button {
                                selectedRecipe = recipe.makeSnapshot()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(recipe.title)
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(.primary)
                                        Text("\(recipe.prepMinutes) 分钟 · \(Int(recipe.perServingKcal.rounded())) kcal/份")
                                            .font(.caption)
                                            .monospacedDigit()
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
            .sheet(item: $selectedItem, onDismiss: runSearch) { item in
                ItemDetailSheet(item: item, zones: zones) { editing in
                    selectedItem = nil
                    Task { @MainActor in
                        editingSeed = ItemEditorSeed(editingItem: editing)
                    }
                }
            }
            .sheet(item: $editingSeed, onDismiss: runSearch) { seed in
                ItemEditorSheet(seed: seed, zones: zones)
            }
            .navigationDestination(item: $selectedRecipe) { snapshot in
                RecipeDetailView(initialRecipe: snapshot)
            }
            .onAppear(perform: runSearch)
            .onChange(of: query) { _, _ in
                runSearch()
            }
            .onChange(of: container.dataRevision) { _, _ in
                runSearch()
            }
        }
    }

    private func runSearch() {
        zones = (try? container.inventory.fetchZones(includeArchived: false)) ?? []
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            matchedItems = Array(((try? container.inventory.fetchActiveItems()) ?? []).prefix(6))
            matchedRecipes = Array(((try? container.recipe.fetchAll()) ?? []).prefix(6))
        } else {
            matchedItems = (try? container.inventory.searchActiveItems(query: trimmed)) ?? []
            matchedRecipes = (try? container.recipe.searchRecipes(query: trimmed)) ?? []
        }
    }
}

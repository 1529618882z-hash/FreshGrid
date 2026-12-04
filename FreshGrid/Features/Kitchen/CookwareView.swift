import SwiftUI

struct CookwareView: View {
    @Environment(AppContainer.self) private var container

    @State private var items: [CookwareItem] = []
    @State private var showAddSheet = false

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("勾选家中实际拥有的厨具，推荐引擎会默认过滤掉需要未拥有厨具的食谱。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 2)

                ForEach(CookwareCategory.allCases) { category in
                    let group = items.filter { $0.category == category }
                    if !group.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(category.title)
                                .font(.headline.weight(.semibold))

                            LazyVGrid(columns: columns, spacing: 10) {
                                ForEach(group, id: \.id) { tool in
                                    CookwareTile(
                                        tool: tool,
                                        onToggle: {
                                            try? container.cookware.toggleOwned(tool)
                                            container.notifyDataChanged()
                                            reload()
                                        },
                                        onDelete: tool.isBuiltIn ? nil : {
                                            try? container.cookware.deleteCustom(tool)
                                            container.notifyDataChanged()
                                            reload()
                                        }
                                    )
                                }
                            }
                        }
                        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
                    }
                }
            }
            .padding(AppSpacing.screenHorizontal)
            .padding(.bottom, 32)
        }
        .background(Color.appCanvas.ignoresSafeArea())
        .navigationTitle("家庭厨具档案")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("新增自定义厨具")
            }
        }
        .sheet(isPresented: $showAddSheet, onDismiss: reload) {
            AddCookwareSheet()
        }
        .onAppear(perform: reload)
    }

    private func reload() {
        items = (try? container.cookware.fetchAll()) ?? []
    }
}

private struct CookwareTile: View {
    let tool: CookwareItem
    let onToggle: () -> Void
    let onDelete: (() -> Void)?

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 10) {
                Image(systemName: tool.iconName)
                    .font(.headline)
                    .foregroundStyle(tool.isOwned ? Color.white : Color.secondary)
                    .frame(width: 34, height: 34)
                    .background(tool.isOwned ? Color.appAccent : Color.appSurface, in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(tool.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(tool.isOwned ? "已拥有" : "未登记")
                        .font(.caption2)
                        .foregroundStyle(tool.isOwned ? Color.appAccent : Color.secondary)
                }

                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 56)
            .appConcentricTile(
                minimumRadius: 12,
                fill: tool.isOwned ? Color.appAccentSoft : Color.appSurfaceSecondary,
                showBorder: tool.isOwned
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let onDelete {
                Button("删除自定义厨具", role: .destructive, action: onDelete)
            }
        }
    }
}

private struct AddCookwareSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    @State private var name: String = ""
    @State private var category: CookwareCategory = .electric
    @State private var iconName: String = "frying.pan"

    private let icons = [
        "frying.pan", "cooktop", "flame", "microwave", "oven",
        "wind", "mug", "fork.knife", "blender", "drop"
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("厨具信息") {
                    TextField("名称，如 摩飞多功能锅 / 砂锅", text: $name)
                    Picker("分类", selection: $category) {
                        ForEach(CookwareCategory.allCases) { c in
                            Text(c.title).tag(c)
                        }
                    }
                }
                Section("图标") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                        ForEach(icons, id: \.self) { icon in
                            Button {
                                iconName = icon
                            } label: {
                                Image(systemName: icon)
                                    .foregroundStyle(iconName == icon ? Color.white : Color.primary)
                                    .frame(width: 44, height: 44)
                                    .background(iconName == icon ? Color.appAccent : Color.appSurfaceSecondary, in: Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .navigationTitle("新增自定义厨具")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        _ = try? container.cookware.addCustom(name: name, category: category, iconName: iconName)
                        container.notifyDataChanged()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

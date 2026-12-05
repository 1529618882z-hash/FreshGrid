import SwiftData
import SwiftUI

private enum FridgeDisplayMode: String, CaseIterable {
    case grid
    case list

    var title: String {
        switch self {
        case .grid: return "冰箱网格"
        case .list: return "过期列表"
        }
    }

    var icon: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .list: return "list.bullet"
        }
    }
}

private enum UrgencyFilterOption: Hashable {
    case all
    case expired
    case expiringSoon
}

struct FridgeView: View {
    @Environment(AppContainer.self) private var container

    @State private var displayMode: FridgeDisplayMode = .grid
    @State private var urgencyFilter: UrgencyFilterOption = .all
    @State private var zones: [StorageZone] = []
    @State private var activeItems: [InventoryItem] = []
    @State private var zoneRows: [ZoneRowPack] = []
    @State private var itemsByZoneId: [UUID: [InventoryItem]] = [:]
    @State private var unassignedItems: [InventoryItem] = []
    @State private var expiredCount: Int = 0
    @State private var soonCount: Int = 0
    @State private var urgencyGroups: [ExpiryUrgencyGroup] = []
    @State private var lastLoadedRevision: Int = -1

    @State private var showZoneEditor = false
    @State private var showConsumablesSheet = false
    @State private var showBarcodeScanner = false
    @State private var showVisionImport = false
    @State private var visionImportMode: AIVisionImportMode = .items
    @State private var visionBarcodeHint: String? = nil

    @State private var editorDraft: ItemEditorSeed? = nil
    @State private var selectedItemForDetail: InventoryItem? = nil
    @State private var showAddMenuDialog = false

    private struct ExpiryUrgencyGroup: Identifiable {
        let title: String
        let urgency: ExpiryUrgency
        let list: [InventoryItem]
        var id: String { title }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                Color.appCanvas.ignoresSafeArea()

                ScrollView {
                    LazyVStack(spacing: AppSpacing.sectionGap) {
                        let dueConsumables = container.dueConsumablesCount()
                        if expiredCount > 0 || soonCount > 0 || dueConsumables > 0 {
                            expiryAlertStrip(dueConsumables: dueConsumables)
                        }

                        if activeItems.isEmpty && displayMode == .list {
                            AppEmptyPlaceholder(
                                icon: "refrigerator",
                                title: "冰箱暂时为空",
                                subtitle: "通过手动表单、扫码入库、AI 拍照或小票截图批量添加本周食材、酱料与速食。",
                                actionTitle: "添加第一项食材"
                            ) {
                                openManualAdd(zone: zones.first)
                            }
                            .appContentCard(cornerRadius: AppRadius.zoneCard, padding: AppRadius.zoneCardPadding)
                        } else if displayMode == .grid {
                            fridgeGridContent
                        } else {
                            expiryListContent
                        }
                    }
                    .padding(.horizontal, AppSpacing.screenHorizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 96)
                }

                floatingActionGroup
                    .padding(.trailing, AppSpacing.screenHorizontal)
                    .padding(.bottom, 16)
            }
            .navigationTitle("冰箱")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        withAnimation(.snappy(duration: 0.25)) {
                            displayMode = displayMode == .grid ? .list : .grid
                        }
                    } label: {
                        Label(displayMode == .grid ? "列表" : "网格", systemImage: displayMode == .grid ? "list.bullet" : "square.grid.2x2")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showZoneEditor = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityLabel("编辑温区分格")
                }
            }
            .sheet(isPresented: $showZoneEditor, onDismiss: { reloadData(force: true) }) {
                ZoneEditorSheet()
            }
            .sheet(isPresented: $showConsumablesSheet) {
                NavigationStack {
                    ConsumablesView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("关闭") { showConsumablesSheet = false }
                            }
                        }
                }
            }
            .sheet(item: $editorDraft, onDismiss: { reloadData(force: false) }) { seed in
                ItemEditorSheet(seed: seed, zones: zones)
            }
            .sheet(item: $selectedItemForDetail, onDismiss: { reloadData(force: false) }) { item in
                ItemDetailSheet(item: item, zones: zones) { editing in
                    selectedItemForDetail = nil
                    Task { @MainActor in
                        editorDraft = ItemEditorSeed(editingItem: editing)
                    }
                }
            }
            .sheet(isPresented: $showBarcodeScanner) {
                BarcodeScannerSheet(
                    onResolved: { result in
                        showBarcodeScanner = false
                        Task { @MainActor in
                            editorDraft = ItemEditorSeed(
                                barcodeResult: result,
                                defaultZone: suggestedZone(for: result.itemKind)
                            )
                        }
                    },
                    onManualFallback: { code in
                        showBarcodeScanner = false
                        Task { @MainActor in
                            editorDraft = ItemEditorSeed(
                                presetBarcode: code,
                                defaultZone: zones.first
                            )
                        }
                    },
                    onOfflineOCRFallback: { code, ocr in
                        showBarcodeScanner = false
                        Task { @MainActor in
                            editorDraft = ItemEditorSeed(
                                presetBarcode: code,
                                presetNutrition: ocr,
                                defaultZone: zones.first
                            )
                        }
                    },
                    onVisionFallback: { code in
                        showBarcodeScanner = false
                        Task { @MainActor in
                            visionBarcodeHint = code
                            visionImportMode = .items
                            showVisionImport = true
                        }
                    }
                )
            }
            .sheet(isPresented: $showVisionImport, onDismiss: { reloadData(force: false) }) {
                AIVisionImportSheet(
                    initialMode: visionImportMode,
                    barcodeHint: visionBarcodeHint,
                    zones: zones
                )
            }
            .onAppear {
                reloadData(force: lastLoadedRevision == -1)
                consumePendingIntentIfNeeded()
            }
            .onChange(of: container.dataRevision) { _, _ in
                reloadData(force: true)
            }
            .onChange(of: urgencyFilter) { _, _ in
                recomputeDerived()
            }
            .onChange(of: container.pendingQuickAddTrigger) { _, _ in
                consumePendingIntentIfNeeded()
            }
        }
    }

    private func expiryAlertStrip(dueConsumables: Int) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if expiredCount > 0 || soonCount > 0 {
                    alertCapsule(
                        title: "全部 \(activeItems.count)",
                        tint: .appAccent,
                        selected: urgencyFilter == .all
                    ) {
                        urgencyFilter = .all
                    }
                }

                if expiredCount > 0 {
                    alertCapsule(
                        title: "已过期 \(expiredCount)",
                        tint: .statusUrgent,
                        selected: urgencyFilter == .expired
                    ) {
                        urgencyFilter = urgencyFilter == .expired ? .all : .expired
                    }
                }

                if soonCount > 0 {
                    alertCapsule(
                        title: "3 天内临期 \(soonCount)",
                        tint: .statusSoon,
                        selected: urgencyFilter == .expiringSoon
                    ) {
                        urgencyFilter = urgencyFilter == .expiringSoon ? .all : .expiringSoon
                    }
                }

                if dueConsumables > 0 {
                    alertCapsule(
                        title: "耗材待换 \(dueConsumables)",
                        tint: .statusSoon,
                        selected: false
                    ) {
                        showConsumablesSheet = true
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func alertCapsule(title: String, tint: Color, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(selected ? Color.white : tint)
                    .frame(width: 7, height: 7)
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background(selected ? tint : Color.appSurface, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? Color.clear : Color.appBorderSubtle, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var fridgeGridContent: some View {
        LazyVStack(spacing: AppSpacing.zoneGridGap) {
            ForEach(zoneRows) { row in
                if row.zones.count == 1, let single = row.zones.first {
                    FridgeZoneCard(
                        zone: single,
                        items: itemsByZoneId[single.id] ?? [],
                        isCompactHalfWidth: false,
                        onAddTapped: { openManualAdd(zone: single) },
                        onItemTapped: { selectedItemForDetail = $0 }
                    )
                } else {
                    HStack(alignment: .top, spacing: AppSpacing.zoneGridGap) {
                        ForEach(row.zones, id: \.id) { zone in
                            FridgeZoneCard(
                                zone: zone,
                                items: itemsByZoneId[zone.id] ?? [],
                                isCompactHalfWidth: true,
                                onAddTapped: { openManualAdd(zone: zone) },
                                onItemTapped: { selectedItemForDetail = $0 }
                            )
                        }
                        if row.zones.count == 1 {
                            Spacer(minLength: 0)
                        }
                    }
                }
            }

            if !unassignedItems.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("未分配温区")
                        .font(.headline.weight(.semibold))
                    ForEach(unassignedItems, id: \.id) { item in
                        ExpiryListRow(item: item) {
                            selectedItemForDetail = item
                        }
                    }
                }
                .appContentCard(cornerRadius: AppRadius.zoneCard, padding: AppRadius.zoneCardPadding)
            }
        }
    }

    private var expiryListContent: some View {
        LazyVStack(spacing: AppSpacing.zoneGridGap) {
            ForEach(urgencyGroups) { group in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Circle()
                            .fill(Color.forUrgency(group.urgency))
                            .frame(width: 8, height: 8)
                        Text(group.title)
                            .font(.headline.weight(.semibold))
                        Spacer()
                        Text("\(group.list.count) 项")
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    ForEach(group.list, id: \.id) { item in
                        ExpiryListRow(item: item) {
                            selectedItemForDetail = item
                        }
                    }
                }
                .appContentCard(cornerRadius: AppRadius.zoneCard, padding: AppRadius.zoneCardPadding)
            }
        }
    }

    private var floatingActionGroup: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    showBarcodeScanner = true
                } label: {
                    Image(systemName: "barcode.viewfinder")
                        .font(.system(size: 18, weight: .medium))
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("扫码入库")

                Button {
                    showAddMenuDialog = true
                } label: {
                    Label("入库", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 6)
                        .frame(height: 36)
                }
                .buttonStyle(.glassProminent)
                .tint(Color.appAccent)
                .confirmationDialog("选择入库方式", isPresented: $showAddMenuDialog, titleVisibility: .visible) {
                    Button("手动录入") {
                        openManualAdd(zone: zones.first)
                    }
                    Button("扫码入库") {
                        showBarcodeScanner = true
                    }
                    Button("AI 拍食材 / 营养成分表") {
                        visionBarcodeHint = nil
                        visionImportMode = .items
                        showVisionImport = true
                    }
                    Button("AI 拍小票 / 订单截图批量入库") {
                        visionBarcodeHint = nil
                        visionImportMode = .receipt
                        showVisionImport = true
                    }
                    Button("取消", role: .cancel) {}
                }
            }
        }
    }

    private func suggestedZone(for kind: InventoryItemKind) -> StorageZone? {
        switch kind {
        case .condiment:
            return zones.first(where: { $0.zoneType == .pantry }) ?? zones.first
        case .fresh, .instantMeal:
            return zones.first(where: { $0.zoneType == .chilled }) ?? zones.first
        }
    }

    private func openManualAdd(zone: StorageZone?) {
        editorDraft = ItemEditorSeed(defaultZone: zone)
    }

    private func reloadData(force: Bool) {
        let rev = container.dataRevision
        if !force && rev == lastLoadedRevision {
            return
        }
        lastLoadedRevision = rev
        zones = (try? container.inventory.fetchZones(includeArchived: false)) ?? []
        activeItems = (try? container.inventory.fetchActiveItems()) ?? []
        zoneRows = buildZoneRows(from: zones)
        recomputeDerived()
    }

    private func recomputeDerived() {
        let now = Date()
        let cal = Calendar.current
        var expCount = 0
        var snCount = 0

        var expiredBucket: [InventoryItem] = []
        var urgentBucket: [InventoryItem] = []
        var soonBucket: [InventoryItem] = []
        var freshBucket: [InventoryItem] = []
        var unknownBucket: [InventoryItem] = []
        var byZone: [UUID: [InventoryItem]] = [:]
        var unassigned: [InventoryItem] = []

        for item in activeItems {
            let u = item.urgency(referenceDate: now, calendar: cal)
            if u == .expired { expCount += 1 }
            if u == .urgent || u == .soon { snCount += 1 }

            let include: Bool
            switch urgencyFilter {
            case .all: include = true
            case .expired: include = (u == .expired)
            case .expiringSoon: include = (u == .urgent || u == .soon)
            }
            guard include else { continue }

            if let zoneId = item.zone?.id {
                byZone[zoneId, default: []].append(item)
            } else {
                unassigned.append(item)
            }

            switch u {
            case .expired: expiredBucket.append(item)
            case .urgent: urgentBucket.append(item)
            case .soon: soonBucket.append(item)
            case .fresh: freshBucket.append(item)
            case .unknown: unknownBucket.append(item)
            }
        }

        expiredCount = expCount
        soonCount = snCount
        itemsByZoneId = byZone
        unassignedItems = unassigned

        let candidateGroups: [ExpiryUrgencyGroup] = [
            ExpiryUrgencyGroup(title: "已过期", urgency: .expired, list: expiredBucket),
            ExpiryUrgencyGroup(title: "紧急消耗 · 今明到期", urgency: .urgent, list: urgentBucket),
            ExpiryUrgencyGroup(title: "即将过期 · 2-3 天", urgency: .soon, list: soonBucket),
            ExpiryUrgencyGroup(title: "状态良好", urgency: .fresh, list: freshBucket),
            ExpiryUrgencyGroup(title: "未设保存期限", urgency: .unknown, list: unknownBucket)
        ]
        urgencyGroups = candidateGroups.filter { !$0.list.isEmpty }
    }

    private func consumePendingIntentIfNeeded() {
        if container.pendingQuickAddTrigger {
            container.pendingQuickAddTrigger = false
            showAddMenuDialog = true
        }
    }

    private func buildZoneRows(from list: [StorageZone]) -> [ZoneRowPack] {
        var rows: [ZoneRowPack] = []
        var buffer: [StorageZone] = []

        for zone in list {
            if zone.columnSpan >= 2 {
                if !buffer.isEmpty {
                    rows.append(ZoneRowPack(zones: buffer))
                    buffer.removeAll()
                }
                rows.append(ZoneRowPack(zones: [zone]))
            } else {
                buffer.append(zone)
                if buffer.count == 2 {
                    rows.append(ZoneRowPack(zones: buffer))
                    buffer.removeAll()
                }
            }
        }
        if !buffer.isEmpty {
            rows.append(ZoneRowPack(zones: buffer))
        }
        return rows
    }
}

private struct ZoneRowPack: Identifiable {
    let zones: [StorageZone]
    var id: String { zones.map { $0.id.uuidString }.joined(separator: "-") }
}

private struct FridgeZoneCard: View {
    let zone: StorageZone
    let items: [InventoryItem]
    let isCompactHalfWidth: Bool
    let onAddTapped: () -> Void
    let onItemTapped: (InventoryItem) -> Void

    private var gridColumns: [GridItem] {
        let count = isCompactHalfWidth ? 2 : 3
        return Array(repeating: GridItem(.flexible(), spacing: AppSpacing.tileGridGap), count: count)
    }

    private var minBodyHeight: CGFloat {
        CGFloat(zone.heightWeight) * 96
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isCompactHalfWidth {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Image(systemName: zone.iconName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.forZoneType(zone.zoneType))
                        Text(zone.name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .layoutPriority(1)
                        Spacer(minLength: 4)
                        Button(action: onAddTapped) {
                            Image(systemName: "plus.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(Color.appAccent)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("向\(zone.name)添加食材")
                    }
                    HStack(spacing: 4) {
                        Text(zone.temperatureLabel)
                            .monospacedDigit()
                            .lineLimit(1)
                        Text("·")
                        Text("\(items.count) 项")
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: zone.iconName)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.forZoneType(zone.zoneType))
                    Text(zone.name)
                        .font(.headline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 6)
                    Text(zone.temperatureLabel)
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text("· \(items.count)")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    Button(action: onAddTapped) {
                        Image(systemName: "plus.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(Color.appAccent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("向\(zone.name)添加食材")
                }
            }

            if items.isEmpty {
                Button(action: onAddTapped) {
                    VStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text("轻点入库")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: max(68, minBodyHeight * 0.72))
                    .appConcentricTile(minimumRadius: AppRadius.zoneTileMinimum)
                }
                .buttonStyle(.plain)
            } else {
                LazyVGrid(columns: gridColumns, spacing: AppSpacing.tileGridGap) {
                    ForEach(items, id: \.id) { item in
                        IngredientGridTile(item: item, compact: isCompactHalfWidth) {
                            onItemTapped(item)
                        }
                    }
                }
                .frame(minHeight: minBodyHeight * 0.55, alignment: .top)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .appContentCard(
            cornerRadius: AppRadius.zoneCard,
            padding: AppRadius.zoneCardPadding,
            fill: .appSurface
        )
    }
}

private struct IngredientGridTile: View {
    let item: InventoryItem
    let compact: Bool
    let action: () -> Void

    var body: some View {
        let urgency = item.urgency()
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    IngredientCoverView(
                        coverFileName: item.coverFileName,
                        coverStyle: item.coverStyle,
                        bowlTemplate: item.bowlTemplate,
                        itemKind: item.itemKind,
                        foodGroup: item.foodGroup,
                        size: compact ? 44 : 54
                    )

                    if urgency == .expired || urgency == .urgent || urgency == .soon {
                        Circle()
                            .fill(Color.forUrgency(urgency))
                            .frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Color.appSurfaceSecondary, lineWidth: 1.5))
                            .offset(x: 1, y: -1)
                    }
                }

                Text(item.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if item.measureMode == .fuzzyLevel {
                    FuzzyLevelBar(level: item.fuzzyLevel)
                        .padding(.horizontal, 6)
                } else {
                    Text(item.formattedAmount)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if item.expiryAt != nil {
                    Text(item.expiryBadgeText())
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(urgency == .fresh ? Color.secondary : Color.forUrgency(urgency))
                        .lineLimit(1)
                } else {
                    Text("未设期限")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .appConcentricTile(minimumRadius: AppRadius.zoneTileMinimum)
        }
        .buttonStyle(.plain)
    }
}

private struct ExpiryListRow: View {
    let item: InventoryItem
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IngredientCoverView(
                    coverFileName: item.coverFileName,
                    coverStyle: item.coverStyle,
                    bowlTemplate: item.bowlTemplate,
                    itemKind: item.itemKind,
                    foodGroup: item.foodGroup,
                    size: 46
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if item.isOpened {
                            Text("已开封")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Color.appSurface, in: Capsule())
                        }
                    }
                    HStack(spacing: 8) {
                        Text(item.zone?.name ?? "未分区")
                        Text("·")
                        Text(item.formattedAmount)
                            .monospacedDigit()
                        if item.kcal > 0 {
                            Text("·")
                            Text("\(Int(item.kcal.rounded())) kcal")
                                .monospacedDigit()
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }

                Spacer(minLength: 6)

                ExpiryPillBadge(text: item.expiryBadgeText(), urgency: item.urgency())
            }
            .padding(10)
            .appConcentricTile(minimumRadius: AppRadius.zoneTileMinimum)
        }
        .buttonStyle(.plain)
    }
}

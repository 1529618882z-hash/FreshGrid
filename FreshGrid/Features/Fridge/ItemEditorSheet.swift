import PhotosUI
import SwiftUI
import UIKit

struct ItemEditorSeed: Identifiable {
    let id = UUID()
    var editingItem: InventoryItem? = nil
    var barcodeResult: BarcodeLookupResult? = nil
    var presetBarcode: String? = nil
    var presetNutrition: OfflineNutritionOCRResult? = nil
    var presetName: String? = nil
    var presetQuantity: Double? = nil
    var presetUnit: MeasurementUnit? = nil
    var defaultZone: StorageZone? = nil
}

struct ItemEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let seed: ItemEditorSeed
    let zones: [StorageZone]

    @State private var name: String = ""
    @State private var brand: String = ""
    @State private var foodGroup: FoodCategoryGroup = .vegetable
    @State private var itemKind: InventoryItemKind = .fresh
    @State private var categoryTag: String = "other"
    @State private var selectedZoneId: UUID? = nil

    @State private var measureMode: MeasureMode = .exact
    @State private var quantityText: String = "1"
    @State private var unit: MeasurementUnit = .gram
    @State private var fuzzyLevel: FuzzyRemainingLevel = .full
    @State private var remainingPercent: Double = 100

    @State private var isOpened: Bool = false
    @State private var hasExpiryDate: Bool = true
    @State private var expiryDate: Date = Date()
    @State private var lastAutoExpiryDate: Date? = nil
    @State private var expirySource: ExpirySource = .ruleTable
    @State private var suggestedDaysNote: String = ""
    @State private var pendingRecalcDays: Int? = nil
    @State private var showRecalcAlert = false
    @State private var isEstimatingAIExpiry = false
    @State private var isEstimatingAINutrition = false
    @State private var aiErrorMessage: String? = nil

    @State private var nutritionBasis: NutritionBasis = .per100g
    @State private var kcalText: String = ""
    @State private var proteinText: String = ""
    @State private var carbsText: String = ""
    @State private var fatText: String = ""
    @State private var hasManualNutritionOverride: Bool = false
    @State private var isApplyingAutoNutrition: Bool = false
    @State private var matchedRuleName: String? = nil

    // Offline nutrition table OCR
    @State private var ocrPhotoItem: PhotosPickerItem? = nil
    @State private var showOCRCamera = false
    @State private var isRunningOCR = false
    @State private var ocrNotice: String? = nil

    @State private var totalPriceText: String = ""
    @State private var barcodeText: String = ""
    @State private var barcodeSource: BarcodeSource = .localHistory
    @State private var notes: String = ""

    // Cover & Vision cutout state
    @State private var coverStyle: CoverStyle = .symbol
    @State private var bowlTemplate: BowlTemplate = .ceramicWhite
    @State private var photoPickerItem: PhotosPickerItem? = nil
    @State private var showCameraPicker = false
    @State private var rawPickedImageData: Data? = nil
    @State private var processedImageData: Data? = nil
    @State private var previewImage: UIImage? = nil
    @State private var existingCoverFileName: String? = nil
    @State private var isProcessingCutout = false
    @State private var cutoutStatusNote: String? = nil

    // Lifecycle & programmatic update guards to prevent false onChange alerts
    @State private var isPopulating: Bool = true
    @State private var isApplyingRuleGroup: Bool = false
    @State private var lastObservedZoneType: StorageZoneType = .chilled
    @State private var lastObservedOpened: Bool = false
    @State private var didRunInitialSetup: Bool = false

    private var selectedZone: StorageZone? {
        zones.first(where: { $0.id == selectedZoneId }) ?? zones.first
    }

    private var nameSuggestions: [ShelfLifeRule] {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let hits = ShelfLifeCalculator.searchSuggestions(query: trimmed, rules: container.shelfLifeRules, limit: 6)
        // Hide bar if user already selected exact single display name match
        if hits.count == 1 && hits[0].displayName.caseInsensitiveCompare(trimmed) == .orderedSame {
            return []
        }
        return hits
    }

    var body: some View {
        NavigationStack {
            Form {
                coverSection
                basicInfoSection
                measurementSection
                expirySection
                nutritionSection
                priceAndMetaSection
            }
            .navigationTitle(seed.editingItem == nil ? "新增库存" : "编辑库存")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { saveItem() }
                        .fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear(perform: populateInitialValues)
            .onChange(of: photoPickerItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self) {
                        await handlePickedPhotoData(data)
                    }
                }
            }
            .onChange(of: ocrPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self) {
                        await runOfflineNutritionOCR(data)
                    }
                }
            }
            .sheet(isPresented: $showCameraPicker) {
                CameraImagePicker { data in
                    Task { await handlePickedPhotoData(data) }
                }
            }
            .sheet(isPresented: $showOCRCamera) {
                CameraImagePicker { data in
                    Task { await runOfflineNutritionOCR(data) }
                }
            }
            .alert("重新计算保质期", isPresented: $showRecalcAlert) {
                Button("按新条件更新") {
                    if let days = pendingRecalcDays {
                        hasExpiryDate = true
                        setAutoExpiryDate(ShelfLifeCalculator.suggestedExpiryDate(days: days), source: .ruleTable)
                        suggestedDaysNote = "已按新条件重算：建议 \(days) 天"
                    }
                    pendingRecalcDays = nil
                }
                Button("保留当前日期", role: .cancel) {
                    pendingRecalcDays = nil
                }
            } message: {
                if let days = pendingRecalcDays {
                    Text("温区或开封状态已变化，按本地规则建议保存 \(days) 天。是否同步更新过期日期？")
                }
            }
            .alert("AI 估算失败", isPresented: Binding(
                get: { aiErrorMessage != nil },
                set: { if !$0 { aiErrorMessage = nil } }
            )) {
                Button("确定", role: .cancel) { aiErrorMessage = nil }
            } message: {
                Text(aiErrorMessage ?? "")
            }
        }
    }

    private var coverSection: some View {
        Section("食材封面") {
            VStack(spacing: 14) {
                ZStack {
                    IngredientCoverView(
                        image: previewImage,
                        coverFileName: existingCoverFileName,
                        coverStyle: coverStyle,
                        bowlTemplate: bowlTemplate,
                        itemKind: itemKind,
                        foodGroup: foodGroup,
                        size: 96
                    )
                    if isProcessingCutout {
                        Circle()
                            .fill(Color.black.opacity(0.35))
                            .frame(width: 96, height: 96)
                        ProgressView()
                            .tint(.white)
                    }
                }

                HStack(spacing: 12) {
                    PhotosPicker(selection: $photoPickerItem, matching: .images) {
                        Label("相册选图", systemImage: "photo")
                            .font(.footnote.weight(.medium))
                    }
                    .buttonStyle(.bordered)

                    if CameraImagePicker.isCameraAvailable {
                        Button {
                            showCameraPicker = true
                        } label: {
                            Label("拍照抠图", systemImage: "camera")
                                .font(.footnote.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                    }

                    if previewImage != nil || existingCoverFileName != nil {
                        Button(role: .destructive) {
                            rawPickedImageData = nil
                            processedImageData = nil
                            previewImage = nil
                            existingCoverFileName = nil
                            coverStyle = .symbol
                            cutoutStatusNote = nil
                        } label: {
                            Image(systemName: "trash")
                                .font(.footnote)
                        }
                        .buttonStyle(.bordered)
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(CoverStyle.phase1Cases) { style in
                            let enabled = style == .symbol || previewImage != nil || existingCoverFileName != nil
                            SelectableCapsuleChip(
                                title: style.title,
                                isSelected: coverStyle == style
                            ) {
                                guard enabled else { return }
                                coverStyle = style
                                if (style == .cutoutCircle || style == .cutoutBowl),
                                   let raw = rawPickedImageData,
                                   processedImageData == nil {
                                    Task { await runCutout(on: raw) }
                                } else if style == .circlePhoto, let raw = rawPickedImageData {
                                    previewImage = UIImage(data: raw)
                                } else if (style == .cutoutCircle || style == .cutoutBowl), let cut = processedImageData {
                                    previewImage = UIImage(data: cut)
                                }
                            }
                            .opacity(enabled ? 1 : 0.45)
                        }
                    }
                }

                if coverStyle == .cutoutBowl {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(BowlTemplate.allCases) { tpl in
                                SelectableCapsuleChip(
                                    title: tpl.title,
                                    isSelected: bowlTemplate == tpl
                                ) {
                                    bowlTemplate = tpl
                                }
                            }
                        }
                    }
                }

                if let cutoutStatusNote {
                    Text(cutoutStatusNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
    }

    private var basicInfoSection: some View {
        Section("基本信息") {
            TextField("名称，如 牛腩 / 三文鱼 / 西兰花 / 生抽", text: $name)
                .onChange(of: name) { _, newValue in
                    guard !isPopulating else { return }
                    applyRuleSuggestion(forName: newValue, syncNutrition: true, syncCategory: true)
                }

            if !nameSuggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(nameSuggestions) { rule in
                            Button {
                                pickSuggestion(rule)
                            } label: {
                                HStack(spacing: 4) {
                                    Text(rule.displayName)
                                        .font(.caption.weight(.medium))
                                    if let kcal = rule.defaultKcalPer100g {
                                        Text("\(Int(kcal.rounded()))")
                                            .font(.caption2)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    rule.categoryTag == categoryTag ? Color.appAccentSoft : Color.appSurfaceSecondary,
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            TextField("品牌（选填）", text: $brand)

            Picker("食材分类", selection: $foodGroup) {
                ForEach(FoodCategoryGroup.allCases) { group in
                    Label(group.title, systemImage: group.iconName).tag(group)
                }
            }
            .onChange(of: foodGroup) { _, newGroup in
                guard !isPopulating, !isApplyingRuleGroup else { return }
                let oldKind = itemKind
                itemKind = newGroup.itemKind
                if seed.editingItem == nil && oldKind != itemKind {
                    measureMode = itemKind.defaultMeasureMode
                    unit = itemKind.defaultUnit
                }
                if seed.editingItem == nil {
                    applyRuleSuggestion(forName: name, syncNutrition: false, syncCategory: false)
                }
            }

            Picker("存放温区", selection: $selectedZoneId) {
                ForEach(zones, id: \.id) { zone in
                    Text("\(zone.name) · \(zone.temperatureLabel)").tag(Optional(zone.id))
                }
            }
            .onChange(of: selectedZoneId) { _, _ in
                guard !isPopulating else { return }
                handleStorageConditionChanged()
            }
        }
    }

    private var measurementSection: some View {
        Section("余量与计量") {
            Picker("计量模式", selection: $measureMode) {
                ForEach(MeasureMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            switch measureMode {
            case .exact:
                HStack {
                    TextField("数量", text: $quantityText)
                        .keyboardType(.decimalPad)
                        .monospacedDigit()
                    Picker("单位", selection: $unit) {
                        ForEach(MeasurementUnit.allCases) { u in
                            Text(u.displaySymbol).tag(u)
                        }
                    }
                    .labelsHidden()
                }
            case .fuzzyLevel:
                Picker("剩余档位", selection: $fuzzyLevel) {
                    ForEach(FuzzyRemainingLevel.allCases) { level in
                        Text(level.title).tag(level)
                    }
                }
                .pickerStyle(.segmented)
            case .percentage:
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("剩余比例")
                        Spacer()
                        Text("\(Int(remainingPercent.rounded()))%")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Color.appAccent)
                    }
                    Slider(value: $remainingPercent, in: 0...100, step: 5)
                        .tint(Color.appAccent)
                }
            }
        }
    }

    private var expirySection: some View {
        Section {
            Toggle("已开封", isOn: $isOpened)
                .onChange(of: isOpened) { _, _ in
                    guard !isPopulating else { return }
                    handleStorageConditionChanged()
                }

            Toggle("设置保存期限提醒", isOn: $hasExpiryDate)

            if hasExpiryDate {
                DatePicker("过期日期", selection: $expiryDate, displayedComponents: .date)
                    .onChange(of: expiryDate) { _, newValue in
                        guard !isPopulating else { return }
                        if let auto = lastAutoExpiryDate,
                           Calendar.current.isDate(newValue, inSameDayAs: auto) {
                            return
                        }
                        expirySource = .manual
                    }

                HStack {
                    Text("来源：\(expirySource.title)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let days = ShelfLifeCalculator.daysRemaining(expiryAt: expiryDate) {
                        ExpiryPillBadge(
                            text: days < 0 ? "过期 \(-days) 天" : (days == 0 ? "今日到期" : "剩 \(days) 天"),
                            urgency: ShelfLifeCalculator.urgency(expiryAt: expiryDate)
                        )
                    }
                }

                HStack(spacing: 12) {
                    Button("套用规则建议") {
                        applyRuleSuggestion(forName: name, syncNutrition: false, syncCategory: false, forceUpdateDate: true)
                    }
                    .font(.footnote.weight(.medium))
                    .buttonStyle(.bordered)

                    if container.currentAIConfiguration().isConfigured {
                        Button {
                            Task { await estimateWithAI() }
                        } label: {
                            if isEstimatingAIExpiry {
                                ProgressView().controlSize(.small)
                            } else {
                                Label("AI 估算天数", systemImage: "sparkles")
                                    .font(.footnote.weight(.medium))
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(isEstimatingAIExpiry || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        } header: {
            Text("保质期与提醒")
        } footer: {
            if !suggestedDaysNote.isEmpty {
                Text(suggestedDaysNote)
            }
        }
    }

    private var nutritionSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if container.currentAIConfiguration().isConfigured {
                        Button {
                            Task { await estimateNutritionWithAI() }
                        } label: {
                            if isEstimatingAINutrition {
                                HStack(spacing: 4) {
                                    ProgressView().controlSize(.mini)
                                    Text("查询中")
                                }
                                .font(.caption.weight(.semibold))
                            } else {
                                Label("AI 查热量", systemImage: "sparkles")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.appAccent)
                        .disabled(isEstimatingAINutrition || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    PhotosPicker(selection: $ocrPhotoItem, matching: .images) {
                        Label("离线扫营养表", systemImage: "text.viewfinder")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)

                    if CameraImagePicker.isCameraAvailable {
                        Button {
                            showOCRCamera = true
                        } label: {
                            Label("拍营养表", systemImage: "camera.viewfinder")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                    }

                    if isRunningOCR {
                        ProgressView().controlSize(.small)
                    } else if hasManualNutritionOverride,
                              ShelfLifeCalculator.matchRule(name: name, categoryTag: nil, rules: container.shelfLifeRules) != nil {
                        Button("恢复参考值") {
                            hasManualNutritionOverride = false
                            applyRuleSuggestion(forName: name, syncNutrition: true, syncCategory: false)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.appAccent)
                    }
                }
                .padding(.vertical, 2)
            }

            if let ocrNotice {
                Text(ocrNotice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Picker("营养基准", selection: $nutritionBasis) {
                ForEach(NutritionBasis.allCases) { basis in
                    Text(basis.title).tag(basis)
                }
            }

            nutritionInputRow(title: "热量", text: $kcalText, unit: "kcal")
            nutritionInputRow(title: "蛋白质", text: $proteinText, unit: "g")
            nutritionInputRow(title: "碳水化合物", text: $carbsText, unit: "g")
            nutritionInputRow(title: "脂肪", text: $fatText, unit: "g")
        } header: {
            HStack {
                Text("热量与营养参考")
                Spacer()
                if let matchedRuleName, !hasManualNutritionOverride {
                    Text("已匹配 \(matchedRuleName)")
                        .font(.caption2)
                        .foregroundStyle(Color.appAccent)
                }
            }
        } footer: {
            Text("已内置 \(container.shelfLifeRules.count) 种常见食材参考营养值，修改或删除名称时会自动刷新；离线扫营养表无需 AI Key 且自动将千焦换算为千卡。")
        }
    }

    private func nutritionInputRow(title: String, text: Binding<String>, unit: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 90)
                .onChange(of: text.wrappedValue) { _, _ in
                    guard !isPopulating, !isApplyingAutoNutrition else { return }
                    let allBlank = kcalText.isEmpty && proteinText.isEmpty && carbsText.isEmpty && fatText.isEmpty
                    hasManualNutritionOverride = !allBlank
                }
            Text(unit).foregroundStyle(.secondary)
        }
    }

    private var priceAndMetaSection: some View {
        Section("价格与备注") {
            HStack {
                Text("购入价格")
                Spacer()
                Text("¥").foregroundStyle(.secondary)
                TextField("选填", text: $totalPriceText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 100)
            }
            TextField("商品条形码（选填）", text: $barcodeText)
                .keyboardType(.asciiCapableNumberPad)
                .monospacedDigit()
            TextField("备注，如 产地 / 分装份数", text: $notes, axis: .vertical)
                .lineLimit(2...4)
        }
    }

    private func populateInitialValues() {
        guard !didRunInitialSetup else { return }
        didRunInitialSetup = true
        isPopulating = true

        if let item = seed.editingItem {
            name = item.name
            brand = item.brand ?? ""
            foodGroup = item.foodGroup
            itemKind = item.itemKind
            categoryTag = item.categoryTag
            selectedZoneId = item.zone?.id ?? zones.first?.id
            measureMode = item.measureMode
            quantityText = formatNumber(item.quantity)
            unit = item.unit
            fuzzyLevel = item.fuzzyLevel
            remainingPercent = Double(item.remainingPercent)
            isOpened = item.isOpened
            hasExpiryDate = item.expiryAt != nil
            expiryDate = item.expiryAt ?? Date()
            lastAutoExpiryDate = item.expirySource == .ruleTable ? item.expiryAt : nil
            expirySource = item.expirySource
            nutritionBasis = item.nutritionBasis
            setAutoNutritionTexts(
                kcal: item.kcal > 0 ? item.kcal : nil,
                protein: item.proteinG > 0 ? item.proteinG : nil,
                carbs: item.carbsG > 0 ? item.carbsG : nil,
                fat: item.fatG > 0 ? item.fatG : nil
            )
            hasManualNutritionOverride = (item.kcal > 0 || item.proteinG > 0 || item.carbsG > 0 || item.fatG > 0)
            if let price = item.totalPrice ?? item.unitPrice {
                totalPriceText = formatNumber(price)
            }
            barcodeText = item.barcode ?? ""
            notes = item.notes
            coverStyle = item.coverStyle
            bowlTemplate = item.bowlTemplate
            existingCoverFileName = item.coverFileName
        } else if let result = seed.barcodeResult {
            name = result.name
            brand = result.brand ?? ""
            let matched = ShelfLifeCalculator.matchRule(name: result.name, categoryTag: result.categoryTag, rules: container.shelfLifeRules)
            foodGroup = matched?.resolvedFoodGroup ?? FoodCategoryGroup.defaultGroup(for: result.itemKind)
            itemKind = result.itemKind
            categoryTag = matched?.categoryTag ?? result.categoryTag
            selectedZoneId = seed.defaultZone?.id ?? zones.first?.id
            measureMode = result.itemKind.defaultMeasureMode
            quantityText = formatNumber(result.defaultQuantity)
            unit = result.defaultUnit
            nutritionBasis = result.nutritionBasis
            if result.nutrition.kcal > 0 || result.nutrition.proteinG > 0 {
                setAutoNutritionTexts(
                    kcal: result.nutrition.kcal > 0 ? result.nutrition.kcal : nil,
                    protein: result.nutrition.proteinG > 0 ? result.nutrition.proteinG : nil,
                    carbs: result.nutrition.carbsG > 0 ? result.nutrition.carbsG : nil,
                    fat: result.nutrition.fatG > 0 ? result.nutrition.fatG : nil
                )
                hasManualNutritionOverride = true
            } else if let matched {
                applyRuleNutrition(matched)
                hasManualNutritionOverride = false
            }
            if let price = result.lastKnownPrice { totalPriceText = formatNumber(price) }
            barcodeText = result.barcode
            barcodeSource = result.source

            if let days = result.defaultShelfLifeDays, days > 0 {
                setAutoExpiryDate(ShelfLifeCalculator.suggestedExpiryDate(days: days), source: .packageLabel)
                suggestedDaysNote = "来自 \(result.source.title)：默认 \(days) 天"
            } else {
                applyRuleSuggestion(forName: result.name, syncNutrition: false, syncCategory: false, forceUpdateDate: true)
            }
        } else {
            selectedZoneId = seed.defaultZone?.id ?? zones.first?.id
            barcodeText = seed.presetBarcode ?? ""
            let zoneType = selectedZone?.zoneType ?? .chilled
            if zoneType == .pantry {
                foodGroup = .condiment
                itemKind = .condiment
                measureMode = .fuzzyLevel
            } else if zoneType == .frozen {
                foodGroup = .frozenFood
                itemKind = .instantMeal
            } else if zoneType == .softFreeze {
                foodGroup = .meat
                itemKind = .fresh
            }
            if let ocr = seed.presetNutrition, ocr.matchedFieldCount > 0 {
                nutritionBasis = ocr.basis
                setAutoNutritionTexts(
                    kcal: ocr.nutrition.kcal > 0 ? ocr.nutrition.kcal : nil,
                    protein: ocr.nutrition.proteinG > 0 ? ocr.nutrition.proteinG : nil,
                    carbs: ocr.nutrition.carbsG > 0 ? ocr.nutrition.carbsG : nil,
                    fat: ocr.nutrition.fatG > 0 ? ocr.nutrition.fatG : nil
                )
                hasManualNutritionOverride = true
                ocrNotice = "已从营养成分表离线识别 \(ocr.matchedFieldCount) 项数据"
            }
            let defaultDays = ShelfLifeCalculator.fallbackDays(itemKind: itemKind, zoneType: zoneType, isOpened: false)
            setAutoExpiryDate(ShelfLifeCalculator.suggestedExpiryDate(days: defaultDays), source: .ruleTable)
            suggestedDaysNote = "输入名称后自动匹配 \(container.shelfLifeRules.count) 种常见食材保质期与热量"

            if let presetName = seed.presetName?.trimmingCharacters(in: .whitespacesAndNewlines),
               !presetName.isEmpty {
                name = presetName
                applyRuleSuggestion(forName: presetName, syncNutrition: true, syncCategory: true, forceUpdateDate: true)
            }
            if let presetQty = seed.presetQuantity, presetQty > 0 {
                measureMode = .exact
                quantityText = formatNumber(presetQty)
            }
            if let presetUnit = seed.presetUnit {
                unit = presetUnit
            }
        }

        lastObservedZoneType = selectedZone?.zoneType ?? .chilled
        lastObservedOpened = isOpened

        // Release guard on next MainActor turn so SwiftUI's initial onChange ticks never trigger false alerts
        Task { @MainActor in
            isPopulating = false
        }
    }

    private func pickSuggestion(_ rule: ShelfLifeRule) {
        hasManualNutritionOverride = false
        name = rule.displayName
        applyMatchedRule(rule, syncNutrition: true, syncCategory: true, forceUpdateDate: expirySource == .ruleTable)
    }

    private func handleStorageConditionChanged() {
        let newZoneType = selectedZone?.zoneType ?? .chilled
        let changed = (newZoneType != lastObservedZoneType) || (isOpened != lastObservedOpened)
        guard changed else { return }
        lastObservedZoneType = newZoneType
        lastObservedOpened = isOpened

        let suggestion = ShelfLifeCalculator.suggestedDays(
            name: name,
            categoryTag: categoryTag,
            itemKind: itemKind,
            zoneType: newZoneType,
            isOpened: isOpened,
            rules: container.shelfLifeRules
        )

        // Only prompt with a modal confirmation when editing an existing saved item
        if seed.editingItem != nil {
            pendingRecalcDays = suggestion.days
            showRecalcAlert = true
        } else if expirySource == .ruleTable {
            setAutoExpiryDate(ShelfLifeCalculator.suggestedExpiryDate(days: suggestion.days), source: .ruleTable)
            suggestedDaysNote = "已按\(newZoneType.title)与\(isOpened ? "已开封" : "未开封")更新：建议 \(suggestion.days) 天"
        }
    }

    private func applyRuleSuggestion(
        forName text: String,
        syncNutrition: Bool,
        syncCategory: Bool,
        forceUpdateDate: Bool = false
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let zoneType = selectedZone?.zoneType ?? .chilled

        if trimmed.isEmpty {
            categoryTag = "other"
            matchedRuleName = nil
            if syncNutrition && !hasManualNutritionOverride {
                setAutoNutritionTexts(kcal: nil, protein: nil, carbs: nil, fat: nil)
            }
            let fallback = ShelfLifeCalculator.fallbackDays(itemKind: itemKind, zoneType: zoneType, isOpened: isOpened)
            if expirySource == .ruleTable {
                setAutoExpiryDate(ShelfLifeCalculator.suggestedExpiryDate(days: fallback), source: .ruleTable)
            }
            suggestedDaysNote = "输入名称后自动匹配 \(container.shelfLifeRules.count) 种常见食材保质期与热量"
            return
        }

        if let rule = ShelfLifeCalculator.matchRule(name: trimmed, categoryTag: nil, rules: container.shelfLifeRules) {
            applyMatchedRule(rule, syncNutrition: syncNutrition, syncCategory: syncCategory, forceUpdateDate: forceUpdateDate)
        } else {
            categoryTag = "other"
            matchedRuleName = nil
            // Clear stale auto-filled nutrition when user replaces text with an unrecognized food
            if syncNutrition && !hasManualNutritionOverride {
                setAutoNutritionTexts(kcal: nil, protein: nil, carbs: nil, fat: nil)
            }
            let fallback = ShelfLifeCalculator.fallbackDays(itemKind: itemKind, zoneType: zoneType, isOpened: isOpened)
            if forceUpdateDate || expirySource == .ruleTable {
                setAutoExpiryDate(ShelfLifeCalculator.suggestedExpiryDate(days: fallback), source: .ruleTable)
            }
            suggestedDaysNote = "未命中本地细目，按\(foodGroup.title)默认值建议 \(fallback) 天"
        }
    }

    private func applyMatchedRule(
        _ rule: ShelfLifeRule,
        syncNutrition: Bool,
        syncCategory: Bool,
        forceUpdateDate: Bool
    ) {
        let zoneType = selectedZone?.zoneType ?? .chilled
        categoryTag = rule.categoryTag
        matchedRuleName = rule.displayName

        if syncCategory && seed.editingItem == nil {
            let newGroup = rule.resolvedFoodGroup
            let oldKind = itemKind
            isApplyingRuleGroup = true
            foodGroup = newGroup
            itemKind = rule.resolvedItemKind
            if oldKind != itemKind {
                measureMode = itemKind.defaultMeasureMode
            }
            if let unitHint = rule.defaultUnitHint {
                unit = MeasurementUnit.parseFlexible(unitHint)
            }
            Task { @MainActor in
                isApplyingRuleGroup = false
            }
        }

        if syncNutrition && !hasManualNutritionOverride {
            applyRuleNutrition(rule)
        }

        let days = rule.days(for: zoneType, isOpened: isOpened)
            ?? ShelfLifeCalculator.fallbackDays(itemKind: itemKind, zoneType: zoneType, isOpened: isOpened)
        if forceUpdateDate || expirySource == .ruleTable {
            setAutoExpiryDate(ShelfLifeCalculator.suggestedExpiryDate(days: days), source: .ruleTable)
        }
        suggestedDaysNote = "命中「\(rule.displayName)」：\(zoneType.title)\(isOpened ? "已开封" : "未开封")建议 \(days) 天"
    }

    private func applyRuleNutrition(_ rule: ShelfLifeRule) {
        nutritionBasis = rule.resolvedNutritionBasis
        setAutoNutritionTexts(
            kcal: rule.defaultKcalPer100g,
            protein: rule.defaultProteinPer100g,
            carbs: rule.defaultCarbsPer100g,
            fat: rule.defaultFatPer100g
        )
    }

    private func setAutoNutritionTexts(kcal: Double?, protein: Double?, carbs: Double?, fat: Double?) {
        isApplyingAutoNutrition = true
        kcalText = kcal.map { formatNumber($0) } ?? ""
        proteinText = protein.map { formatNumber($0) } ?? ""
        carbsText = carbs.map { formatNumber($0) } ?? ""
        fatText = fat.map { formatNumber($0) } ?? ""
        Task { @MainActor in
            isApplyingAutoNutrition = false
        }
    }

    private func setAutoExpiryDate(_ date: Date, source: ExpirySource) {
        lastAutoExpiryDate = date
        expiryDate = date
        expirySource = source
    }

    private func runOfflineNutritionOCR(_ imageData: Data) async {
        isRunningOCR = true
        ocrNotice = "正在端侧识别营养成分表..."
        defer { isRunningOCR = false }

        let result = await OfflineNutritionOCRService.extractNutrition(from: imageData)
        if result.matchedFieldCount > 0 {
            nutritionBasis = result.basis
            setAutoNutritionTexts(
                kcal: result.nutrition.kcal > 0 ? result.nutrition.kcal : nil,
                protein: result.nutrition.proteinG > 0 ? result.nutrition.proteinG : nil,
                carbs: result.nutrition.carbsG > 0 ? result.nutrition.carbsG : nil,
                fat: result.nutrition.fatG > 0 ? result.nutrition.fatG : nil
            )
            hasManualNutritionOverride = true
            ocrNotice = "离线识别成功，已提取 \(result.matchedFieldCount) 项营养数值，请核对。"
        } else {
            ocrNotice = "未能清晰识别营养成分表数字，请拉近对焦后重试或手动填写。"
        }
    }

    private func estimateWithAI() async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isEstimatingAIExpiry = true
        defer { isEstimatingAIExpiry = false }
        do {
            let days = try await container.aiService.estimateShelfLifeDays(
                name: trimmed,
                itemKind: itemKind,
                zoneType: selectedZone?.zoneType ?? .chilled,
                isOpened: isOpened
            )
            hasExpiryDate = true
            setAutoExpiryDate(ShelfLifeCalculator.suggestedExpiryDate(days: days), source: .aiEstimate)
            suggestedDaysNote = "AI 估算建议保存 \(days) 天"
        } catch {
            aiErrorMessage = error.localizedDescription
        }
    }

    private func estimateNutritionWithAI() async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isEstimatingAINutrition = true
        defer { isEstimatingAINutrition = false }
        do {
            let info = try await container.aiService.estimateFoodNutrition(
                name: trimmed,
                foodGroup: foodGroup,
                zoneType: selectedZone?.zoneType ?? .chilled,
                isOpened: isOpened
            )
            nutritionBasis = info.basis
            setAutoNutritionTexts(
                kcal: info.nutrition.kcal,
                protein: info.nutrition.proteinG,
                carbs: info.nutrition.carbsG,
                fat: info.nutrition.fatG
            )
            hasManualNutritionOverride = true
            if seed.editingItem == nil && matchedRuleName == nil {
                isApplyingRuleGroup = true
                foodGroup = info.suggestedFoodGroup
                itemKind = info.suggestedFoodGroup.itemKind
                Task { @MainActor in isApplyingRuleGroup = false }
            }
            if let days = info.suggestedShelfLifeDays, days > 0, expirySource == .ruleTable {
                hasExpiryDate = true
                setAutoExpiryDate(ShelfLifeCalculator.suggestedExpiryDate(days: days), source: .aiEstimate)
                suggestedDaysNote = "AI 估算建议保存 \(days) 天"
            }
            let noteSuffix = (info.note?.isEmpty == false) ? "（\(info.note!)）" : ""
            ocrNotice = "AI 已估算\(info.basis.title)营养：\(Int(info.nutrition.kcal.rounded())) kcal\(noteSuffix)"
        } catch {
            aiErrorMessage = error.localizedDescription
        }
    }

    private func handlePickedPhotoData(_ data: Data) async {
        rawPickedImageData = data
        processedImageData = nil
        previewImage = UIImage(data: data)
        await runCutout(on: data)
    }

    private func runCutout(on rawData: Data) async {
        isProcessingCutout = true
        defer { isProcessingCutout = false }
        let outcome = await container.cutoutService.generateCutoutPNG(from: rawData)
        processedImageData = outcome.data
        previewImage = UIImage(data: outcome.data)
        if outcome.usedForegroundMask {
            if coverStyle == .symbol || coverStyle == .circlePhoto {
                coverStyle = .cutoutBowl
            }
            cutoutStatusNote = "已完成端侧主体前景抠图，可切换圆形或碗缘模板。"
        } else {
            coverStyle = .circlePhoto
            cutoutStatusNote = "未检测到明显前景或当前为模拟器环境，已自动降级为居中圆形裁剪。"
        }
    }

    private func saveItem() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let parsedQty = max(0, Double(quantityText.replacingOccurrences(of: ",", with: ".")) ?? 1.0)
        let nutrition = NutritionSnapshot(
            kcal: Double(kcalText) ?? 0,
            proteinG: Double(proteinText) ?? 0,
            carbsG: Double(carbsText) ?? 0,
            fatG: Double(fatText) ?? 0
        )
        let parsedPrice = Double(totalPriceText.replacingOccurrences(of: ",", with: "."))
        let cleanedBarcode = barcodeText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedBrand = brand.trimmingCharacters(in: .whitespacesAndNewlines)

        var finalCoverName = existingCoverFileName
        if coverStyle == .symbol {
            if let old = seed.editingItem?.coverFileName {
                container.mediaStore.deleteFile(named: old)
            }
            finalCoverName = nil
        } else if coverStyle == .circlePhoto, let raw = rawPickedImageData {
            let jpeg = ImageCompressor.compressedJPEGData(from: raw, maxDimension: 512, quality: 0.82)
            finalCoverName = try? container.mediaStore.replaceImageData(
                jpeg,
                oldFileName: seed.editingItem?.coverFileName,
                fileExtension: "jpg"
            )
        } else if (coverStyle == .cutoutCircle || coverStyle == .cutoutBowl), let cut = processedImageData {
            finalCoverName = try? container.mediaStore.replaceImageData(
                cut,
                oldFileName: seed.editingItem?.coverFileName,
                fileExtension: "png"
            )
        }

        if let existing = seed.editingItem {
            existing.name = trimmedName
            existing.brand = cleanedBrand.isEmpty ? nil : cleanedBrand
            existing.foodGroup = foodGroup
            existing.categoryTag = categoryTag
            existing.zone = selectedZone
            existing.measureMode = measureMode
            existing.quantity = parsedQty
            existing.unit = unit
            existing.fuzzyLevel = fuzzyLevel
            if measureMode == .percentage {
                existing.remainingPercent = Int(remainingPercent.rounded())
            }
            if !existing.isOpened && isOpened {
                existing.openedAt = Date()
            } else if !isOpened {
                existing.openedAt = nil
            }
            existing.isOpened = isOpened
            existing.expiryAt = hasExpiryDate ? expiryDate : nil
            existing.expirySource = expirySource
            existing.nutritionBasis = nutritionBasis
            existing.nutrition = nutrition
            existing.totalPrice = parsedPrice
            existing.barcode = cleanedBarcode.isEmpty ? nil : cleanedBarcode
            existing.notes = notes
            existing.coverFileName = finalCoverName
            existing.coverStyle = coverStyle
            existing.bowlTemplate = bowlTemplate
            try? container.inventory.updateItem(existing, logAction: .adjusted, delta: nil)
            if !cleanedBarcode.isEmpty {
                try? container.barcode.upsertLocal(from: existing, source: .localHistory)
            }
        } else {
            let newItem = InventoryItem(
                name: trimmedName,
                brand: cleanedBrand.isEmpty ? nil : cleanedBrand,
                itemKind: foodGroup.itemKind,
                foodGroup: foodGroup,
                categoryTag: categoryTag,
                zone: selectedZone,
                measureMode: measureMode,
                quantity: parsedQty,
                unit: unit,
                fuzzyLevel: fuzzyLevel,
                remainingPercent: measureMode == .percentage ? Int(remainingPercent.rounded()) : fuzzyLevel.approximatePercent,
                isOpened: isOpened,
                openedAt: isOpened ? Date() : nil,
                suggestedExpiryAt: hasExpiryDate ? expiryDate : nil,
                expiryAt: hasExpiryDate ? expiryDate : nil,
                expirySource: expirySource,
                nutritionBasis: nutritionBasis,
                nutrition: nutrition,
                totalPrice: parsedPrice,
                barcode: cleanedBarcode.isEmpty ? nil : cleanedBarcode,
                coverFileName: finalCoverName,
                coverStyle: coverStyle,
                bowlTemplate: bowlTemplate,
                notes: notes
            )
            try? container.inventory.addItem(newItem)
            if !cleanedBarcode.isEmpty {
                let src: BarcodeSource
                if seed.barcodeResult != nil {
                    src = barcodeSource
                } else if seed.presetNutrition != nil {
                    src = .offlineNutritionOCR
                } else {
                    src = .manual
                }
                try? container.barcode.upsertLocal(from: newItem, source: src)
            }
        }

        container.notifyDataChanged()
        container.syncExpiryNotifications()
        dismiss()
    }

    private func formatNumber(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(rounded))
        }
        return String(format: "%.1f", rounded)
    }
}

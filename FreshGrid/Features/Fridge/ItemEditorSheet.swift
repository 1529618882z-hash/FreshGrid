import PhotosUI
import SwiftUI
import UIKit

struct ItemEditorSeed: Identifiable {
    let id = UUID()
    var editingItem: InventoryItem? = nil
    var barcodeResult: BarcodeLookupResult? = nil
    var presetBarcode: String? = nil
    var defaultZone: StorageZone? = nil
}

struct ItemEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let seed: ItemEditorSeed
    let zones: [StorageZone]

    @State private var name: String = ""
    @State private var brand: String = ""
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
    @State private var expirySource: ExpirySource = .ruleTable
    @State private var suggestedDaysNote: String = ""
    @State private var pendingRecalcDays: Int? = nil
    @State private var showRecalcAlert = false
    @State private var isEstimatingAIExpiry = false
    @State private var aiErrorMessage: String? = nil

    @State private var nutritionBasis: NutritionBasis = .per100g
    @State private var kcalText: String = ""
    @State private var proteinText: String = ""
    @State private var carbsText: String = ""
    @State private var fatText: String = ""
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

    @State private var didInitialize = false

    private var selectedZone: StorageZone? {
        zones.first(where: { $0.id == selectedZoneId }) ?? zones.first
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
            .sheet(isPresented: $showCameraPicker) {
                CameraImagePicker { data in
                    Task { await handlePickedPhotoData(data) }
                }
            }
            .alert("重新计算保质期", isPresented: $showRecalcAlert) {
                Button("按新条件更新") {
                    if let days = pendingRecalcDays {
                        hasExpiryDate = true
                        expiryDate = ShelfLifeCalculator.suggestedExpiryDate(days: days)
                        expirySource = .ruleTable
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
            TextField("名称，如 鸡胸肉 / 生抽 / 速冻水饺", text: $name)
                .onChange(of: name) { _, newValue in
                    guard didInitialize, seed.editingItem == nil else { return }
                    applyRuleSuggestion(forName: newValue, applyMacrosIfEmpty: true)
                }

            TextField("品牌（选填）", text: $brand)

            Picker("品类大类", selection: $itemKind) {
                ForEach(InventoryItemKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .onChange(of: itemKind) { _, newKind in
                guard didInitialize, seed.editingItem == nil else { return }
                measureMode = newKind.defaultMeasureMode
                unit = newKind.defaultUnit
                if newKind == .condiment, let pantry = zones.first(where: { $0.zoneType == .pantry }) {
                    selectedZoneId = pantry.id
                }
                applyRuleSuggestion(forName: name, applyMacrosIfEmpty: false)
            }

            Picker("存放温区", selection: $selectedZoneId) {
                ForEach(zones, id: \.id) { zone in
                    Text("\(zone.name) · \(zone.temperatureLabel)").tag(Optional(zone.id))
                }
            }
            .onChange(of: selectedZoneId) { _, _ in
                guard didInitialize else { return }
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
                    guard didInitialize else { return }
                    handleStorageConditionChanged()
                }

            Toggle("设置保存期限提醒", isOn: $hasExpiryDate)

            if hasExpiryDate {
                DatePicker("过期日期", selection: $expiryDate, displayedComponents: .date)
                    .onChange(of: expiryDate) { _, _ in
                        if didInitialize {
                            expirySource = .manual
                        }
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
                        applyRuleSuggestion(forName: name, applyMacrosIfEmpty: false, forceUpdateDate: true)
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
        Section("热量与营养参考") {
            Picker("营养基准", selection: $nutritionBasis) {
                ForEach(NutritionBasis.allCases) { basis in
                    Text(basis.title).tag(basis)
                }
            }

            HStack {
                Text("热量")
                Spacer()
                TextField("0", text: $kcalText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 90)
                Text("kcal").foregroundStyle(.secondary)
            }
            HStack {
                Text("蛋白质")
                Spacer()
                TextField("0", text: $proteinText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 90)
                Text("g").foregroundStyle(.secondary)
            }
            HStack {
                Text("碳水化合物")
                Spacer()
                TextField("0", text: $carbsText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 90)
                Text("g").foregroundStyle(.secondary)
            }
            HStack {
                Text("脂肪")
                Spacer()
                TextField("0", text: $fatText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 90)
                Text("g").foregroundStyle(.secondary)
            }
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
        guard !didInitialize else { return }

        if let item = seed.editingItem {
            name = item.name
            brand = item.brand ?? ""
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
            expirySource = item.expirySource
            nutritionBasis = item.nutritionBasis
            kcalText = item.kcal > 0 ? formatNumber(item.kcal) : ""
            proteinText = item.proteinG > 0 ? formatNumber(item.proteinG) : ""
            carbsText = item.carbsG > 0 ? formatNumber(item.carbsG) : ""
            fatText = item.fatG > 0 ? formatNumber(item.fatG) : ""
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
            itemKind = result.itemKind
            categoryTag = result.categoryTag
            selectedZoneId = seed.defaultZone?.id ?? zones.first?.id
            measureMode = result.itemKind.defaultMeasureMode
            quantityText = formatNumber(result.defaultQuantity)
            unit = result.defaultUnit
            nutritionBasis = result.nutritionBasis
            if result.nutrition.kcal > 0 { kcalText = formatNumber(result.nutrition.kcal) }
            if result.nutrition.proteinG > 0 { proteinText = formatNumber(result.nutrition.proteinG) }
            if result.nutrition.carbsG > 0 { carbsText = formatNumber(result.nutrition.carbsG) }
            if result.nutrition.fatG > 0 { fatText = formatNumber(result.nutrition.fatG) }
            if let price = result.lastKnownPrice { totalPriceText = formatNumber(price) }
            barcodeText = result.barcode
            barcodeSource = result.source

            if let days = result.defaultShelfLifeDays, days > 0 {
                expiryDate = ShelfLifeCalculator.suggestedExpiryDate(days: days)
                expirySource = .packageLabel
                suggestedDaysNote = "来自条码历史 \(result.source.title)：默认 \(days) 天"
            } else {
                applyRuleSuggestion(forName: result.name, applyMacrosIfEmpty: false, forceUpdateDate: true)
            }
        } else {
            selectedZoneId = seed.defaultZone?.id ?? zones.first?.id
            barcodeText = seed.presetBarcode ?? ""
            let zoneType = selectedZone?.zoneType ?? .chilled
            let defaultDays = ShelfLifeCalculator.fallbackDays(itemKind: itemKind, zoneType: zoneType, isOpened: false)
            expiryDate = ShelfLifeCalculator.suggestedExpiryDate(days: defaultDays)
            suggestedDaysNote = "输入名称后自动匹配 55 类本地保质期规则"
        }

        didInitialize = true
    }

    private func handleStorageConditionChanged() {
        let zoneType = selectedZone?.zoneType ?? .chilled
        let suggestion = ShelfLifeCalculator.suggestedDays(
            name: name,
            categoryTag: categoryTag,
            itemKind: itemKind,
            zoneType: zoneType,
            isOpened: isOpened,
            rules: container.shelfLifeRules
        )
        if seed.editingItem != nil || expirySource == .manual || expirySource == .packageLabel {
            pendingRecalcDays = suggestion.days
            showRecalcAlert = true
        } else {
            expiryDate = ShelfLifeCalculator.suggestedExpiryDate(days: suggestion.days)
            expirySource = .ruleTable
            suggestedDaysNote = "已按\(zoneType.title)与\(isOpened ? "已开封" : "未开封")更新：建议 \(suggestion.days) 天"
        }
    }

    private func applyRuleSuggestion(
        forName text: String,
        applyMacrosIfEmpty: Bool,
        forceUpdateDate: Bool = false
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let zoneType = selectedZone?.zoneType ?? .chilled
        let result = ShelfLifeCalculator.suggestedDays(
            name: trimmed,
            categoryTag: nil,
            itemKind: itemKind,
            zoneType: zoneType,
            isOpened: isOpened,
            rules: container.shelfLifeRules
        )
        if let rule = result.matchedRule {
            categoryTag = rule.categoryTag
            if applyMacrosIfEmpty && kcalText.isEmpty, let kcal = rule.defaultKcalPer100g {
                kcalText = formatNumber(kcal)
                if let p = rule.defaultProteinPer100g { proteinText = formatNumber(p) }
                if let c = rule.defaultCarbsPer100g { carbsText = formatNumber(c) }
                if let f = rule.defaultFatPer100g { fatText = formatNumber(f) }
                nutritionBasis = .per100g
            }
            if forceUpdateDate || expirySource == .ruleTable {
                expiryDate = ShelfLifeCalculator.suggestedExpiryDate(days: result.days)
                expirySource = .ruleTable
            }
            suggestedDaysNote = "命中规则「\(rule.displayName)」：\(zoneType.title)\(isOpened ? "已开封" : "未开封")建议 \(result.days) 天"
        } else if forceUpdateDate {
            expiryDate = ShelfLifeCalculator.suggestedExpiryDate(days: result.days)
            expirySource = .ruleTable
            suggestedDaysNote = "未命中细分规则，按\(itemKind.title)默认值建议 \(result.days) 天"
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
            expiryDate = ShelfLifeCalculator.suggestedExpiryDate(days: days)
            expirySource = .aiEstimate
            suggestedDaysNote = "AI 估算建议保存 \(days) 天"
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

        // Persist cover image changes safely and clean old file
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
            existing.itemKind = itemKind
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
                itemKind: itemKind,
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
                try? container.barcode.upsertLocal(from: newItem, source: seed.barcodeResult == nil ? .manual : barcodeSource)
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

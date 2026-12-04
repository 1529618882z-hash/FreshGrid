import PhotosUI
import SwiftUI
import UIKit

enum AIVisionImportMode: String, CaseIterable, Identifiable {
    case items
    case receipt

    var id: String { rawValue }

    var title: String {
        switch self {
        case .items: return "食材与营养表"
        case .receipt: return "小票与订单截图"
        }
    }

    var hint: String {
        switch self {
        case .items: return "支持 1 至 2 张照片，例如包装正面加背面营养成分表，自动换算千焦为千卡。"
        case .receipt: return "拍摄超市小票或导入线上买菜订单截图，自动过滤非食品并批量提取价格。"
        }
    }
}

struct AIVisionImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let initialMode: AIVisionImportMode
    let barcodeHint: String?
    let zones: [StorageZone]

    @State private var mode: AIVisionImportMode = .items
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var selectedImagesData: [Data] = []
    @State private var showCamera = false

    @State private var isAnalyzing = false
    @State private var merchantName: String? = nil
    @State private var drafts: [RecognizedItemDraft] = []
    @State private var draftZoneIds: [UUID: UUID] = [:]
    @State private var errorMessage: String? = nil

    private var selectedCount: Int {
        drafts.filter(\.isSelected).count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if !container.currentAIConfiguration().isConfigured {
                        missingConfigBanner
                    }

                    Picker("识别模式", selection: $mode) {
                        ForEach(AIVisionImportMode.allCases) { m in
                            Text(m.title).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)

                    imagePickerCard

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Color.statusUrgent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .appContentCard(cornerRadius: AppRadius.compactCard, padding: 12)
                    }

                    if !drafts.isEmpty {
                        resultsSection
                    }
                }
                .padding(AppSpacing.screenHorizontal)
                .padding(.bottom, 32)
            }
            .background(Color.appCanvas.ignoresSafeArea())
            .navigationTitle("AI 拍照入库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                if !drafts.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("入库 \(selectedCount) 项") {
                            commitSelectedDrafts()
                        }
                        .fontWeight(.semibold)
                        .disabled(selectedCount == 0)
                    }
                }
            }
            .onAppear {
                mode = initialMode
            }
            .onChange(of: pickerItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                Task {
                    var loaded: [Data] = []
                    for item in newItems.prefix(2) {
                        if let data = try? await item.loadTransferable(type: Data.self) {
                            loaded.append(data)
                        }
                    }
                    selectedImagesData = loaded
                }
            }
            .sheet(isPresented: $showCamera) {
                CameraImagePicker { data in
                    if selectedImagesData.count >= 2 {
                        selectedImagesData.removeFirst()
                    }
                    selectedImagesData.append(data)
                }
            }
        }
    }

    private var missingConfigBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "key.slash")
                .foregroundStyle(Color.statusSoon)
            Text("尚未配置 OpenAI 兼容 API Key，请先前往「厨房 > AI 模型配置」填写后再执行视觉识别。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .appContentCard(cornerRadius: AppRadius.compactCard, padding: 12)
    }

    private var imagePickerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let barcodeHint, !barcodeHint.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "barcode")
                    Text("关联条码：\(barcodeHint)")
                        .monospacedDigit()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.appAccent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.appAccentSoft, in: Capsule())
            }

            Text(mode.hint)
                .font(.footnote)
                .foregroundStyle(.secondary)

            if !selectedImagesData.isEmpty {
                HStack(spacing: 10) {
                    ForEach(Array(selectedImagesData.enumerated()), id: \.offset) { index, data in
                        if let uiImage = UIImage(data: data) {
                            ZStack(alignment: .topTrailing) {
                                Image(uiImage: uiImage)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 110, height: 110)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                                Button {
                                    selectedImagesData.remove(at: index)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(.white, Color.black.opacity(0.6))
                                }
                                .offset(x: 4, y: -4)
                            }
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                PhotosPicker(selection: $pickerItems, maxSelectionCount: 2, matching: .images) {
                    Label("相册选取", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.bordered)

                if CameraImagePicker.isCameraAvailable {
                    Button {
                        showCamera = true
                    } label: {
                        Label("拍照", systemImage: "camera")
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.bordered)
                }
            }

            Button {
                Task { await analyzeImages() }
            } label: {
                HStack(spacing: 8) {
                    if isAnalyzing {
                        ProgressView().tint(.white)
                        Text("正在压缩并识别...")
                    } else {
                        Image(systemName: "sparkles")
                        Text("开始识别")
                    }
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glassProminent)
            .tint(Color.appAccent)
            .disabled(isAnalyzing || selectedImagesData.isEmpty || !container.currentAIConfiguration().isConfigured)
        }
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 14)
    }

    private var resultsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("识别结果确认")
                    .font(.headline.weight(.semibold))
                if let merchantName, !merchantName.isEmpty {
                    Text("· \(merchantName)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("已选 \(selectedCount)/\(drafts.count)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            ForEach($drafts) { $draft in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Button {
                            draft.isSelected.toggle()
                        } label: {
                            Image(systemName: draft.isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(draft.isSelected ? Color.appAccent : Color.secondary)
                        }
                        .buttonStyle(.plain)

                        TextField("商品名称", text: $draft.name)
                            .font(.body.weight(.semibold))

                        Text("\(Int((draft.confidence * 100).rounded()))%")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 8) {
                        Menu {
                            ForEach(zones, id: \.id) { zone in
                                Button(zone.name) {
                                    draftZoneIds[draft.id] = zone.id
                                    draft.suggestedZoneType = zone.zoneType
                                }
                            }
                        } label: {
                            let currentName = zones.first(where: { $0.id == draftZoneIds[draft.id] })?.name ?? draft.suggestedZoneType.title
                            Label(currentName, systemImage: "refrigerator")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.appSurface, in: Capsule())
                        }

                        TextField("数量", value: $draft.quantity, format: .number)
                            .keyboardType(.decimalPad)
                            .monospacedDigit()
                            .frame(width: 58)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.appSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                        Menu {
                            ForEach(MeasurementUnit.allCases) { unit in
                                Button(unit.displaySymbol) { draft.unit = unit }
                            }
                        } label: {
                            Text(draft.unit.displaySymbol)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Color.appSurface, in: Capsule())
                        }

                        Spacer()

                        HStack(spacing: 2) {
                            Text("¥").font(.caption).foregroundStyle(.secondary)
                            TextField("价格", value: $draft.totalPrice, format: .number)
                                .keyboardType(.decimalPad)
                                .monospacedDigit()
                                .multilineTextAlignment(.trailing)
                                .frame(width: 54)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(Color.appSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }

                    if draft.kcal > 0 {
                        Text("\(draft.nutritionBasis.title)：\(Int(draft.kcal)) kcal · 蛋 \(Int(draft.proteinG))g · 碳 \(Int(draft.carbsG))g · 脂 \(Int(draft.fatG))g")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .opacity(draft.isSelected ? 1.0 : 0.45)
                .appConcentricTile(minimumRadius: AppRadius.zoneTileMinimum)
            }
        }
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 14)
    }

    private func analyzeImages() async {
        guard !selectedImagesData.isEmpty else { return }
        isAnalyzing = true
        errorMessage = nil
        defer { isAnalyzing = false }

        do {
            switch mode {
            case .items:
                let recognized = try await container.aiService.recognizeItems(
                    imagesJPEGData: selectedImagesData,
                    barcodeHint: barcodeHint
                )
                merchantName = nil
                drafts = recognized
            case .receipt:
                let parsed = try await container.aiService.parseReceipt(imagesJPEGData: selectedImagesData)
                merchantName = parsed.merchant
                drafts = parsed.items
            }
            var map: [UUID: UUID] = [:]
            for draft in drafts {
                if let match = zones.first(where: { $0.zoneType == draft.suggestedZoneType }) ?? zones.first {
                    map[draft.id] = match.id
                }
            }
            draftZoneIds = map
            if drafts.isEmpty {
                errorMessage = "未从图片中识别出可入库的食品条目，请尝试更换清晰照片或改用手动录入。"
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func commitSelectedDrafts() {
        for draft in drafts where draft.isSelected {
            let zone = zones.first(where: { $0.id == draftZoneIds[draft.id] }) ?? zones.first
            let zoneType = zone?.zoneType ?? draft.suggestedZoneType

            let shelfDays: Int
            let source: ExpirySource
            if let aiDays = draft.suggestedShelfLifeDays, aiDays > 0 {
                shelfDays = aiDays
                source = .aiEstimate
            } else {
                let ruleResult = ShelfLifeCalculator.suggestedDays(
                    name: draft.name,
                    categoryTag: draft.categoryTag,
                    itemKind: draft.itemKind,
                    zoneType: zoneType,
                    isOpened: false,
                    rules: container.shelfLifeRules
                )
                shelfDays = ruleResult.days
                source = .ruleTable
            }

            let expiry = ShelfLifeCalculator.suggestedExpiryDate(days: shelfDays)
            let nutrition = NutritionSnapshot(
                kcal: draft.kcal,
                proteinG: draft.proteinG,
                carbsG: draft.carbsG,
                fatG: draft.fatG
            )

            let item = InventoryItem(
                name: draft.name,
                brand: draft.brand,
                itemKind: draft.itemKind,
                categoryTag: draft.categoryTag,
                zone: zone,
                measureMode: draft.itemKind.defaultMeasureMode,
                quantity: max(0.1, draft.quantity),
                unit: draft.unit,
                suggestedExpiryAt: expiry,
                expiryAt: expiry,
                expirySource: source,
                nutritionBasis: draft.nutritionBasis,
                nutrition: nutrition,
                totalPrice: draft.totalPrice,
                barcode: draft.barcode ?? (drafts.count == 1 ? barcodeHint : nil)
            )
            try? container.inventory.addItem(item)

            if let code = item.barcode, !code.isEmpty {
                try? container.barcode.upsertLocal(from: item, source: .aiNutritionOCR)
            }
        }

        container.notifyDataChanged()
        container.syncExpiryNotifications()
        dismiss()
    }
}

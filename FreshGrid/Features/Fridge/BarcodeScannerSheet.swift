import PhotosUI
import SwiftUI
import Vision
import VisionKit

struct BarcodeScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let onResolved: (BarcodeLookupResult) -> Void
    let onManualFallback: (String) -> Void
    let onOfflineOCRFallback: (String, OfflineNutritionOCRResult) -> Void
    let onVisionFallback: (String) -> Void

    @State private var manualCode: String = ""
    @State private var isLookingUp = false
    @State private var statusMessage: String = "对准预包装食品或酱料瓶身条形码自动识别"
    @State private var missedBarcode: String? = nil
    @State private var lookupTraces: [BarcodeSourceTrace] = []
    @State private var showSourceSettings = false

    @State private var showOCRCamera = false
    @State private var ocrPhotoItem: PhotosPickerItem? = nil
    @State private var isRunningOCR = false

    private var scannerAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    private var hasDomesticSource: Bool {
        let cfg = container.currentBarcodeConfig()
        return cfg.hasMXNZP || cfg.hasCustomAPI
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if !hasDomesticSource {
                        domesticSourceTipBar
                    }

                    if scannerAvailable && missedBarcode == nil {
                        BarcodeCameraScannerView { scannedCode in
                            guard !isLookingUp else { return }
                            Task { await lookupBarcode(scannedCode) }
                        }
                        .frame(height: 290)
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.zoneCard, style: .continuous))
                        .overlay(alignment: .bottom) {
                            Text(statusMessage)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color.black.opacity(0.35), in: Capsule())
                                .glassEffect(.clear, in: .capsule)
                                .padding(.bottom, 14)
                        }
                    } else if let missed = missedBarcode {
                        missFallbackCard(barcode: missed)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "barcode.viewfinder")
                                .font(.system(size: 42, weight: .light))
                                .foregroundStyle(Color.appAccent)
                            Text("当前设备不支持实时扫码")
                                .font(.headline)
                            Text("可在下方手动输入条形码查询，或在真机授予相机权限后使用。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 20)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("手动输入条形码")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            TextField("输入 69 / EAN / UPC 数字码", text: $manualCode)
                                .keyboardType(.asciiCapableNumberPad)
                                .monospacedDigit()
                                .padding(.horizontal, 12)
                                .frame(height: 44)
                                .background(Color.appSurfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                            Button {
                                let code = manualCode.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !code.isEmpty else { return }
                                Task { await lookupBarcode(code) }
                            } label: {
                                if isLookingUp {
                                    ProgressView().controlSize(.small)
                                        .frame(width: 56, height: 44)
                                } else {
                                    Text("查询")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(width: 56, height: 44)
                                }
                            }
                            .buttonStyle(.glassProminent)
                            .tint(Color.appAccent)
                            .disabled(isLookingUp || manualCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
                }
                .padding(AppSpacing.screenHorizontal)
                .padding(.bottom, 24)
            }
            .background(Color.appCanvas.ignoresSafeArea())
            .navigationTitle("扫码入库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSourceSettings = true
                    } label: {
                        Label("换源", systemImage: "server.rack")
                    }
                }
            }
            .sheet(isPresented: $showSourceSettings) {
                NavigationStack {
                    BarcodeSettingsView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("完成") { showSourceSettings = false }
                            }
                        }
                }
            }
            .sheet(isPresented: $showOCRCamera) {
                CameraImagePicker { data in
                    Task { await handleOfflineOCR(data) }
                }
            }
            .onChange(of: ocrPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self) {
                        await handleOfflineOCR(data)
                    }
                }
            }
        }
    }

    private var domesticSourceTipBar: some View {
        Button {
            showSourceSettings = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(Color.statusSoon)
                Text("当前仅启用海外公开库，国内 69 条码建议点此配置免费 MXNZP 源")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                Spacer()
                Text("配置")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
            }
            .appContentCard(cornerRadius: AppRadius.compactCard, padding: 11)
        }
        .buttonStyle(.plain)
    }

    private func missFallbackCard(barcode: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.viewfinder")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Color.statusSoon)
            Text("条码 \(barcode) 暂未命中")
                .font(.headline)
                .monospacedDigit()

            if !lookupTraces.isEmpty {
                VStack(spacing: 6) {
                    ForEach(lookupTraces) { trace in
                        HStack(spacing: 6) {
                            Image(systemName: trace.hit ? "checkmark.circle.fill" : "xmark.circle")
                                .font(.caption2)
                                .foregroundStyle(trace.hit ? Color.statusFresh : Color.secondary)
                            Text(trace.sourceName)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(trace.detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(10)
                .appConcentricTile(minimumRadius: 12)
            }

            VStack(spacing: 8) {
                if CameraImagePicker.isCameraAvailable {
                    Button {
                        showOCRCamera = true
                    } label: {
                        if isRunningOCR {
                            ProgressView().tint(.white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        } else {
                            Label("离线拍营养表建档（免 AI Key）", systemImage: "text.viewfinder")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color.appAccent)
                    .disabled(isRunningOCR)
                } else {
                    PhotosPicker(selection: $ocrPhotoItem, matching: .images) {
                        Label("从相册离线扫营养表", systemImage: "text.viewfinder")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color.appAccent)
                }

                HStack(spacing: 8) {
                    Button("手动建档") {
                        onManualFallback(barcode)
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .buttonStyle(.glass)

                    Button("配置国内源") {
                        showSourceSettings = true
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .buttonStyle(.glass)
                }

                HStack(spacing: 8) {
                    if container.currentAIConfiguration().isConfigured {
                        Button("AI 拍包装识别") {
                            onVisionFallback(barcode)
                        }
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .buttonStyle(.bordered)
                    }

                    Button("重新扫码") {
                        missedBarcode = nil
                        lookupTraces = []
                        statusMessage = "对准预包装食品或酱料瓶身条形码自动识别"
                    }
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .buttonStyle(.bordered)
                }
            }
            Text("建档保存后会自动缓存到本地，下次复购同一商品扫码秒出。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 16)
    }

    private func handleOfflineOCR(_ imageData: Data) async {
        guard let barcode = missedBarcode else { return }
        isRunningOCR = true
        defer { isRunningOCR = false }
        let result = await OfflineNutritionOCRService.extractNutrition(from: imageData)
        onOfflineOCRFallback(barcode, result)
    }

    private func lookupBarcode(_ rawCode: String) async {
        let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }
        isLookingUp = true
        missedBarcode = nil
        lookupTraces = []
        statusMessage = "正在查询本地缓存 \(code)..."
        defer { isLookingUp = false }

        if let local = try? container.barcode.findLocal(barcode: code) {
            onResolved(local.toLookupResult())
            return
        }

        statusMessage = "正在轮询多源条码库 \(code)..."
        let outcome = await container.barcodeLookup.lookupWithTrace(barcode: code, rules: container.shelfLifeRules)
        if let hit = outcome.result {
            try? container.barcode.upsertLocal(result: hit)
            onResolved(hit)
            return
        }

        var traces = [BarcodeSourceTrace(sourceName: "本地历史缓存", detail: "首次扫描", hit: false)]
        traces.append(contentsOf: outcome.traces)
        lookupTraces = traces
        missedBarcode = code
        manualCode = code
    }
}

private struct BarcodeCameraScannerView: UIViewControllerRepresentable {
    let onScanned: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onScanned: onScanned)
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let types: Set<DataScannerViewController.RecognizedDataType> = [
            .barcode(symbologies: [.ean13, .ean8, .upce, .code128, .code39])
        ]
        let scanner = DataScannerViewController(
            recognizedDataTypes: types,
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: DataScannerViewController, coordinator: Coordinator) {
        uiViewController.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onScanned: (String) -> Void
        private var lastCode: String?
        private var lastTime: Date = .distantPast

        init(onScanned: @escaping (String) -> Void) {
            self.onScanned = onScanned
        }

        func dataScanner(
            _ dataScanner: DataScannerViewController,
            didAdd addedItems: [RecognizedItem],
            allItems: [RecognizedItem]
        ) {
            for item in addedItems {
                if case .barcode(let barcode) = item,
                   let payload = barcode.payloadStringValue,
                   !payload.isEmpty {
                    let now = Date()
                    if payload != lastCode || now.timeIntervalSince(lastTime) > 2.5 {
                        lastCode = payload
                        lastTime = now
                        onScanned(payload)
                        break
                    }
                }
            }
        }
    }
}

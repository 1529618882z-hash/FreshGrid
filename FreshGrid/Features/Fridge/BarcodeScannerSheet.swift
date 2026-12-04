import SwiftUI
import Vision
import VisionKit

struct BarcodeScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let onResolved: (BarcodeLookupResult) -> Void
    let onManualFallback: (String) -> Void
    let onVisionFallback: (String) -> Void

    @State private var manualCode: String = ""
    @State private var isLookingUp = false
    @State private var statusMessage: String = "对准预包装食品或酱料瓶身条形码自动识别"
    @State private var missedBarcode: String? = nil

    private var scannerAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if scannerAvailable && missedBarcode == nil {
                    BarcodeCameraScannerView { scannedCode in
                        guard !isLookingUp else { return }
                        Task { await lookupBarcode(scannedCode) }
                    }
                    .frame(height: 300)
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
                        TextField("输入 EAN / UPC 数字码", text: $manualCode)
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

                Spacer()
            }
            .padding(AppSpacing.screenHorizontal)
            .background(Color.appCanvas.ignoresSafeArea())
            .navigationTitle("扫码入库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func missFallbackCard(barcode: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.viewfinder")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Color.statusSoon)
            Text("条码 \(barcode) 暂未命中商品库")
                .font(.headline)
                .monospacedDigit()
            Text("拍摄包装正面与营养成分表由 AI 提取并自动缓存，下次复购扫码即可秒出。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 10) {
                Button {
                    onVisionFallback(barcode)
                } label: {
                    Label("拍摄包装与营养成分表", systemImage: "camera.viewfinder")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.glassProminent)
                .tint(Color.appAccent)

                HStack(spacing: 10) {
                    Button("手动建档") {
                        onManualFallback(barcode)
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .buttonStyle(.glass)

                    Button("重新扫码") {
                        missedBarcode = nil
                        statusMessage = "对准预包装食品或酱料瓶身条形码自动识别"
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .buttonStyle(.glass)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 20)
    }

    private func lookupBarcode(_ rawCode: String) async {
        let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }
        isLookingUp = true
        missedBarcode = nil
        statusMessage = "正在查询本地缓存 \(code)..."
        defer { isLookingUp = false }

        // Step 1: Local history cache
        if let local = try? container.barcode.findLocal(barcode: code) {
            onResolved(local.toLookupResult())
            return
        }

        // Step 2: Open Food Facts (5s timeout)
        statusMessage = "本地未命中，正在查询 Open Food Facts..."
        if let remote = try? await container.openFoodFacts.lookup(barcode: code) {
            try? container.barcode.upsertLocal(result: remote)
            onResolved(remote)
            return
        }

        // Step 3: Guide user to Vision nutrition OCR or manual input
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
            .barcode(symbologies: [.ean13, .ean8, .upce, .code128])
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

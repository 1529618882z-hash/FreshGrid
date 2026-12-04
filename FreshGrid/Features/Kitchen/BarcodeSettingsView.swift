import SwiftUI

struct BarcodeSettingsView: View {
    @Environment(AppContainer.self) private var container

    @State private var mxnzpAppId: String = ""
    @State private var mxnzpAppSecret: String = ""
    @State private var revealSecret = false
    @State private var customURLTemplate: String = ""
    @State private var customAuthHeader: String = ""
    @State private var enableOFFCN: Bool = true
    @State private var enableOFFGlobal: Bool = true
    @State private var enableUPC: Bool = true

    @State private var testBarcode: String = "6902538005141"
    @State private var isTesting = false
    @State private var testOutcome: BarcodeLookupOutcome? = nil
    @State private var saveNotice: String? = nil

    var body: some View {
        Form {
            Section {
                TextField("app_id", text: $mxnzpAppId)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                HStack {
                    Group {
                        if revealSecret {
                            TextField("app_secret", text: $mxnzpAppSecret)
                        } else {
                            SecureField("app_secret", text: $mxnzpAppSecret)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    Button {
                        revealSecret.toggle()
                    } label: {
                        Image(systemName: revealSecret ? "eye.slash" : "eye")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("MXNZP 国内 69 码库 · 优先推荐")
            } footer: {
                Text("前往 mxnzp.com 注册免费获取 app_id 与 app_secret，专查国内 69 开头超市商品条码，可返回商品名、品牌、规格与参考价。密钥仅存本机 iOS Keychain。")
            }

            Section {
                TextField("https://api.example.com/barcode?code={barcode}", text: $customURLTemplate)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)

                SecureField("Authorization 请求头，如 APPCODE xxxxx", text: $customAuthHeader)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("自定义条码接口（选填）")
            } footer: {
                Text("兼容阿里云市场、万维易源、探数或自建代理，地址中用 {barcode} 作为条码占位符，自动提取常见 JSON 商品字段。")
            }

            Section {
                Toggle("Open Food Facts 中国站", isOn: $enableOFFCN)
                    .tint(Color.appAccent)
                Toggle("Open Food Facts 全球站", isOn: $enableOFFGlobal)
                    .tint(Color.appAccent)
                Toggle("UPCitemdb 公开库", isOn: $enableUPC)
                    .tint(Color.appAccent)
            } header: {
                Text("免 Key 公开兜底源")
            } footer: {
                Text("按「本地历史 > MXNZP > 自定义源 > Open Food Facts > UPCitemdb」顺序查询，命中后自动缓存到本地；海外源在国内网络下覆盖率与速度有限，建议配置 MXNZP。")
            }

            Section {
                Button {
                    save()
                } label: {
                    Text("保存数据源配置")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
            }

            if let saveNotice {
                Section {
                    Text(saveNotice)
                        .font(.footnote)
                        .foregroundStyle(Color.appAccent)
                }
            }

            Section("在线测试条码") {
                HStack {
                    TextField("输入 69 条码", text: $testBarcode)
                        .keyboardType(.asciiCapableNumberPad)
                        .monospacedDigit()
                    Button {
                        Task { await runTest() }
                    } label: {
                        if isTesting {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("保存并测试")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(isTesting || testBarcode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if let outcome = testOutcome {
                    if let hit = outcome.result {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("命中：\(hit.name)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.statusFresh)
                            Text("来源：\(hit.source.title) · 规格 \(Int(hit.defaultQuantity))\(hit.defaultUnit.displaySymbol)\(hit.lastKnownPrice.map { String(format: " · ¥%.2f", $0) } ?? "")")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(outcome.traces) { trace in
                        HStack(spacing: 8) {
                            Image(systemName: trace.hit ? "checkmark.circle.fill" : "minus.circle")
                                .foregroundStyle(trace.hit ? Color.statusFresh : Color.secondary)
                                .font(.caption)
                            Text(trace.sourceName)
                                .font(.caption.weight(.medium))
                            Spacer()
                            Text(trace.detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        .navigationTitle("条码数据源")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
    }

    private func load() {
        let cfg = container.currentBarcodeConfig()
        mxnzpAppId = cfg.mxnzpAppId
        mxnzpAppSecret = cfg.mxnzpAppSecret
        customURLTemplate = cfg.customURLTemplate
        customAuthHeader = cfg.customAuthHeader
        enableOFFCN = cfg.enableOpenFoodFactsCN
        enableOFFGlobal = cfg.enableOpenFoodFactsGlobal
        enableUPC = cfg.enableUPCItemDB
    }

    private func save() {
        let cfg = BarcodeSourceConfig(
            mxnzpAppId: mxnzpAppId,
            mxnzpAppSecret: mxnzpAppSecret,
            customURLTemplate: customURLTemplate,
            customAuthHeader: customAuthHeader,
            enableOpenFoodFactsCN: enableOFFCN,
            enableOpenFoodFactsGlobal: enableOFFGlobal,
            enableUPCItemDB: enableUPC
        )
        do {
            try container.saveBarcodeConfig(cfg)
            saveNotice = "条码数据源配置已保存。"
        } catch {
            saveNotice = error.localizedDescription
        }
    }

    private func runTest() async {
        save()
        isTesting = true
        defer { isTesting = false }
        let code = testBarcode.trimmingCharacters(in: .whitespacesAndNewlines)
        testOutcome = await container.barcodeLookup.lookupWithTrace(barcode: code, rules: container.shelfLifeRules)
    }
}

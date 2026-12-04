import SwiftUI

struct AISettingsView: View {
    @Environment(AppContainer.self) private var container

    @State private var baseURL: String = AIConfiguration.defaultBaseURL
    @State private var apiKey: String = ""
    @State private var revealKey: Bool = false
    @State private var textModel: String = AIConfiguration.defaultTextModel
    @State private var visionModel: String = AIConfiguration.defaultVisionModel
    @State private var reuseTextModel: Bool = true

    @State private var isTesting = false
    @State private var testMessage: String? = nil
    @State private var testSucceeded: Bool = false
    @State private var saveNotice: String? = nil

    var body: some View {
        Form {
            Section {
                TextField("https://api.openai.com/v1", text: $baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        presetChip("OpenAI", url: "https://api.openai.com/v1", model: "gpt-4o-mini")
                        presetChip("DeepSeek", url: "https://api.deepseek.com/v1", model: "deepseek-chat")
                        presetChip("通义兼容", url: "https://dashscope.aliyuncs.com/compatible-mode/v1", model: "qwen-vl-max")
                        presetChip("自建网关", url: "http://192.168.1.2:3000/v1", model: "gpt-4o-mini")
                    }
                    .padding(.vertical, 4)
                }

                HStack {
                    Group {
                        if revealKey {
                            TextField("sk-...", text: $apiKey)
                        } else {
                            SecureField("sk-...", text: $apiKey)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    Button {
                        revealKey.toggle()
                    } label: {
                        Image(systemName: revealKey ? "eye.slash" : "eye")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("OpenAI 兼容接口")
            } footer: {
                Text("API Key 仅保存在本机 iOS Keychain 中，不写入 UserDefaults、SwiftData 或 iCloud。")
            }

            Section {
                TextField("文本推理模型，如 gpt-4o-mini", text: $textModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Toggle("视觉识别复用同一模型", isOn: $reuseTextModel)
                    .tint(Color.appAccent)

                if !reuseTextModel {
                    TextField("视觉识别模型，如 gpt-4o / qwen-vl-max", text: $visionModel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            } header: {
                Text("模型槽位")
            } footer: {
                Text("文本模型用于食谱推荐与保质期估算；视觉模型用于拍食材、营养成分表与小票识别，上传图片前会自动压缩长边至 1280px。")
            }

            Section {
                Button {
                    saveConfig()
                } label: {
                    Text("保存配置")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }

                Button {
                    Task { await runConnectionTest() }
                } label: {
                    HStack(spacing: 8) {
                        if isTesting {
                            ProgressView().controlSize(.small)
                            Text("正在测试连通性...")
                        } else {
                            Label("保存并测试连接", systemImage: "bolt.horizontal.circle")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .disabled(isTesting || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if !apiKey.isEmpty {
                    Button("清除 Keychain 中的密钥", role: .destructive) {
                        try? container.clearAPIKey()
                        apiKey = ""
                        testMessage = nil
                        saveNotice = "已清除本地密钥。"
                    }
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

            if let testMessage {
                Section("连接测试结果") {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: testSucceeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .foregroundStyle(testSucceeded ? Color.statusFresh : Color.statusUrgent)
                        Text(testMessage)
                            .font(.footnote)
                            .foregroundStyle(testSucceeded ? Color.primary : Color.statusUrgent)
                    }
                }
            }
        }
        .navigationTitle("AI 模型配置")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let loaded = container.currentAIConfiguration()
            baseURL = loaded.baseURL
            apiKey = loaded.apiKey
            textModel = loaded.textModel
            visionModel = loaded.visionModel
            reuseTextModel = loaded.reuseTextModelForVision
        }
    }

    private func presetChip(_ title: String, url: String, model: String) -> some View {
        Button(title) {
            baseURL = url
            textModel = model
            if reuseTextModel {
                visionModel = model
            }
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.appSurfaceSecondary, in: Capsule())
        .buttonStyle(.plain)
    }

    private func saveConfig() {
        let config = AIConfiguration(
            baseURL: baseURL,
            apiKey: apiKey,
            textModel: textModel,
            visionModel: reuseTextModel ? textModel : visionModel,
            reuseTextModelForVision: reuseTextModel
        )
        do {
            try container.saveAIConfiguration(config)
            saveNotice = "配置已保存。"
        } catch {
            saveNotice = error.localizedDescription
        }
    }

    private func runConnectionTest() async {
        saveConfig()
        isTesting = true
        testMessage = nil
        defer { isTesting = false }
        do {
            let result = try await container.aiService.testConnection()
            testSucceeded = true
            testMessage = "连接成功 · 模型 \(result.model) · 耗时 \(result.latencyMs) ms"
        } catch {
            testSucceeded = false
            testMessage = error.localizedDescription
        }
    }
}

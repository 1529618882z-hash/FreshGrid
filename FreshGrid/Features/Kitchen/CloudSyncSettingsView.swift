import SwiftUI

struct CloudSyncSettingsView: View {
    @Environment(AppContainer.self) private var container

    @State private var serverURL: String = ""
    @State private var passphrase: String = ""
    @State private var selectedMode: SyncBootstrapMode = .merge
    @State private var isTesting = false
    @State private var isConnecting = false
    @State private var statusBanner: String? = nil
    @State private var errorBanner: String? = nil
    @State private var showDisconnectAlert = false

    private var engine: CloudSyncEngine {
        container.cloudSyncEngine
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: statusIconName)
                        .font(.title3)
                        .foregroundStyle(statusColor)
                        .frame(width: 32, height: 32)
                        .background(statusColor.opacity(0.14), in: Circle())

                    VStack(alignment: .leading, spacing: 3) {
                        Text(engine.connectionState.title)
                            .font(.headline)
                        Text(statusSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if engine.config.isEnabled {
                        Button("立即同步") {
                            Task { await engine.syncNow() }
                        }
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .tint(Color.appAccent)
                        .disabled(engine.connectionState == .syncing)
                    }
                }
                .padding(.vertical, 4)

                if let err = engine.lastError ?? errorBanner {
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(Color.statusUrgent)
                }

                if let banner = statusBanner {
                    Text(banner)
                        .font(.footnote)
                        .foregroundStyle(Color.appAccent)
                }
            } header: {
                Text("同步状态")
            }

            Section {
                TextField("https://food.你的域名.com", text: $serverURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)

                SecureField(
                    engine.hasSavedPassphrase ? "已保存口令（留空保持不变）" : "输入家庭同步主口令",
                    text: $passphrase
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                Button {
                    Task { await runConnectionTest() }
                } label: {
                    HStack {
                        Text("测试连接与口令")
                        Spacer()
                        if isTesting {
                            ProgressView()
                        }
                    }
                }
                .disabled(isTesting || isConnecting || serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("云端服务器与密钥")
            } footer: {
                Text("口令仅保存在本机 iOS 钥匙串中，与 Web 网页端共用同一 Cloudflare Workers + D1 数据空间，支持免费自签 iPhone 与电脑实时双向同步。")
            }

            Section {
                Picker("首次绑定同步策略", selection: $selectedMode) {
                    ForEach(SyncBootstrapMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.inline)

                Text(selectedMode.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button {
                    Task { await runConnectAndBootstrap() }
                } label: {
                    HStack {
                        Spacer()
                        if isConnecting {
                            ProgressView()
                                .padding(.trailing, 6)
                        }
                        Text(engine.config.isEnabled ? "按所选策略重新同步" : "启用双端云同步")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                }
                .disabled(isConnecting || isTesting || serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("绑定与数据迁移")
            }

            if engine.config.isEnabled {
                Section {
                    LabeledContent("本机设备 ID", value: engine.config.deviceId)
                    LabeledContent("已同步序列", value: "#\(engine.config.lastServerSeq)")
                    LabeledContent("待上传变更", value: "\(engine.pendingCount) 条")

                    Button("停用云同步", role: .destructive) {
                        showDisconnectAlert = true
                    }
                } header: {
                    Text("设备信息")
                }
            }
        }
        .navigationTitle("双端云同步")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            serverURL = engine.config.serverURL
        }
        .alert("停用双端云同步？", isPresented: $showDisconnectAlert) {
            Button("取消", role: .cancel) {}
            Button("仅停用同步", role: .destructive) {
                engine.disconnect(clearCredentials: false)
                statusBanner = "已停用云端同步，本机数据不受影响。"
            }
            Button("停用并清除钥匙串口令", role: .destructive) {
                engine.disconnect(clearCredentials: true)
                passphrase = ""
                statusBanner = "已停用同步并清除本机保存的口令。"
            }
        } message: {
            Text("停用后本机 SwiftData 数据仍完整保留，后续可随时重新绑定恢复同步。")
        }
    }

    private var statusIconName: String {
        switch engine.connectionState {
        case .live: return "wifi"
        case .syncing: return "arrow.triangle.2.circlepath"
        case .idle: return "checkmark.icloud"
        case .offline: return "icloud.slash"
        case .error: return "exclamationmark.icloud"
        case .disabled: return "icloud"
        }
    }

    private var statusColor: Color {
        switch engine.connectionState {
        case .live, .idle: return .statusFresh
        case .syncing: return .appAccent
        case .offline: return .statusSoon
        case .error: return .statusUrgent
        case .disabled: return .secondary
        }
    }

    private var statusSubtitle: String {
        if !engine.config.isEnabled {
            return "尚未绑定云端地址，当前仅本机离线运行"
        }
        if let date = engine.lastSyncedDate {
            let text = date.formatted(date: .omitted, time: .shortened)
            return "序列 #\(engine.config.lastServerSeq) · 上次同步 \(text)"
        }
        return "序列 #\(engine.config.lastServerSeq)"
    }

    private func resolvedPassphrase() -> String {
        let typed = passphrase.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { return typed }
        return container.cloudSyncConfigStore.loadPassphrase() ?? ""
    }

    private func runConnectionTest() async {
        isTesting = true
        errorBanner = nil
        statusBanner = nil
        defer { isTesting = false }
        do {
            let status = try await engine.testConnection(
                serverURL: serverURL,
                passphrase: resolvedPassphrase()
            )
            statusBanner = "连接成功：云端现有 \(status.activeEntityCount) 条记录、\(status.mediaCount) 张封面图（序列 #\(status.latestSeq)）。"
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    private func runConnectAndBootstrap() async {
        isConnecting = true
        errorBanner = nil
        statusBanner = nil
        defer { isConnecting = false }
        do {
            try await engine.connectAndBootstrap(
                serverURL: serverURL,
                passphrase: resolvedPassphrase(),
                mode: selectedMode
            )
            passphrase = ""
            statusBanner = "已完成「\(selectedMode.title)」，现已开启 WebSocket 实时双端同步。"
        } catch {
            errorBanner = error.localizedDescription
        }
    }
}

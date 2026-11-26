import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @AppStorage("ai_engine_mode") private var engineModeRaw = AIEngineMode.offline.rawValue
    @AppStorage("gemini_model_name") private var modelName = "gemini-4-neon"
    @AppStorage("examiner_accent") private var examinerAccent = "en-GB"
    @AppStorage("selected_voice_identifier") private var selectedVoiceID = ""
    @AppStorage("examiner_speech_speed") private var speechSpeed = 0.50

    @State private var audioManager = AudioManager()
    @State private var apiKeyInput = ""
    @State private var hasStoredKey = false
    @State private var statusMessage: String?
    @State private var showingImporter = false

    private var availableVoices: [VoiceOption] {
        AudioManager.availableVoices(for: examinerAccent)
    }

    private var hasNeuralVoice: Bool {
        AudioManager.hasHighQualityVoiceInstalled(for: examinerAccent)
    }

    var body: some View {
        NavigationStack {
            Form {
                // 1. 引擎模式切换（免联网独立运行 vs 云端 Gemini）
                Section {
                    Picker("评测与生成引擎", selection: $engineModeRaw) {
                        Text("本地独立引擎（免 Key 免联网）").tag(AIEngineMode.offline.rawValue)
                        Text("Gemini 云端深度引擎（需 Key）").tag(AIEngineMode.cloud.rawValue)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("运行引擎模式")
                } footer: {
                    Text("「本地独立引擎」完全依托 iPhone 17 端侧语音识别与自然语言分析独立运行，无需任何 API Key 或翻墙网络；切换至「Gemini 云端深度引擎」可解锁大模型深度语义点评与自由改写。")
                }

                // 2. 真人级英文发音引擎设置
                Section {
                    Picker("考官口音", selection: $examinerAccent) {
                        Text("英式英语 (en-GB · 雅思官方推荐)").tag("en-GB")
                        Text("美式英语 (en-US)").tag("en-US")
                        Text("澳式英语 (en-AU)").tag("en-AU")
                    }
                    .onChange(of: examinerAccent) { _, _ in
                        selectedVoiceID = ""
                    }

                    Picker("朗读语速", selection: $speechSpeed) {
                        Text("0.85x 慢速精听").tag(0.43)
                        Text("1.0x 考场自然语速（推荐）").tag(0.50)
                        Text("1.15x 高阶母语节奏").tag(0.55)
                    }

                    if !availableVoices.isEmpty {
                        Picker("选择具体发音人", selection: $selectedVoiceID) {
                            Text("自动选择最高清人声").tag("")
                            ForEach(availableVoices) { voice in
                                Text("\(voice.name)（\(voice.qualityBadge)）").tag(voice.identifier)
                            }
                        }
                    }

                    Button {
                        audioManager.speakEnglish(
                            "Good afternoon. In this part of the test, I would like to ask you a few questions about your daily routine and hometown."
                        )
                    } label: {
                        Label(audioManager.isSpeakingTTS ? "正在播放考官试听..." : "试听当前英文考官读音", systemImage: "speaker.wave.3.fill")
                            .foregroundStyle(TalkaaTheme.brandIndigo)
                    }

                    // 提示如何免费下载 Apple 真人神经语音包（实现 100% 离线真人主播级英音）
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: hasNeuralVoice ? "checkmark.circle.fill" : "sparkles")
                            .foregroundStyle(hasNeuralVoice ? TalkaaTheme.emerald : TalkaaTheme.amber)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(hasNeuralVoice ? "已检测到高保真神经语音包" : "解锁 100% 离线真人主播级英音")
                                .font(.caption.bold())
                            Text(hasNeuralVoice
                                 ? "系统已自动优先调用您 iPhone 上安装的「高级/增强」神经语音，发声自然流畅。"
                                 : "前往 iPhone「设置 → 辅助功能 → 朗读内容 → 声音 → 英语 → 英语(英国)」免费下载 Serena（高级）或 Stephanie（增强）语音包，回到本 App 即刻自动生效！")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("英文考官与跟读发音质量")
                }

                // 3. 可选：Gemini 云端直连配置
                Section {
                    HStack {
                        Image(systemName: hasStoredKey ? "checkmark.shield.fill" : "key.fill")
                            .foregroundStyle(hasStoredKey ? TalkaaTheme.emerald : Color.secondary)
                        Text(hasStoredKey ? "API Key 已加密存于本机 Keychain" : "未配置 API Key（离线模式不受影响）")
                            .font(.subheadline)
                    }

                    SecureField("可选：粘贴 Google AI Studio API Key (AIza...)", text: $apiKeyInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    HStack {
                        Button("保存到 Keychain") {
                            saveKey()
                        }
                        .disabled(apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Spacer()

                        if hasStoredKey {
                            Button("清除 Key", role: .destructive) {
                                KeychainManager.shared.deleteAPIKey()
                                hasStoredKey = false
                                engineModeRaw = AIEngineMode.offline.rawValue
                                statusMessage = "已清除 API Key 并切回本地独立模式。"
                            }
                        }
                    }

                    HStack {
                        Text("云端模型名称")
                        Spacer()
                        TextField("gemini-4-neon", text: $modelName)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .foregroundStyle(TalkaaTheme.brandIndigo)
                    }
                } header: {
                    Text("云端 Gemini 增强配置（可选）")
                }

                // 4. 题库导入
                Section("题库管理") {
                    Button {
                        showingImporter = true
                    } label: {
                        Label("导入外部当季雅思真题 JSON 包", systemImage: "square.and.arrow.down")
                    }
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(TalkaaTheme.brandIndigo)
                    }
                }
            }
            .navigationTitle("设置与语音中心")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        audioManager.stopTTS()
                        dismiss()
                    }
                }
            }
            .onAppear {
                hasStoredKey = (KeychainManager.shared.loadAPIKey() != nil)
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        do {
                            let count = try QuestionBankSeeder.importExternalJSON(from: url, modelContext: modelContext)
                            statusMessage = "成功导入 \(count) 道当季新题！"
                        } catch {
                            statusMessage = "导入失败：\(error.localizedDescription)"
                        }
                    }
                case .failure(let error):
                    statusMessage = "文件选择取消或失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func saveKey() {
        do {
            try KeychainManager.shared.saveAPIKey(apiKeyInput)
            apiKeyInput = ""
            hasStoredKey = true
            statusMessage = "API Key 已安全加密存入本机 Keychain！"
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}

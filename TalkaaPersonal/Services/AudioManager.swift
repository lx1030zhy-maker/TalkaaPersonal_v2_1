import Foundation
import AVFoundation
import Speech
import Observation

/// 语音质量等级描述，用于在设置页向用户展示当前语音包清晰度
struct VoiceOption: Identifiable, Hashable, Sendable {
    let identifier: String
    let name: String
    let language: String
    let qualityRank: Int // 3 = Premium, 2 = Enhanced, 1 = Default

    var id: String { identifier }

    var qualityBadge: String {
        switch qualityRank {
        case 3: return "高级真人神经音"
        case 2: return "增强自然音"
        default: return "基础系统音"
        }
    }
}

/// 负责 .m4a 音频录制、实时分贝波形、毫秒级切片播放、真人级神经英文朗读及中文语音转文字
/// 已针对 Swift 6 Strict Concurrency 全面加固，杜绝麦克风与音频线程闪退
@MainActor
@Observable
final class AudioManager: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    // 录音状态
    var isRecording = false
    var currentAmplitude: Float = 0.0
    var waveformSamples: [Float] = Array(repeating: 0.08, count: 36)
    var recordingDuration: TimeInterval = 0
    var lastRecordedFileURL: URL?

    // 播放状态
    var isPlayingAudio = false
    var isPlayingSegment = false
    var isSpeakingTTS = false
    var playbackProgress: Double = 0

    // 语音转文字状态（用于“说你自己的故事”中文输入）
    var isDictating = false
    var dictatedText = ""

    var errorMessage: String?

    private var audioRecorder: AVAudioRecorder?
    private var audioPlayer: AVAudioPlayer?
    private let speechSynthesizer = AVSpeechSynthesizer()

    private var meteringTask: Task<Void, Never>?
    private var segmentStopTask: Task<Void, Never>?
    private var playbackProgressTask: Task<Void, Never>?
    private var ttsCompletion: (() -> Void)?

    // Speech-to-Text
    private var audioEngine: AVAudioEngine?
    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    override init() {
        super.init()
        speechSynthesizer.delegate = self
    }

    // MARK: - 权限申请（Swift 6 并发安全，绝不在非主线程触发隔离崩溃）

    func requestMicrophonePermission() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return true
        case .denied:
            return false
        case .undetermined:
            return await Self.requestMicPermissionSafe()
        @unknown default:
            return false
        }
    }

    nonisolated private static func requestMicPermissionSafe() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    nonisolated static func requestSpeechPermissionSafe() async -> Bool {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current == .authorized { return true }
        if current == .denied || current == .restricted { return false }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    // MARK: - 录制 24kHz 单声道 .m4a AAC 音频

    func startRecording(filePrefix: String = "practice") async -> URL? {
        stopAllPlayback()
        if isDictating { stopChineseDictation() }

        let granted = await requestMicrophonePermission()
        guard granted else {
            errorMessage = "未获得麦克风权限，请前往 iPhone「设置 → Talkaa 个人版」开启麦克风开关。"
            return nil
        }

        do {
            try configureAudioSessionForRecording()

            let safePrefix = filePrefix.replacingOccurrences(of: " ", with: "_")
            let fileName = "\(safePrefix)_\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString.prefix(6)).m4a"
            let fileURL = AudioStorageHelper.recordingsDirectory.appendingPathComponent(fileName)

            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 24_000,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                AVEncoderBitRateKey: 64_000
            ]

            let recorder = try AVAudioRecorder(url: fileURL, settings: settings)
            recorder.isMeteringEnabled = true
            guard recorder.prepareToRecord(), recorder.record() else {
                errorMessage = "麦克风硬件初始化失败，请关闭其他占用麦克风的 App 后重试。"
                return nil
            }

            self.audioRecorder = recorder
            self.lastRecordedFileURL = fileURL
            self.isRecording = true
            self.recordingDuration = 0
            self.waveformSamples = Array(repeating: 0.08, count: 36)
            self.errorMessage = nil

            startMeteringLoop()
            return fileURL
        } catch {
            errorMessage = "启动录音失败：\(error.localizedDescription)"
            isRecording = false
            return nil
        }
    }

    private func configureAudioSessionForRecording() throws {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP]
            )
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            // 部分蓝牙耳机或外设组合可能不支持全部选项，降级到最稳定基础模式
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
        }
    }

    func stopRecording() -> (url: URL, duration: TimeInterval)? {
        meteringTask?.cancel()
        meteringTask = nil

        guard let recorder = audioRecorder else { return nil }
        let finalDuration = max(recorder.currentTime, recordingDuration)
        let url = recorder.url
        recorder.stop()
        self.audioRecorder = nil
        self.isRecording = false
        self.currentAmplitude = 0
        self.lastRecordedFileURL = url

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        return (url, finalDuration)
    }

    func cancelRecording() {
        meteringTask?.cancel()
        meteringTask = nil
        if let recorder = audioRecorder {
            let url = recorder.url
            recorder.stop()
            try? FileManager.default.removeItem(at: url)
        }
        audioRecorder = nil
        isRecording = false
        currentAmplitude = 0
        recordingDuration = 0
    }

    private func startMeteringLoop() {
        meteringTask?.cancel()
        meteringTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let recorder = self.audioRecorder, recorder.isRecording else { break }
                recorder.updateMeters()
                let power = recorder.averagePower(forChannel: 0)
                let normalized = Self.normalizeDecibels(power)
                self.currentAmplitude = normalized
                self.recordingDuration = recorder.currentTime
                var samples = self.waveformSamples
                if !samples.isEmpty { samples.removeFirst() }
                samples.append(max(0.08, normalized))
                self.waveformSamples = samples
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    private static func normalizeDecibels(_ dB: Float) -> Float {
        let minDb: Float = -55.0
        if dB < minDb { return 0.06 }
        if dB >= 0 { return 1.0 }
        let linear = (dB - minDb) / abs(minDb)
        return pow(linear, 1.3)
    }

    // MARK: - 毫秒级时间戳精准切片回放（点词回放核心）

    func playSegment(url: URL, startMs: Int, endMs: Int) {
        stopAllPlayback()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)

            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.prepareToPlay()

            let safeStart = max(0, (Double(startMs) - 45.0) / 1000.0)
            let safeEnd = min(player.duration, (Double(endMs) + 65.0) / 1000.0)
            let clipDuration = max(0.24, safeEnd - safeStart)

            player.currentTime = safeStart
            player.play()

            self.audioPlayer = player
            self.isPlayingAudio = true
            self.isPlayingSegment = true

            segmentStopTask?.cancel()
            segmentStopTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(Int(clipDuration * 1000)))
                guard !Task.isCancelled else { return }
                self?.stopAudioPlayer()
            }
        } catch {
            errorMessage = "切片音频播放失败：\(error.localizedDescription)"
        }
    }

    func playFullAudio(url: URL) {
        stopAllPlayback()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)

            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.prepareToPlay()
            player.play()

            self.audioPlayer = player
            self.isPlayingAudio = true
            self.isPlayingSegment = false
            self.playbackProgress = 0

            playbackProgressTask?.cancel()
            playbackProgressTask = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self, let p = self.audioPlayer, p.isPlaying else { break }
                    self.playbackProgress = p.duration > 0 ? (p.currentTime / p.duration) : 0
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        } catch {
            errorMessage = "原声播放失败：\(error.localizedDescription)"
        }
    }

    func stopAudioPlayer() {
        segmentStopTask?.cancel()
        playbackProgressTask?.cancel()
        audioPlayer?.stop()
        audioPlayer = nil
        isPlayingAudio = false
        isPlayingSegment = false
        playbackProgress = 0
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlayingAudio = false
            self.isPlayingSegment = false
            self.playbackProgress = 0
        }
    }

    // MARK: - 真人级神经英文朗读引擎（自动优先 Apple Premium / Enhanced 语音包）

    /// 按清晰度降序返回当前 iPhone 已安装的可用英文人声列表
    static func availableVoices(for accent: String) -> [VoiceOption] {
        let preferredOrder: [String] = [
            "Stephanie", "Serena", "Jamie", "Daniel", "Oliver", "Kate", "Arthur", // en-GB
            "Zoe", "Ava", "Evan", "Nathan", "Samantha", "Allison", "Tom",          // en-US
            "Matilda", "Karen", "Lee"                                              // en-AU
        ]

        let voices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased() == accent.lowercased() }
            .filter { !$0.name.lowercased().contains("eloquence") && !$0.identifier.contains("eloquence") }

        let mapped = voices.map { v -> VoiceOption in
            let rank: Int
            if v.quality == .premium {
                rank = 3
            } else if v.quality == .enhanced {
                rank = 2
            } else {
                rank = 1
            }
            return VoiceOption(identifier: v.identifier, name: v.name, language: v.language, qualityRank: rank)
        }

        return mapped.sorted { a, b in
            if a.qualityRank != b.qualityRank {
                return a.qualityRank > b.qualityRank
            }
            let idxA = preferredOrder.firstIndex(where: { a.name.contains($0) }) ?? 999
            let idxB = preferredOrder.firstIndex(where: { b.name.contains($0) }) ?? 999
            if idxA != idxB { return idxA < idxB }
            return a.name < b.name
        }
    }

    static func hasHighQualityVoiceInstalled(for accent: String) -> Bool {
        availableVoices(for: accent).contains { $0.qualityRank >= 2 }
    }

    static func resolveBestVoice(accent: String? = nil, preferredIdentifier: String? = nil) -> AVSpeechSynthesisVoice? {
        let targetAccent = accent ?? (UserDefaults.standard.string(forKey: "examiner_accent") ?? "en-GB")
        let savedID = preferredIdentifier ?? (UserDefaults.standard.string(forKey: "selected_voice_identifier") ?? "")

        if !savedID.isEmpty, let explicit = AVSpeechSynthesisVoice(identifier: savedID) {
            if explicit.language.lowercased() == targetAccent.lowercased() {
                return explicit
            }
        }

        if let best = availableVoices(for: targetAccent).first,
           let voice = AVSpeechSynthesisVoice(identifier: best.identifier) {
            return voice
        }

        return AVSpeechSynthesisVoice(language: targetAccent) ?? AVSpeechSynthesisVoice(language: "en-GB")
    }

    func speakEnglish(
        _ text: String,
        rateOverride: Float? = nil,
        voiceIdentifierOverride: String? = nil,
        onFinished: (() -> Void)? = nil
    ) {
        stopAllPlayback()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {}

        // 清洗符号，确保英文朗读自然断句不卡顿
        let normalized = text
            .replacingOccurrences(of: "•", with: "")
            .replacingOccurrences(of: "->", with: ", then ")
            .replacingOccurrences(of: "→", with: ", then ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !normalized.isEmpty else {
            onFinished?()
            return
        }

        let speedPreset = UserDefaults.standard.double(forKey: "examiner_speech_speed")
        let defaultRate: Float = speedPreset > 0 ? Float(speedPreset) : 0.50

        let utterance = AVSpeechUtterance(string: normalized)
        utterance.voice = Self.resolveBestVoice(preferredIdentifier: voiceIdentifierOverride)
        utterance.rate = rateOverride ?? defaultRate
        utterance.pitchMultiplier = 1.0
        utterance.preUtteranceDelay = 0.06
        utterance.postUtteranceDelay = 0.12

        self.ttsCompletion = onFinished
        self.isSpeakingTTS = true
        speechSynthesizer.speak(utterance)
    }

    func stopTTS() {
        if speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .immediate)
        }
        isSpeakingTTS = false
        ttsCompletion = nil
    }

    func stopAllPlayback() {
        stopAudioPlayer()
        stopTTS()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeakingTTS = false
            let callback = self.ttsCompletion
            self.ttsCompletion = nil
            callback?()
        }
    }

    // MARK: - 中文语音转文字（Swift 6 线程安全封装，杜绝实时音频线程崩溃）

    private final class TapRequestBox: @unchecked Sendable {
        let request: SFSpeechAudioBufferRecognitionRequest
        init(_ request: SFSpeechAudioBufferRecognitionRequest) { self.request = request }
    }

    nonisolated private static func makeAudioTapBlock(box: TapRequestBox) -> AVAudioNodeTapBlock {
        return { buffer, _ in
            box.request.append(buffer)
        }
    }

    func startChineseDictation(onUpdate: @escaping @MainActor (String) -> Void) async {
        stopAllPlayback()
        let speechAuth = await Self.requestSpeechPermissionSafe()
        let micAuth = await requestMicrophonePermission()
        guard speechAuth && micAuth else {
            errorMessage = "需要开启麦克风与语音识别权限才能使用语音转文字。"
            return
        }

        stopChineseDictation()
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "当前系统语音识别暂不可用，请稍后重试。"
            return
        }
        self.speechRecognizer = recognizer

        do {
            try configureAudioSessionForRecording()

            let engine = AVAudioEngine()
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            self.audioEngine = engine
            self.recognitionRequest = request

            let inputNode = engine.inputNode
            let recordingFormat = inputNode.outputFormat(forBus: 0)
            guard recordingFormat.sampleRate > 0 && recordingFormat.channelCount > 0 else {
                errorMessage = "音频输入通道异常，请重新尝试。"
                stopChineseDictation()
                return
            }

            inputNode.removeTap(onBus: 0)
            let tapBlock = Self.makeAudioTapBlock(box: TapRequestBox(request))
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat, block: tapBlock)

            engine.prepare()
            try engine.start()
            isDictating = true
            dictatedText = ""
            errorMessage = nil

            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let formatted = result?.bestTranscription.formattedString
                let isFinal = result?.isFinal ?? false
                let hasError = (error != nil)
                Task { @MainActor in
                    guard let self else { return }
                    if let formatted {
                        self.dictatedText = formatted
                        onUpdate(formatted)
                    }
                    if hasError || isFinal {
                        self.stopChineseDictation()
                    }
                }
            }
        } catch {
            errorMessage = "语音识别启动失败：\(error.localizedDescription)"
            stopChineseDictation()
        }
    }

    func stopChineseDictation() {
        if let engine = audioEngine {
            if engine.isRunning {
                engine.stop()
            }
            engine.inputNode.removeTap(onBus: 0)
        }
        audioEngine = nil
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        isDictating = false
    }
}

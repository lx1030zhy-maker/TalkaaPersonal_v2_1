import SwiftUI
import SwiftData

struct MockExamView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var allQuestions: [IELTSQuestion]
    @Query(sort: \MockExamSessionRecord.createdAt, order: .reverse) private var mockHistory: [MockExamSessionRecord]

    enum ExamPhase: Equatable {
        case idle
        case part1(questionIndex: Int)
        case part2Prep(remaining: Int)
        case part2Speaking(remaining: Int)
        case generatingPart3
        case part3(questionIndex: Int)
        case evaluatingFinal
        case completed
    }

    @State private var phase: ExamPhase = .idle
    @State private var audioManager = AudioManager()
    @State private var isLocked = false

    @State private var examStartDate = Date()
    @State private var part1Questions: [String] = []
    @State private var part1TopicNames: [String] = []
    @State private var part2Question: IELTSQuestion?
    @State private var part2Notes = ""
    @State private var part2AudioURL: URL?
    @State private var part3Questions: [String] = []
    @State private var collectedAudioURLs: [URL] = []

    @State private var timerTask: Task<Void, Never>?
    @State private var errorMessage: String?
    @State private var latestMockRecord: MockExamSessionRecord?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    switch phase {
                    case .idle:
                        idleLandingSection
                        historySection
                    case .part1(let index):
                        stageHeader(stage: "Stage 1 / 3 · Part 1 日常问答", progress: Double(index + 1) / Double(max(1, part1Questions.count)))
                        examinerPromptCard(
                            badge: "第 \(index + 1) / \(part1Questions.count) 题",
                            text: part1Questions.indices.contains(index) ? part1Questions[index] : ""
                        )
                        mockRecorderCard(nextActionTitle: index + 1 < part1Questions.count ? "提交并进入下一问" : "完成 Part 1，进入 Part 2") { url in
                            collectedAudioURLs.append(url)
                            if index + 1 < part1Questions.count {
                                advanceToPart1(index: index + 1)
                            } else {
                                startPart2Prep()
                            }
                        }
                    case .part2Prep(let remaining):
                        stageHeader(stage: "Stage 2 / 3 · Part 2 1分钟准备", progress: Double(60 - remaining) / 60.0)
                        part2CueCardView(countdown: remaining, isSpeaking: false)
                    case .part2Speaking(let remaining):
                        stageHeader(stage: "Stage 2 / 3 · Part 2 2分钟陈述录音", progress: Double(120 - remaining) / 120.0)
                        part2CueCardView(countdown: remaining, isSpeaking: true)
                    case .generatingPart3:
                        loadingCard(
                            title: "考官正在整理您的 Part 2 思路...",
                            subtitle: "正在生成 4–5 道层层递进的 Part 3 深度追问"
                        )
                    case .part3(let index):
                        stageHeader(stage: "Stage 3 / 3 · Part 3 考官深度追问", progress: Double(index + 1) / Double(max(1, part3Questions.count)))
                        examinerPromptCard(
                            badge: "追问 \(index + 1) / \(part3Questions.count)",
                            text: part3Questions.indices.contains(index) ? part3Questions[index] : ""
                        )
                        mockRecorderCard(nextActionTitle: index + 1 < part3Questions.count ? "提交并听下一追问" : "结束模考并生成成绩单") { url in
                            collectedAudioURLs.append(url)
                            if index + 1 < part3Questions.count {
                                advanceToPart3(index: index + 1)
                            } else {
                                finishAndEvaluateMockExam()
                            }
                        }
                    case .evaluatingFinal:
                        loadingCard(
                            title: "正在汇总三阶段音频生成《全真模考成绩单》...",
                            subtitle: "全面评估流利度、发音、词汇与语法四维表现"
                        )
                    case .completed:
                        if let record = latestMockRecord {
                            MockExamReportCard(record: record)
                            Button("返回模考大厅") {
                                resetExam()
                            }
                            .buttonStyle(GradientPrimaryButtonStyle())
                        }
                    }

                    if let errorMessage = errorMessage ?? audioManager.errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(TalkaaTheme.coral)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(TalkaaTheme.coral.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("1:1 全真模考")
            .toolbar {
                if phase != .idle && phase != .completed {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("退出模考", role: .destructive) {
                            resetExam()
                        }
                    }
                }
            }
            .onDisappear {
                timerTask?.cancel()
                LiveActivityManager.shared.endCountdown()
                audioManager.stopAllPlayback()
            }
        }
    }

    private var idleLandingSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    ExaminerVoiceOrb(isSpeaking: false, size: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("IELTS 口语全真考场")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                        Text("真人感英音考官连续发问 · 完整三阶段连考归档")
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.84))
                    }
                    Spacer()
                }
                EngineModePill()
                    .foregroundStyle(.white)
            }
            .padding(20)
            .background(TalkaaTheme.heroGradient)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

            VStack(alignment: .leading, spacing: 12) {
                stageBullet(num: "1", title: "Stage 1 · Part 1 日常问答", desc: "随机抽取 2–3 个当季话题共 6 问，考官语音连续发问。")
                stageBullet(num: "2", title: "Stage 2 · Part 2 话题卡陈述", desc: "1 分钟倒计时草稿准备 → 提示音后自动开启 2 分钟陈述录音。")
                stageBullet(num: "3", title: "Stage 3 · Part 3 深度追问", desc: "围绕你的 Part 2 主题展开 4–5 题抽象思辨追问，考后生成成绩单。")
            }
            .padding(16)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))

            Button {
                startFullMockExam()
            } label: {
                Label("立即进入全真模考", systemImage: "play.fill")
            }
            .buttonStyle(GradientPrimaryButtonStyle())
        }
        .premiumCard(cornerRadius: 24, padding: 18)
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("历史全真模考归档")
                .font(.headline)
                .padding(.horizontal, 4)
            if mockHistory.isEmpty {
                Text("暂无模考记录，完成首次全真模考后将永久归档于此。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .premiumCard(cornerRadius: 18, padding: 16)
            } else {
                ForEach(mockHistory) { record in
                    NavigationLink(destination: ScrollView { MockExamReportCard(record: record).padding() }.background(Color(.systemGroupedBackground)).navigationTitle("模考成绩单")) {
                        HStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .fill(TalkaaTheme.brandIndigo.opacity(0.12))
                                    .frame(width: 48, height: 48)
                                Text(String(format: "%.1f", record.overallBand))
                                    .font(.subheadline.bold().monospacedDigit())
                                    .foregroundStyle(TalkaaTheme.brandIndigo)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.part2TopicTitle)
                                    .font(.subheadline.bold())
                                    .lineLimit(1)
                                Text("\(record.createdAt.formatted(date: .abbreviated, time: .shortened)) · 约 \(max(1, Int(record.totalDurationSeconds / 60))) 分钟")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .premiumCard(cornerRadius: 18, padding: 14)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func stageHeader(stage: String, progress: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(stage)
                    .font(.subheadline.bold())
                    .foregroundStyle(TalkaaTheme.brandIndigo)
                Spacer()
                Text("\(Int(min(max(progress, 0), 1) * 100))%")
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: min(max(progress, 0), 1))
                .tint(TalkaaTheme.brandIndigo)
        }
        .premiumCard(cornerRadius: 18, padding: 14)
    }

    private func examinerPromptCard(badge: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ExaminerVoiceOrb(isSpeaking: audioManager.isSpeakingTTS, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(badge)
                        .font(.caption2.bold())
                        .foregroundStyle(TalkaaTheme.brandIndigo)
                    Text(audioManager.isSpeakingTTS ? "考官提问中..." : "点击右侧按钮可重听本题")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    audioManager.speakEnglish(text)
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .padding(10)
                        .background(TalkaaTheme.brandIndigo.opacity(0.12))
                        .foregroundStyle(TalkaaTheme.brandIndigo)
                        .clipShape(Circle())
                }
            }
            Divider()
            Text(text)
                .font(.title3.bold())
                .lineSpacing(4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .premiumCard(cornerRadius: 22, padding: 18)
    }

    private func mockRecorderCard(nextActionTitle: String, onRecorded: @escaping (URL) -> Void) -> some View {
        VStack(spacing: 12) {
            PulsingRecordButton(
                isRecording: audioManager.isRecording,
                amplitude: audioManager.currentAmplitude,
                waveformSamples: audioManager.waveformSamples,
                duration: audioManager.recordingDuration,
                isLocked: $isLocked,
                onStart: {
                    Task { _ = await audioManager.startRecording(filePrefix: "mock") }
                },
                onStop: {
                    isLocked = false
                    if let res = audioManager.stopRecording() {
                        onRecorded(res.url)
                    }
                },
                onCancel: {
                    isLocked = false
                    audioManager.cancelRecording()
                }
            )
            Text(nextActionTitle)
                .font(.caption.bold())
                .foregroundStyle(TalkaaTheme.brandIndigo)
        }
        .frame(maxWidth: .infinity)
        .premiumCard(cornerRadius: 22, padding: 18)
    }

    private func part2CueCardView(countdown: Int, isSpeaking: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(isSpeaking ? "2分钟陈述录音中" : "1分钟构思准备",
                      systemImage: isSpeaking ? "mic.fill" : "timer")
                    .font(.subheadline.bold())
                    .foregroundStyle(isSpeaking ? TalkaaTheme.coral : TalkaaTheme.brandIndigo)
                Spacer()
                Text(String(format: "%02d:%02d", countdown / 60, countdown % 60))
                    .font(.system(.title2, design: .rounded, weight: .heavy).monospacedDigit())
                    .foregroundStyle(isSpeaking ? TalkaaTheme.coral : TalkaaTheme.brandIndigo)
            }

            if let q = part2Question {
                Text(q.topicTitle)
                    .font(.headline)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(q.cueCardBullets, id: \.self) { bullet in
                        HStack(alignment: .top, spacing: 8) {
                            Circle().fill(TalkaaTheme.brandViolet).frame(width: 6, height: 6).padding(.top, 6)
                            Text(bullet).font(.subheadline)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(TalkaaTheme.brandIndigo.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            Text("考场草稿纸")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            TextField("快速写下关键词与结构提纲...", text: $part2Notes, axis: .vertical)
                .lineLimit(3...6)
                .padding(12)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))

            if isSpeaking {
                HStack(spacing: 3.5) {
                    ForEach(Array(audioManager.waveformSamples.enumerated()), id: \.offset) { _, s in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(TalkaaTheme.recordingGradient)
                            .frame(width: 4, height: max(6, CGFloat(s) * 38))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 42)

                Button {
                    completePart2Speaking()
                } label: {
                    Text("结束陈述并进入 Part 3 追问")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                }
                .buttonStyle(.borderedProminent)
                .tint(TalkaaTheme.coral)
            } else {
                Button("跳过剩余准备时间，立即开始 2 分钟陈述") {
                    startPart2Speaking()
                }
                .font(.caption.bold())
                .frame(maxWidth: .infinity)
                .buttonStyle(.bordered)
                .tint(TalkaaTheme.brandIndigo)
            }
        }
        .premiumCard(cornerRadius: 22, padding: 18)
    }

    private func loadingCard(title: String, subtitle: String) -> some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large).tint(TalkaaTheme.brandIndigo)
            Text(title).font(.headline).multilineTextAlignment(.center)
            Text(subtitle).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .premiumCard(cornerRadius: 22, padding: 32)
    }

    private func stageBullet(num: String, title: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(num)
                .font(.caption.bold())
                .frame(width: 24, height: 24)
                .background(TalkaaTheme.primaryButtonGradient)
                .foregroundStyle(.white)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(desc).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 状态机流转

    private func startFullMockExam() {
        errorMessage = nil
        collectedAudioURLs = []
        part2Notes = ""
        part2AudioURL = nil
        part3Questions = []
        examStartDate = Date()

        let p1Pool = allQuestions.filter { $0.part == .part1 }.shuffled()
        let pickedP1 = Array(p1Pool.prefix(3))
        part1TopicNames = pickedP1.map(\.topicTitle)
        var qList: [String] = []
        for topic in pickedP1 {
            qList.append(contentsOf: topic.subQuestions.prefix(2))
        }
        if qList.isEmpty {
            qList = [
                "Do you work or are you a student?",
                "What do you like most about your hometown?",
                "Which mobile app do you use most frequently every day?",
                "Do you prefer drinking coffee or tea?"
            ]
        }
        part1Questions = Array(qList.prefix(6))
        part2Question = allQuestions.filter { $0.part == .part2 }.randomElement()
        advanceToPart1(index: 0)
    }

    private func advanceToPart1(index: Int) {
        phase = .part1(questionIndex: index)
        if part1Questions.indices.contains(index) {
            audioManager.speakEnglish(part1Questions[index])
        }
    }

    private func startPart2Prep() {
        timerTask?.cancel()
        phase = .part2Prep(remaining: 60)
        let title = part2Question?.topicTitle ?? "Part 2 Cue Card"
        audioManager.speakEnglish("Now let's move on to Part 2. You have one minute to prepare your talk about: \(title).")
        LiveActivityManager.shared.startPart2Countdown(topicTitle: title, isSpeakingPhase: false, durationSeconds: 60)

        timerTask = Task {
            var remaining = 60
            while remaining > 0 && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                remaining -= 1
                phase = .part2Prep(remaining: remaining)
            }
            if !Task.isCancelled {
                startPart2Speaking()
            }
        }
    }

    private func startPart2Speaking() {
        timerTask?.cancel()
        phase = .part2Speaking(remaining: 120)
        let title = part2Question?.topicTitle ?? "Part 2 Cue Card"
        LiveActivityManager.shared.startPart2Countdown(topicTitle: title, isSpeakingPhase: true, durationSeconds: 120)

        audioManager.speakEnglish("Your one minute preparation time is over. Please start speaking now.") {
            Task { @MainActor in
                _ = await audioManager.startRecording(filePrefix: "mock_part2")
            }
        }

        timerTask = Task {
            var remaining = 120
            while remaining > 0 && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                remaining -= 1
                phase = .part2Speaking(remaining: remaining)
            }
            if !Task.isCancelled {
                completePart2Speaking()
            }
        }
    }

    private func completePart2Speaking() {
        timerTask?.cancel()
        LiveActivityManager.shared.endCountdown()
        if let res = audioManager.stopRecording() {
            part2AudioURL = res.url
            collectedAudioURLs.append(res.url)
        }
        phase = .generatingPart3

        Task {
            do {
                if let p2URL = part2AudioURL {
                    let followUp = try await AIEngineRouter.shared.generatePart3FollowUpQuestions(
                        part2AudioURL: p2URL,
                        part2TopicTitle: part2Question?.topicTitle ?? "General Topic"
                    )
                    part3Questions = Array(followUp.questions.prefix(5))
                }
                if part3Questions.isEmpty {
                    part3Questions = fallbackPart3Questions()
                }
                advanceToPart3(index: 0)
            } catch {
                part3Questions = fallbackPart3Questions()
                advanceToPart3(index: 0)
            }
        }
    }

    private func advanceToPart3(index: Int) {
        phase = .part3(questionIndex: index)
        if part3Questions.indices.contains(index) {
            audioManager.speakEnglish(part3Questions[index])
        }
    }

    private func finishAndEvaluateMockExam() {
        phase = .evaluatingFinal
        Task {
            do {
                let dto = try await AIEngineRouter.shared.evaluateFullMockExam(
                    audioURLs: collectedAudioURLs,
                    part1Summary: part1TopicNames.joined(separator: "、"),
                    part2Topic: part2Question?.topicTitle ?? "Part 2 Topic",
                    part3Questions: part3Questions
                )

                let totalDuration = Date().timeIntervalSince(examStartDate)
                let record = MockExamSessionRecord(
                    totalDurationSeconds: totalDuration,
                    part1TopicsSummary: part1TopicNames.joined(separator: "、"),
                    part2TopicTitle: part2Question?.topicTitle ?? "Part 2 Topic",
                    part2Notes: part2Notes,
                    part3Questions: part3Questions,
                    audioFileNames: collectedAudioURLs.map(\.lastPathComponent),
                    dto: dto
                )
                modelContext.insert(record)
                try? modelContext.save()

                latestMockRecord = record
                phase = .completed
            } catch {
                errorMessage = "模考评分失败：\(error.localizedDescription)"
                phase = .idle
            }
        }
    }

    private func fallbackPart3Questions() -> [String] {
        allQuestions.filter { $0.part == .part3 }.randomElement()?.subQuestions ?? [
            "How have people's attitudes toward this topic changed over the past two decades?",
            "Do you think younger and older generations view this differently?",
            "What role should education or government play in addressing related challenges?",
            "How might technology reshape this aspect of society in the future?"
        ]
    }

    private func resetExam() {
        timerTask?.cancel()
        audioManager.stopAllPlayback()
        if audioManager.isRecording { audioManager.cancelRecording() }
        LiveActivityManager.shared.endCountdown()
        phase = .idle
        errorMessage = nil
    }
}

struct MockExamReportCard: View {
    let record: MockExamSessionRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 12) {
                Text("IELTS 全真模拟考试成绩单")
                    .font(.caption.bold())
                    .tracking(1)
                    .foregroundStyle(.secondary)
                BandRingGauge(score: record.overallBand, size: 132, lineWidth: 12)
                Text("平均语速 \(record.wpm) WPM · 异常停顿 \(record.longPausesCount) 次")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .premiumCard(cornerRadius: 24, padding: 20)

            RadarChartView(
                fluency: record.fluencyScore,
                pronunciation: record.pronunciationScore,
                lexical: record.lexicalScore,
                grammar: record.grammarScore
            )
            .premiumCard(cornerRadius: 22, padding: 16)

            VStack(alignment: .leading, spacing: 8) {
                Text("本场考题回顾").font(.headline)
                Text("• Part 1：\(record.part1TopicsSummary)").font(.subheadline)
                Text("• Part 2：\(record.part2TopicTitle)").font(.subheadline)
                Text("• Part 3 追问（\(record.part3Questions.count) 题）：").font(.subheadline.bold())
                ForEach(record.part3Questions, id: \.self) { q in
                    Text("   - \(q)").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .premiumCard(cornerRadius: 22, padding: 18)

            VStack(alignment: .leading, spacing: 12) {
                Text("考官四维深度点评").font(.headline)
                feedbackBlock("流利度与连贯性 (\(String(format: "%.1f", record.fluencyScore)))", record.fluencyFeedbackZh)
                feedbackBlock("发音表现 (\(String(format: "%.1f", record.pronunciationScore)))", record.pronunciationFeedbackZh)
                feedbackBlock("词汇多样性 (\(String(format: "%.1f", record.lexicalScore)))", record.lexicalFeedbackZh)
                feedbackBlock("语法广度与准确性 (\(String(format: "%.1f", record.grammarScore)))", record.grammarFeedbackZh)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .premiumCard(cornerRadius: 22, padding: 18)
        }
    }

    private func feedbackBlock(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.bold()).foregroundStyle(TalkaaTheme.brandIndigo)
            Text(body).font(.footnote).foregroundStyle(.secondary).lineSpacing(3)
        }
    }
}

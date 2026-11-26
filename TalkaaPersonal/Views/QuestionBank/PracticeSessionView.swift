import SwiftUI
import SwiftData

struct PracticeSessionView: View {
    @Environment(\.modelContext) private var modelContext
    let question: IELTSQuestion

    @State private var audioManager = AudioManager()
    @State private var selectedSubQuestionIndex = 0
    @State private var isLocked = false
    @State private var isEvaluating = false
    @State private var evaluationError: String?
    @State private var latestRecord: PracticeRecord?
    @State private var showingCustomAnswerSheet = false

    @State private var prepRemaining = 60
    @State private var isPrepping = false
    @State private var prepNotes = ""
    @State private var prepTimerTask: Task<Void, Never>?

    private var activePromptText: String {
        if !question.subQuestions.isEmpty, selectedSubQuestionIndex < question.subQuestions.count {
            return question.subQuestions[selectedSubQuestionIndex]
        }
        return question.promptText
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                questionCard

                if question.part == .part2 {
                    part2PrepCard
                }

                // 录音控制台卡片
                VStack(spacing: 14) {
                    HStack {
                        EngineModePill()
                        Spacer()
                        if audioManager.isRecording {
                            Text("24kHz · AAC 清晰收音")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    if isEvaluating {
                        VStack(spacing: 14) {
                            ProgressView()
                                .controlSize(.large)
                                .tint(TalkaaTheme.brandIndigo)
                            Text("正在分析您的英文语音表现...")
                                .font(.subheadline.bold())
                            Text("正在计算 WPM 语速、长停顿、逐词时间戳与四维评分")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                    } else {
                        PulsingRecordButton(
                            isRecording: audioManager.isRecording,
                            amplitude: audioManager.currentAmplitude,
                            waveformSamples: audioManager.waveformSamples,
                            duration: audioManager.recordingDuration,
                            isLocked: $isLocked,
                            onStart: {
                                stopPrepTimer()
                                Task {
                                    let url = await audioManager.startRecording(filePrefix: question.questionCode)
                                    if url != nil && question.part == .part2 {
                                        LiveActivityManager.shared.startPart2Countdown(
                                            topicTitle: question.topicTitle,
                                            isSpeakingPhase: true,
                                            durationSeconds: 120
                                        )
                                    }
                                }
                            },
                            onStop: {
                                isLocked = false
                                LiveActivityManager.shared.endCountdown()
                                if let result = audioManager.stopRecording() {
                                    submitForEvaluation(audioURL: result.url, duration: result.duration)
                                }
                            },
                            onCancel: {
                                isLocked = false
                                LiveActivityManager.shared.endCountdown()
                                audioManager.cancelRecording()
                            }
                        )
                    }
                }
                .premiumCard(cornerRadius: 24, padding: 18)

                if let err = evaluationError ?? audioManager.errorMessage {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(TalkaaTheme.amber)
                        Text(err)
                            .font(.footnote)
                            .foregroundStyle(.primary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(TalkaaTheme.amber.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }

                if !question.practiceRecords.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("本题历史评分档案")
                            .font(.headline)
                            .padding(.horizontal, 4)

                        ForEach(question.practiceRecords.sorted(by: { $0.createdAt > $1.createdAt })) { record in
                            NavigationLink(destination: EvaluationResultView(record: record)) {
                                HStack(spacing: 14) {
                                    ZStack {
                                        Circle()
                                            .fill(TalkaaTheme.brandIndigo.opacity(0.12))
                                            .frame(width: 46, height: 46)
                                        Text(String(format: "%.1f", record.overallBand))
                                            .font(.subheadline.bold().monospacedDigit())
                                            .foregroundStyle(TalkaaTheme.brandIndigo)
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(record.createdAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.subheadline.bold())
                                        Text("语速 \(record.wpm) WPM · 异常停顿 \(record.longPausesCount) 次 · \(Int(record.durationSeconds))秒")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.bold())
                                        .foregroundStyle(.tertiary)
                                }
                                .premiumCard(cornerRadius: 18, padding: 14)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(question.part.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingCustomAnswerSheet = true
                } label: {
                    Label("定制答案", systemImage: "wand.and.stars")
                        .font(.subheadline.bold())
                        .foregroundStyle(TalkaaTheme.brandIndigo)
                }
            }
        }
        .navigationDestination(item: $latestRecord) { record in
            EvaluationResultView(record: record)
        }
        .sheet(isPresented: $showingCustomAnswerSheet) {
            NavigationStack {
                CustomAnswerView(preselectedQuestion: question)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("关闭") { showingCustomAnswerSheet = false }
                        }
                    }
            }
        }
        .onDisappear {
            stopPrepTimer()
            audioManager.stopAllPlayback()
            LiveActivityManager.shared.endCountdown()
        }
    }

    private var questionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ExaminerVoiceOrb(isSpeaking: audioManager.isSpeakingTTS, size: 46)
                    .onTapGesture {
                        if audioManager.isSpeakingTTS {
                            audioManager.stopTTS()
                        } else {
                            audioManager.speakEnglish(activePromptText)
                        }
                    }

                VStack(alignment: .leading, spacing: 3) {
                    Text(question.category)
                        .font(.caption2.bold())
                        .foregroundStyle(TalkaaTheme.brandIndigo)
                    Text(audioManager.isSpeakingTTS ? "AI 考官正在自然英音读题..." : "轻点左侧光球或右侧按钮听考官读题")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    if audioManager.isSpeakingTTS {
                        audioManager.stopTTS()
                    } else {
                        audioManager.speakEnglish(activePromptText)
                    }
                } label: {
                    Image(systemName: audioManager.isSpeakingTTS ? "stop.fill" : "speaker.wave.2.fill")
                        .font(.subheadline.bold())
                        .padding(10)
                        .background(TalkaaTheme.brandIndigo.opacity(0.12))
                        .foregroundStyle(TalkaaTheme.brandIndigo)
                        .clipShape(Circle())
                }
            }

            Divider()

            Text(question.topicTitle)
                .font(.title3.bold())

            Text(activePromptText)
                .font(.body)
                .lineSpacing(4)
                .foregroundStyle(.primary)

            if !question.cueCardBullets.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("YOU SHOULD SAY:")
                        .font(.caption2.bold())
                        .tracking(1.0)
                        .foregroundStyle(TalkaaTheme.brandIndigo)
                    ForEach(question.cueCardBullets, id: \.self) { bullet in
                        HStack(alignment: .top, spacing: 10) {
                            Circle()
                                .fill(TalkaaTheme.brandViolet)
                                .frame(width: 6, height: 6)
                                .padding(.top, 7)
                            Text(bullet)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(TalkaaTheme.brandIndigo.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if !question.subQuestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(question.subQuestions.enumerated()), id: \.offset) { idx, _ in
                            let active = (selectedSubQuestionIndex == idx)
                            Button("第 \(idx + 1) 问") {
                                withAnimation { selectedSubQuestionIndex = idx }
                            }
                            .font(.caption.bold())
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(active ? TalkaaTheme.brandIndigo : Color(.secondarySystemBackground))
                            .foregroundStyle(active ? Color.white : Color.primary)
                            .clipShape(Capsule())
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .premiumCard(cornerRadius: 24, padding: 18)
    }

    private var part2PrepCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Part 2 · 1 分钟构思草稿", systemImage: "timer")
                    .font(.subheadline.bold())
                Spacer()
                Text(String(format: "00:%02d", prepRemaining))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(isPrepping ? TalkaaTheme.amber : Color.secondary)
                Button(isPrepping ? "停止" : "开始计时") {
                    if isPrepping { stopPrepTimer() } else { startPrepTimer() }
                }
                .font(.caption.bold())
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isPrepping ? TalkaaTheme.amber : TalkaaTheme.brandIndigo)
                .foregroundStyle(.white)
                .clipShape(Capsule())
            }

            TextField("记录关键词提纲（如：时间地点、人物特征、转折瞬间、收获感悟...）", text: $prepNotes, axis: .vertical)
                .lineLimit(3...5)
                .padding(12)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .premiumCard(cornerRadius: 22, padding: 16)
    }

    private func startPrepTimer() {
        prepRemaining = 60
        isPrepping = true
        LiveActivityManager.shared.startPart2Countdown(
            topicTitle: question.topicTitle,
            isSpeakingPhase: false,
            durationSeconds: 60
        )
        prepTimerTask?.cancel()
        prepTimerTask = Task {
            while prepRemaining > 0 && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                prepRemaining -= 1
            }
            if !Task.isCancelled {
                isPrepping = false
                audioManager.speakEnglish("Your one minute preparation time is up. Please begin speaking now.")
            }
        }
    }

    private func stopPrepTimer() {
        prepTimerTask?.cancel()
        prepTimerTask = nil
        isPrepping = false
    }

    private func submitForEvaluation(audioURL: URL, duration: TimeInterval) {
        isEvaluating = true
        evaluationError = nil

        Task {
            do {
                let result = try await AIEngineRouter.shared.evaluateAudioAnswer(
                    audioURL: audioURL,
                    part: question.part,
                    topicTitle: question.topicTitle,
                    promptText: activePromptText,
                    cueCardBullets: question.cueCardBullets
                )
                let record = PracticeRecord(
                    audioFileName: audioURL.lastPathComponent,
                    durationSeconds: duration,
                    promptSnapshot: activePromptText,
                    part: question.part,
                    dto: result.dto,
                    question: question
                )
                question.isPracticed = true
                modelContext.insert(record)
                try? modelContext.save()

                isEvaluating = false
                latestRecord = record
            } catch {
                isEvaluating = false
                evaluationError = error.localizedDescription
            }
        }
    }
}

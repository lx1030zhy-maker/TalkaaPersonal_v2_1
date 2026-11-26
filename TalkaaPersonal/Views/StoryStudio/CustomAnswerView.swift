import SwiftUI
import SwiftData

struct CustomAnswerView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \IELTSQuestion.questionCode) private var allQuestions: [IELTSQuestion]
    @Query(sort: \CustomAnswer.updatedAt, order: .reverse) private var savedAnswers: [CustomAnswer]

    let preselectedQuestion: IELTSQuestion?

    @State private var audioManager = AudioManager()
    @State private var selectedQuestion: IELTSQuestion?
    @State private var userStoryZh = ""
    @State private var targetBand: Double = 7.0
    @State private var styleMode = "自然口语化"
    @State private var isGenerating = false
    @State private var errorMessage: String?

    @State private var currentAnswer: CustomAnswer?
    @State private var refinementInput = ""
    @State private var isRefining = false

    private let quickRefinements = [
        "再简短一点，控制在 1 分钟内",
        "把语气改得更自然口语化",
        "升级高频简单词到 Band 7.5 搭配",
        "结尾增加一个真实感悟升华"
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                configCard

                if let answer = currentAnswer {
                    generatedAnswerCard(answer)
                }

                if !savedAnswers.isEmpty {
                    savedAnswersSection
                }
            }
            .padding()
        }
        .onAppear {
            if selectedQuestion == nil {
                selectedQuestion = preselectedQuestion ?? allQuestions.first
            }
        }
        .onDisappear {
            audioManager.stopChineseDictation()
            audioManager.stopAllPlayback()
        }
    }

    private var configCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("说你自己的故事 · 专属定制")
                    .font(.headline)
                Spacer()
                EngineModePill()
            }

            Menu {
                ForEach(allQuestions) { q in
                    Button("[\(q.part.shortTitle)] \(q.topicTitle)") {
                        selectedQuestion = q
                    }
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前定制题目")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(selectedQuestion?.topicTitle ?? "请选择真题")
                            .font(.subheadline.bold())
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("目标分数与表达风格").font(.caption).foregroundStyle(.secondary)
                Picker("目标分数", selection: $targetBand) {
                    Text("6.0").tag(6.0)
                    Text("6.5").tag(6.5)
                    Text("7.0").tag(7.0)
                    Text("7.5+").tag(7.5)
                }
                .pickerStyle(.segmented)

                Picker("表达风格", selection: $styleMode) {
                    Text("自然口语化").tag("自然口语化")
                    Text("正式学术风").tag("正式学术风")
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("输入中文想法或个人真实经历")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        if audioManager.isDictating {
                            audioManager.stopChineseDictation()
                        } else {
                            Task {
                                await audioManager.startChineseDictation { text in
                                    userStoryZh = text
                                }
                            }
                        }
                    } label: {
                        Label(audioManager.isDictating ? "停止听写" : "语音转文字",
                              systemImage: audioManager.isDictating ? "waveform.circle.fill" : "mic.badge.plus")
                            .font(.caption.bold())
                            .foregroundStyle(audioManager.isDictating ? TalkaaTheme.coral : TalkaaTheme.brandIndigo)
                    }
                }

                TextField("例如：去年在一次团队项目中，带我的导师帮我克服了公开演讲的紧张...", text: $userStoryZh, axis: .vertical)
                    .lineLimit(4...7)
                    .padding(12)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }

            Button {
                generateAnswer()
            } label: {
                if isGenerating {
                    HStack(spacing: 8) {
                        ProgressView().tint(.white)
                        Text("正在生成专属高分答案...")
                    }
                } else {
                    Label("生成专属高分答案", systemImage: "wand.and.stars")
                }
            }
            .buttonStyle(GradientPrimaryButtonStyle(isDisabled: isGenerating || userStoryZh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            .disabled(isGenerating || userStoryZh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if let errorMessage = errorMessage ?? audioManager.errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(TalkaaTheme.coral)
            }
        }
        .premiumCard(cornerRadius: 22, padding: 18)
    }

    private func generatedAnswerCard(_ answer: CustomAnswer) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("已自动存入「我的答案库」", systemImage: "checkmark.seal.fill")
                    .font(.caption.bold())
                    .foregroundStyle(TalkaaTheme.emerald)
                Spacer()
                Button {
                    if audioManager.isSpeakingTTS {
                        audioManager.stopTTS()
                    } else {
                        audioManager.speakEnglish(answer.answerEn)
                    }
                } label: {
                    Label(audioManager.isSpeakingTTS ? "停止" : "英音朗读", systemImage: audioManager.isSpeakingTTS ? "stop.fill" : "speaker.wave.2.fill")
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(TalkaaTheme.brandIndigo.opacity(0.12))
                        .foregroundStyle(TalkaaTheme.brandIndigo)
                        .clipShape(Capsule())
                }
            }

            Text(answer.answerEn)
                .font(.body)
                .lineSpacing(5)

            Divider()
            Text(answer.answerZh)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineSpacing(4)

            if !answer.highlights.isEmpty {
                Divider()
                Text("核心亮点词句解析")
                    .font(.caption.bold())
                    .foregroundStyle(TalkaaTheme.brandIndigo)
                ForEach(answer.highlights) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.phrase).font(.subheadline.bold())
                        Text(item.meaningZh).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(TalkaaTheme.brandIndigo.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }

            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text("多轮对话微调").font(.subheadline.bold())

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(quickRefinements, id: \.self) { chip in
                            Button(chip) {
                                refinementInput = chip
                                refineAnswer(answer)
                            }
                            .font(.caption)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(Capsule())
                        }
                    }
                }

                HStack {
                    TextField("输入微调要求（如：再简短一点 / 替换重复词）", text: $refinementInput)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        refineAnswer(answer)
                    } label: {
                        if isRefining {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.title2)
                                .foregroundStyle(TalkaaTheme.brandIndigo)
                        }
                    }
                    .disabled(isRefining || refinementInput.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .premiumCard(cornerRadius: 22, padding: 18)
    }

    private var savedAnswersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("我的答案库 (\(savedAnswers.count))")
                .font(.headline)
                .padding(.horizontal, 4)
            ForEach(savedAnswers) { item in
                Button {
                    currentAnswer = item
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(item.topicTitle)
                                .font(.subheadline.bold())
                                .lineLimit(1)
                            Spacer()
                            Text("Band \(String(format: "%.1f", item.targetBand))")
                                .font(.caption2.bold())
                                .foregroundStyle(TalkaaTheme.brandIndigo)
                        }
                        Text(item.answerEn)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .premiumCard(cornerRadius: 16, padding: 14)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func generateAnswer() {
        guard let q = selectedQuestion else { return }
        isGenerating = true
        errorMessage = nil

        Task {
            do {
                let dto = try await AIEngineRouter.shared.generateCustomAnswer(
                    part: q.part,
                    topicTitle: q.topicTitle,
                    promptText: q.promptText,
                    userStoryZh: userStoryZh,
                    targetBand: targetBand,
                    styleMode: styleMode
                )
                let created = CustomAnswer(
                    topicTitle: q.topicTitle,
                    userStoryZh: userStoryZh,
                    targetBand: targetBand,
                    styleMode: styleMode,
                    answerEn: dto.answerEn,
                    answerZh: dto.answerZh,
                    highlights: dto.highlights.map { VocabularyHighlightItem(phrase: $0.phrase, meaningZh: $0.explanationZh) },
                    coachNoteZh: dto.coachNoteZh,
                    question: q
                )
                modelContext.insert(created)
                try? modelContext.save()
                currentAnswer = created
                isGenerating = false
            } catch {
                errorMessage = error.localizedDescription
                isGenerating = false
            }
        }
    }

    private func refineAnswer(_ answer: CustomAnswer) {
        let instruction = refinementInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instruction.isEmpty else { return }
        isRefining = true
        errorMessage = nil

        Task {
            do {
                let dto = try await AIEngineRouter.shared.refineCustomAnswer(
                    topicTitle: answer.topicTitle,
                    currentAnswerEn: answer.answerEn,
                    targetBand: answer.targetBand,
                    styleMode: answer.styleMode,
                    refinementInstruction: instruction
                )
                answer.answerEn = dto.answerEn
                answer.answerZh = dto.answerZh
                answer.highlights = dto.highlights.map { VocabularyHighlightItem(phrase: $0.phrase, meaningZh: $0.explanationZh) }
                answer.coachNoteZh = dto.coachNoteZh
                answer.updatedAt = Date()
                answer.refinementHistory.append(RefinementTurn(role: "user", message: instruction))
                try? modelContext.save()
                refinementInput = ""
                isRefining = false
            } catch {
                errorMessage = error.localizedDescription
                isRefining = false
            }
        }
    }
}

import SwiftUI
import SwiftData

struct EvaluationResultView: View {
    @Environment(\.modelContext) private var modelContext
    let record: PracticeRecord

    @State private var audioManager = AudioManager()
    @State private var selectedWord: WordAnalysisItem?
    @State private var savedExpressions: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                overallHeaderCard
                pacingGaugeCard
                wordLevelPronunciationCard
                fourDimensionsSection

                if !record.upgradedExpressions.isEmpty {
                    upgradedExpressionsCard
                }
                if !record.grammarCorrections.isEmpty {
                    grammarCorrectionsCard
                }
                if !record.band8SampleAnswer.isEmpty {
                    band8SampleCard
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("四维诊断报告")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedWord) { wordItem in
            WordDiagnosticSheet(
                wordItem: wordItem,
                audioURL: record.audioFileURL,
                audioManager: audioManager
            )
            .presentationDetents([.medium, .large])
        }
        .onDisappear {
            audioManager.stopAllPlayback()
        }
    }

    private var overallHeaderCard: some View {
        VStack(spacing: 18) {
            HStack(spacing: 18) {
                BandRingGauge(score: record.overallBand, size: 118, lineWidth: 11)

                VStack(alignment: .leading, spacing: 10) {
                    Text("IELTS 口语综合评估")
                        .font(.headline)
                    Text(record.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let url = record.audioFileURL, FileManager.default.fileExists(atPath: url.path) {
                        Button {
                            if audioManager.isPlayingAudio && !audioManager.isPlayingSegment {
                                audioManager.stopAudioPlayer()
                            } else {
                                audioManager.playFullAudio(url: url)
                            }
                        } label: {
                            Label(
                                audioManager.isPlayingAudio && !audioManager.isPlayingSegment ? "停止回放" : "听完整原声",
                                systemImage: audioManager.isPlayingAudio && !audioManager.isPlayingSegment ? "stop.circle.fill" : "play.circle.fill"
                            )
                            .font(.caption.bold())
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(TalkaaTheme.primaryButtonGradient)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                ScorePill(title: "流利度", score: record.fluencyScore, color: TalkaaTheme.brandSky)
                ScorePill(title: "发音", score: record.pronunciationScore, color: TalkaaTheme.brandViolet)
                ScorePill(title: "词汇", score: record.lexicalScore, color: TalkaaTheme.emerald)
                ScorePill(title: "语法", score: record.grammarScore, color: TalkaaTheme.amber)
            }
        }
        .premiumCard(cornerRadius: 24, padding: 18)
    }

    private var pacingGaugeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("语速与停顿仪表盘", systemImage: "gauge.with.needle")
                    .font(.headline)
                Spacer()
                Text(wpmBadgeText)
                    .font(.caption2.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(wpmBadgeColor.opacity(0.15))
                    .foregroundStyle(wpmBadgeColor)
                    .clipShape(Capsule())
            }

            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    let minWPM: Double = 60
                    let maxWPM: Double = 200
                    let clamped = min(max(Double(record.wpm), minWPM), maxWPM)
                    let markerX = ((clamped - minWPM) / (maxWPM - minWPM)) * geo.size.width
                    let idealStart = ((120.0 - minWPM) / (maxWPM - minWPM)) * geo.size.width
                    let idealWidth = ((150.0 - 120.0) / (maxWPM - minWPM)) * geo.size.width

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color(.secondarySystemFill))
                            .frame(height: 12)

                        RoundedRectangle(cornerRadius: 6)
                            .fill(TalkaaTheme.emerald.opacity(0.42))
                            .frame(width: idealWidth, height: 12)
                            .offset(x: idealStart)

                        Circle()
                            .fill(wpmBadgeColor)
                            .frame(width: 20, height: 20)
                            .overlay(Circle().stroke(Color.white, lineWidth: 2.5))
                            .shadow(color: wpmBadgeColor.opacity(0.4), radius: 4)
                            .offset(x: max(0, min(geo.size.width - 20, markerX - 10)))
                    }
                }
                .frame(height: 22)

                HStack {
                    Text("偏慢 (<120)")
                    Spacer()
                    Text("理想 120–150 WPM").bold().foregroundStyle(TalkaaTheme.emerald)
                    Spacer()
                    Text("偏快 (>150)")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                MetricBox(title: "平均语速", value: "\(record.wpm) WPM", icon: "speedometer")
                MetricBox(title: "异常停顿", value: "\(record.longPausesCount) 次", icon: "pause.circle")
                MetricBox(title: "作答时长", value: "\(Int(record.durationSeconds)) 秒", icon: "clock")
            }
        }
        .premiumCard(cornerRadius: 22, padding: 18)
    }

    private var wpmBadgeText: String {
        if record.wpm < 120 { return "偏慢 · 建议提升连贯性" }
        if record.wpm <= 150 { return "理想考场节奏" }
        return "偏快 · 注意尾音清晰度"
    }

    private var wpmBadgeColor: Color {
        if record.wpm < 120 { return TalkaaTheme.amber }
        if record.wpm <= 150 { return TalkaaTheme.emerald }
        return TalkaaTheme.coral
    }

    private var wordLevelPronunciationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("逐词发音诊断（轻点单词回放原声）", systemImage: "waveform.and.magnifyingglass")
                .font(.headline)

            HStack(spacing: 14) {
                LegendDot(color: TalkaaTheme.emerald, label: "清晰准确")
                LegendDot(color: TalkaaTheme.amber, label: "重音/弱读提示")
                LegendDot(color: TalkaaTheme.coral, label: "音素重点纠音")
            }
            .font(.caption2)

            if record.wordAnalysis.isEmpty {
                Text("本次评分未提取到逐词时间戳数据，请确认已开启语音识别权限并清晰朗读英文 10 秒以上。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                FlowLayout(spacing: 6, lineSpacing: 8) {
                    ForEach(record.wordAnalysis) { item in
                        Button {
                            selectedWord = item
                            if let url = record.audioFileURL, FileManager.default.fileExists(atPath: url.path) {
                                audioManager.playSegment(url: url, startMs: item.startMs, endMs: item.endMs)
                            }
                        } label: {
                            Text(item.word)
                                .font(.callout.weight(item.status == .accurate ? .regular : .semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(color(for: item.status).opacity(0.14))
                                .foregroundStyle(color(for: item.status))
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .premiumCard(cornerRadius: 22, padding: 18)
    }

    private func color(for status: PronunciationStatus) -> Color {
        switch status {
        case .accurate: return TalkaaTheme.emerald
        case .warning: return TalkaaTheme.amber
        case .error: return TalkaaTheme.coral
        }
    }

    private var fourDimensionsSection: some View {
        VStack(spacing: 12) {
            CriterionDetailCard(title: "1. Fluency & Coherence (流利度与连贯性)", score: record.fluencyScore, feedback: record.fluencyFeedbackZh, tint: TalkaaTheme.brandSky)
            CriterionDetailCard(title: "2. Pronunciation (发音表现)", score: record.pronunciationScore, feedback: record.pronunciationFeedbackZh, tint: TalkaaTheme.brandViolet)
            CriterionDetailCard(title: "3. Lexical Resource (词汇多样性)", score: record.lexicalScore, feedback: record.lexicalFeedbackZh, tint: TalkaaTheme.emerald)
            CriterionDetailCard(title: "4. Grammatical Range & Accuracy (语法广度与准确性)", score: record.grammarScore, feedback: record.grammarFeedbackZh, tint: TalkaaTheme.amber)
        }
    }

    private var upgradedExpressionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("高分词汇与地道搭配升级", systemImage: "sparkles")
                .font(.headline)
            ForEach(record.upgradedExpressions, id: \.self) { expr in
                HStack {
                    Text(expr)
                        .font(.subheadline)
                    Spacer()
                    Button {
                        saveExpressionToVault(expr)
                    } label: {
                        Image(systemName: savedExpressions.contains(expr) ? "bookmark.fill" : "bookmark")
                            .foregroundStyle(TalkaaTheme.brandIndigo)
                    }
                }
                .padding(12)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .premiumCard(cornerRadius: 22, padding: 18)
    }

    private var grammarCorrectionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("语法精准定位与修改", systemImage: "text.badge.checkmark")
                .font(.headline)
            ForEach(record.grammarCorrections) { item in
                VStack(alignment: .leading, spacing: 6) {
                    Text("原句：\(item.original)")
                        .font(.subheadline)
                        .strikethrough()
                        .foregroundStyle(TalkaaTheme.coral)
                    Text("建议：\(item.corrected)")
                        .font(.subheadline.bold())
                        .foregroundStyle(TalkaaTheme.emerald)
                    Text("解析：\(item.reasonZh)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .premiumCard(cornerRadius: 22, padding: 18)
    }

    private var band8SampleCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Band 8.0+ 高分示范回答", systemImage: "star.fill")
                    .font(.headline)
                    .foregroundStyle(TalkaaTheme.brandIndigo)
                Spacer()
                Button {
                    if audioManager.isSpeakingTTS {
                        audioManager.stopTTS()
                    } else {
                        audioManager.speakEnglish(record.band8SampleAnswer)
                    }
                } label: {
                    Label(audioManager.isSpeakingTTS ? "停止朗读" : "自然英音朗读", systemImage: audioManager.isSpeakingTTS ? "stop.fill" : "speaker.wave.2.fill")
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(TalkaaTheme.brandIndigo.opacity(0.12))
                        .foregroundStyle(TalkaaTheme.brandIndigo)
                        .clipShape(Capsule())
                }
            }

            Text(record.band8SampleAnswer)
                .font(.body)
                .lineSpacing(5)
        }
        .premiumCard(cornerRadius: 22, padding: 18)
    }

    private func saveExpressionToVault(_ expr: String) {
        guard !savedExpressions.contains(expr) else { return }
        let vaultItem = StudyVaultItem(
            category: "我的收藏",
            partScope: record.part.shortTitle,
            titleEn: expr,
            meaningZh: "来自练习反馈升级表达（\(String(record.promptSnapshot.prefix(24)))...）",
            exampleEn: String(record.band8SampleAnswer.prefix(120)) + "...",
            isFavorite: true
        )
        modelContext.insert(vaultItem)
        try? modelContext.save()
        savedExpressions.insert(expr)
    }
}

private struct WordDiagnosticSheet: View {
    let wordItem: WordAnalysisItem
    let audioURL: URL?
    let audioManager: AudioManager

    @State private var shadowURL: URL?
    @State private var isRecordingShadow = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    Text(wordItem.word)
                        .font(.largeTitle.bold())
                    if !wordItem.ipaTarget.isEmpty {
                        Text(wordItem.ipaTarget)
                            .font(.title3.monospaced())
                            .foregroundStyle(TalkaaTheme.brandIndigo)
                    }
                    Spacer()
                    Text("\(wordItem.startMs)–\(wordItem.endMs) ms")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Label("音素诊断与口腔纠音技巧", systemImage: "mouth")
                        .font(.subheadline.bold())
                        .foregroundStyle(TalkaaTheme.brandIndigo)
                    Text(wordItem.issueZh.isEmpty ? "该词发音清晰准确，重音位置与元音饱满度符合雅思高分要求！" : wordItem.issueZh)
                        .font(.body)
                        .lineSpacing(4)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))

                HStack(spacing: 12) {
                    Button {
                        if let url = audioURL {
                            audioManager.playSegment(url: url, startMs: wordItem.startMs, endMs: wordItem.endMs)
                        }
                    } label: {
                        Label("回放我的原声", systemImage: "waveform")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(TalkaaTheme.brandIndigo)
                    .disabled(audioURL == nil)

                    Button {
                        audioManager.speakEnglish(wordItem.word, rateOverride: 0.42)
                    } label: {
                        Label("听标准英音", systemImage: "speaker.wave.2.fill")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.bordered)
                }

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    Text("单句/单词跟读重练")
                        .font(.subheadline.bold())

                    HStack(spacing: 12) {
                        Button {
                            if isRecordingShadow {
                                if let res = audioManager.stopRecording() {
                                    shadowURL = res.url
                                }
                                isRecordingShadow = false
                            } else {
                                Task {
                                    let url = await audioManager.startRecording(filePrefix: "shadow_\(wordItem.word)")
                                    isRecordingShadow = (url != nil)
                                }
                            }
                        } label: {
                            Label(isRecordingShadow ? "停止跟读录音" : "开始跟读重练",
                                  systemImage: isRecordingShadow ? "stop.fill" : "mic.fill")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(isRecordingShadow ? TalkaaTheme.coral : TalkaaTheme.emerald)

                        if let shadowURL {
                            Button {
                                audioManager.playFullAudio(url: shadowURL)
                            } label: {
                                Label("听重练对比", systemImage: "play.fill")
                                    .font(.subheadline.bold())
                                    .padding(.vertical, 12)
                                    .padding(.horizontal, 14)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

                Spacer()
            }
            .padding()
            .navigationTitle("音素级诊断卡片")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct ScorePill: View {
    let title: String
    let score: Double
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
            Text(String(format: "%.1f", score))
                .font(.system(.headline, design: .rounded, weight: .heavy).monospacedDigit())
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.11))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct MetricBox: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: icon)
                .foregroundStyle(TalkaaTheme.brandIndigo)
            Text(value)
                .font(.subheadline.bold().monospacedDigit())
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

private struct LegendDot: View {
    let color: Color
    let label: String
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).foregroundStyle(.secondary)
        }
    }
}

private struct CriterionDetailCard: View {
    let title: String
    let score: Double
    let feedback: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.subheadline.bold())
                Spacer()
                Text(String(format: "Band %.1f", score))
                    .font(.caption.bold().monospacedDigit())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(tint.opacity(0.14))
                    .foregroundStyle(tint)
                    .clipShape(Capsule())
            }
            Text(feedback)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineSpacing(4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .premiumCard(cornerRadius: 20, padding: 16)
    }
}

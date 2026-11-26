import SwiftUI
import SwiftData

struct TopicClusteringView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \TopicClusterGroup.groupName) private var clusters: [TopicClusterGroup]
    @Query(sort: \IELTSQuestion.questionCode) private var allQuestions: [IELTSQuestion]

    @State private var selectedGroup: TopicClusterGroup?
    @State private var audioManager = AudioManager()
    @State private var isGenerating = false
    @State private var onlyHighlightDiff = false
    @State private var errorMessage: String?
    @State private var exportedMarkdownURL: URL?
    @State private var exportedPDFURL: URL?

    private func linkedPart2Questions(for group: TopicClusterGroup) -> [IELTSQuestion] {
        allQuestions.filter { $0.part == .part2 && $0.clusterGroupName == group.groupName }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(clusters) { group in
                            let isSelected = selectedGroup?.id == group.id
                            Button {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    selectedGroup = group
                                    prepareExportFiles(for: group)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Image(systemName: group.iconName)
                                            .font(.title3)
                                        Spacer()
                                        Text("\(linkedPart2Questions(for: group).count) 题")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(isSelected ? Color.white.opacity(0.2) : TalkaaTheme.brandIndigo.opacity(0.1))
                                            .clipShape(Capsule())
                                    }
                                    Text(group.groupName)
                                        .font(.subheadline.bold())
                                    Text(group.masterStoryEn.isEmpty ? "待生成万能素材" : "已串联完成")
                                        .font(.caption2)
                                        .opacity(0.85)
                                }
                                .padding(15)
                                .frame(width: 166, alignment: .leading)
                                .background {
                                    if isSelected {
                                        TalkaaTheme.heroGradient
                                    } else {
                                        Color(.systemBackground)
                                    }
                                }
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .shadow(color: isSelected ? TalkaaTheme.brandIndigo.opacity(0.28) : Color.black.opacity(0.04), radius: 10, y: 4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if let group = selectedGroup {
                    clusterEditorCard(group)

                    if !group.masterStoryEn.isEmpty {
                        masterStoryCard(group)
                        adaptedDiffSection(group)
                    }
                }
            }
            .padding()
        }
        .onAppear {
            if selectedGroup == nil, let first = clusters.first {
                selectedGroup = first
                prepareExportFiles(for: first)
            }
        }
        .onDisappear {
            audioManager.stopChineseDictation()
            audioManager.stopAllPlayback()
        }
    }

    private func clusterEditorCard(_ group: TopicClusterGroup) -> some View {
        let topics = linkedPart2Questions(for: group)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(group.groupDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                EngineModePill()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("本组串联覆盖的 Part 2 话题卡（\(topics.count) 道）")
                    .font(.caption.bold())
                    .foregroundStyle(TalkaaTheme.brandIndigo)
                ForEach(topics) { q in
                    Label(q.topicTitle, systemImage: "rectangle.stack.fill")
                        .font(.caption)
                        .foregroundStyle(.primary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TalkaaTheme.brandIndigo.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 14))

            Picker("目标分数", selection: Binding(
                get: { group.targetBand },
                set: { group.targetBand = $0 }
            )) {
                Text("6.5").tag(6.5)
                Text("7.0").tag(7.0)
                Text("7.5").tag(7.5)
                Text("8.0").tag(8.0)
            }
            .pickerStyle(.segmented)

            HStack {
                Text("只需输入一次你的真实中文故事")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    if audioManager.isDictating {
                        audioManager.stopChineseDictation()
                    } else {
                        Task {
                            await audioManager.startChineseDictation { text in
                                group.userStoryZh = text
                            }
                        }
                    }
                } label: {
                    Label(audioManager.isDictating ? "停止听写" : "语音输入", systemImage: "mic.fill")
                        .font(.caption.bold())
                        .foregroundStyle(audioManager.isDictating ? TalkaaTheme.coral : TalkaaTheme.brandIndigo)
                }
            }

            TextField("例如：去年秋天我和朋友去京都自由行，遇上大雨躲进一家百年手冲咖啡馆...", text: Binding(
                get: { group.userStoryZh },
                set: { group.userStoryZh = $0 }
            ), axis: .vertical)
            .lineLimit(4...6)
            .padding(12)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))

            Button {
                generateCluster(for: group, topics: topics)
            } label: {
                if isGenerating {
                    HStack(spacing: 8) {
                        ProgressView().tint(.white)
                        Text("正在生成万能素材与逐句 Diff...")
                    }
                } else {
                    Label("一键生成万能素材 + 串联 \(topics.count) 道题", systemImage: "sparkles")
                }
            }
            .buttonStyle(GradientPrimaryButtonStyle(isDisabled: isGenerating || group.userStoryZh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || topics.isEmpty))
            .disabled(isGenerating || group.userStoryZh.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || topics.isEmpty)

            if let errorMessage = errorMessage ?? audioManager.errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(TalkaaTheme.coral)
            }
        }
        .premiumCard(cornerRadius: 22, padding: 18)
    }

    private func masterStoryCard(_ group: TopicClusterGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("核心万能素材 (Master Story)", systemImage: "star.circle.fill")
                    .font(.headline)
                    .foregroundStyle(TalkaaTheme.brandIndigo)
                Spacer()
                Button {
                    if audioManager.isSpeakingTTS {
                        audioManager.stopTTS()
                    } else {
                        audioManager.speakEnglish(group.masterStoryEn)
                    }
                } label: {
                    Image(systemName: audioManager.isSpeakingTTS ? "stop.fill" : "speaker.wave.2.fill")
                        .padding(9)
                        .background(TalkaaTheme.brandIndigo.opacity(0.12))
                        .foregroundStyle(TalkaaTheme.brandIndigo)
                        .clipShape(Circle())
                }
            }

            Text(group.masterStoryEn)
                .font(.body)
                .lineSpacing(5)
            Text(group.masterStoryZh)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineSpacing(3)

            if !group.keyVocabulary.isEmpty {
                Divider()
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(group.keyVocabulary) { vocab in
                        Text("\(vocab.phrase) · \(vocab.meaningZh)")
                            .font(.caption2.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(TalkaaTheme.brandViolet.opacity(0.12))
                            .foregroundStyle(TalkaaTheme.brandViolet)
                            .clipShape(Capsule())
                    }
                }
            }

            HStack(spacing: 12) {
                if let mdURL = exportedMarkdownURL {
                    ShareLink(item: mdURL) {
                        Label("导出 Markdown", systemImage: "doc.plaintext")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(.bordered)
                }
                if let pdfURL = exportedPDFURL {
                    ShareLink(item: pdfURL) {
                        Label("导出 PDF 分享", systemImage: "doc.richtext")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(TalkaaTheme.brandIndigo)
                }
            }
        }
        .premiumCard(cornerRadius: 22, padding: 18)
    }

    private func adaptedDiffSection(_ group: TopicClusterGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("逐句 Diff 高亮对比").font(.headline)
                Spacer()
                Toggle("仅看改写句", isOn: $onlyHighlightDiff).labelsHidden()
                Text("仅看改写句").font(.caption).foregroundStyle(.secondary)
            }

            ForEach(group.adaptedTopics) { topic in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(topic.topicTitle).font(.subheadline.bold())
                        Spacer()
                        let adaptedCount = topic.sentences.filter(\.isAdapted).count
                        Text("仅改写 \(adaptedCount)/\(topic.sentences.count) 句")
                            .font(.caption2.bold())
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(TalkaaTheme.amber.opacity(0.16))
                            .foregroundStyle(TalkaaTheme.amber)
                            .clipShape(Capsule())
                    }

                    ForEach(topic.sentences.filter { !onlyHighlightDiff || $0.isAdapted }) { sentence in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .top, spacing: 7) {
                                Text(sentence.isAdapted ? "改写" : "复用")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(sentence.isAdapted ? TalkaaTheme.amber : TalkaaTheme.brandSky)
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                Text(sentence.en).font(.subheadline)
                            }
                            Text(sentence.zh)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.leading, 40)
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(sentence.isAdapted ? TalkaaTheme.amber.opacity(0.11) : TalkaaTheme.brandSky.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .premiumCard(cornerRadius: 20, padding: 16)
            }
        }
    }

    private func generateCluster(for group: TopicClusterGroup, topics: [IELTSQuestion]) {
        isGenerating = true
        errorMessage = nil

        let payloadTopics = topics.map { ($0.questionCode, $0.topicTitle, $0.cueCardBullets) }
        let groupName = group.groupName

        Task {
            do {
                let dto = try await AIEngineRouter.shared.generatePart2ClusterAdaptation(
                    groupName: groupName,
                    userStoryZh: group.userStoryZh,
                    targetBand: group.targetBand,
                    topics: payloadTopics
                )
                group.masterStoryEn = dto.masterStory.en
                group.masterStoryZh = dto.masterStory.zh
                group.keyVocabulary = dto.masterStory.keyVocabulary.map {
                    VocabularyHighlightItem(phrase: $0.phrase, meaningZh: $0.meaningZh)
                }
                group.adaptedTopics = dto.adaptedTopics.map { topicDTO in
                    AdaptedTopicResultItem(
                        topicId: topicDTO.topicId,
                        topicTitle: topicDTO.topicTitle,
                        sentences: topicDTO.sentences.map {
                            AdaptedSentenceItem(en: $0.en, zh: $0.zh, isAdapted: $0.isAdapted)
                        }
                    )
                }
                group.updatedAt = Date()
                try? modelContext.save()
                prepareExportFiles(for: group)
                isGenerating = false
            } catch {
                errorMessage = error.localizedDescription
                isGenerating = false
            }
        }
    }

    private func prepareExportFiles(for group: TopicClusterGroup) {
        guard !group.masterStoryEn.isEmpty else {
            exportedMarkdownURL = nil
            exportedPDFURL = nil
            return
        }
        exportedMarkdownURL = try? ExportService.exportMarkdownFile(group: group)
        exportedPDFURL = try? ExportService.exportPDFFile(group: group)
    }
}

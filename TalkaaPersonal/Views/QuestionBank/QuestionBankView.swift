import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct QuestionBankView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \IELTSQuestion.questionCode) private var allQuestions: [IELTSQuestion]

    @State private var selectedPart: IELTSPart = .part1
    @State private var searchText = ""
    @State private var selectedCategory = "全部"
    @State private var onlyHighFrequency = false
    @State private var practiceFilter: PracticeStatusFilter = .all
    @State private var minTargetBand: Double = 6.0

    @State private var showingImporter = false
    @State private var showingSettings = false
    @State private var showingVault = false
    @State private var importAlertMessage: String?

    enum PracticeStatusFilter: String, CaseIterable {
        case all = "全部"
        case unpracticed = "未练"
        case practiced = "已练"
    }

    private var practicedCount: Int {
        allQuestions.filter(\.isPracticed).count
    }

    private var categoriesForCurrentPart: [String] {
        let cats = Set(allQuestions.filter { $0.part == selectedPart }.map(\.category))
        return ["全部"] + cats.sorted()
    }

    private var filteredQuestions: [IELTSQuestion] {
        allQuestions.filter { q in
            guard q.part == selectedPart else { return false }
            if selectedCategory != "全部" && q.category != selectedCategory { return false }
            if onlyHighFrequency && !q.isHighFrequency { return false }
            if practiceFilter == .practiced && !q.isPracticed { return false }
            if practiceFilter == .unpracticed && q.isPracticed { return false }
            if q.targetBandTag < minTargetBand { return false }
            if !searchText.isEmpty {
                let query = searchText.lowercased()
                return q.topicTitle.lowercased().contains(query)
                    || q.promptText.lowercased().contains(query)
                    || q.category.lowercased().contains(query)
            }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 14) {
                    // 顶部沉浸式品牌卡片
                    heroHeaderCard
                        .padding(.horizontal)
                        .padding(.top, 4)

                    // 优雅分段切换器
                    partSegmentBar
                        .padding(.horizontal)

                    // 筛选条
                    filterBar

                    // 题库卡片列表
                    if filteredQuestions.isEmpty {
                        ContentUnavailableView(
                            "暂无匹配题目",
                            systemImage: "doc.text.magnifyingglass",
                            description: Text("请调整筛选条件，或点击右上角导入当季外部 JSON 题库。")
                        )
                        .padding(.top, 36)
                    } else {
                        ForEach(filteredQuestions) { question in
                            NavigationLink(destination: PracticeSessionView(question: question)) {
                                QuestionRowCard(question: question)
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal)
                        }
                    }
                }
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Talkaa 口语")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $searchText, prompt: "搜索话题、分类或英文关键词")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingVault = true
                    } label: {
                        Label("素材库", systemImage: "books.vertical.fill")
                            .font(.subheadline.bold())
                            .foregroundStyle(TalkaaTheme.brandIndigo)
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showingImporter = true
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .foregroundStyle(TalkaaTheme.brandIndigo)
                    }
                    .help("导入外部 JSON 题库包")

                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .foregroundStyle(TalkaaTheme.brandIndigo)
                    }
                }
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
                            importAlertMessage = "成功导入 \(count) 道新题目到本地题库！"
                        } catch {
                            importAlertMessage = "JSON 题库导入失败：\(error.localizedDescription)"
                        }
                    }
                case .failure(let error):
                    importAlertMessage = "文件选择失败：\(error.localizedDescription)"
                }
            }
            .alert("题库导入", isPresented: Binding(
                get: { importAlertMessage != nil },
                set: { if !$0 { importAlertMessage = nil } }
            )) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(importAlertMessage ?? "")
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
            .sheet(isPresented: $showingVault) {
                NavigationStack {
                    StudyVaultView()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("完成") { showingVault = false }
                            }
                        }
                }
            }
        }
    }

    private var heroHeaderCard: some View {
        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Button {
                        showingSettings = true
                    } label: {
                        EngineModePill()
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    Text("2026 当季真题")
                        .font(.caption2.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.16))
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("IELTS 口语沉浸精练")
                            .font(.title2.bold())
                            .foregroundStyle(.white)
                        Text("已完成 \(practicedCount) / \(max(1, allQuestions.count)) 组真题 · 实时语音逐词纠音")
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.84))
                    }
                    Spacer()
                    let progress = Double(practicedCount) / Double(max(1, allQuestions.count))
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.22), lineWidth: 5)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(Color.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(Int(progress * 100))%")
                            .font(.caption2.bold().monospacedDigit())
                            .foregroundStyle(.white)
                    }
                    .frame(width: 48, height: 48)
                }
            }
            .padding(20)
            .background(TalkaaTheme.heroGradient)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: TalkaaTheme.brandIndigo.opacity(0.28), radius: 16, y: 8)
        }
    }

    private var partSegmentBar: some View {
        HStack(spacing: 8) {
            ForEach(IELTSPart.allCases) { part in
                let active = (selectedPart == part)
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                        selectedPart = part
                        selectedCategory = "全部"
                    }
                } label: {
                    VStack(spacing: 2) {
                        Text(part.shortTitle)
                            .font(.subheadline.bold())
                        Text(part == .part1 ? "日常问答" : (part == .part2 ? "话题卡" : "深度讨论"))
                            .font(.caption2)
                            .opacity(active ? 0.92 : 0.65)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(active ? TalkaaTheme.brandIndigo : Color(.systemBackground))
                    .foregroundStyle(active ? Color.white : Color.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(active ? Color.clear : Color.primary.opacity(0.06), lineWidth: 0.8)
                    )
                    .shadow(color: active ? TalkaaTheme.brandIndigo.opacity(0.25) : Color.black.opacity(0.02), radius: 8, y: 3)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    withAnimation { onlyHighFrequency.toggle() }
                } label: {
                    Label("本月高频", systemImage: "flame.fill")
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(onlyHighFrequency ? TalkaaTheme.amber : Color(.systemBackground))
                        .foregroundStyle(onlyHighFrequency ? Color.white : Color.primary)
                        .clipShape(Capsule())
                        .shadow(color: Color.black.opacity(0.03), radius: 4, y: 2)
                }

                Menu {
                    ForEach(PracticeStatusFilter.allCases, id: \.self) { state in
                        Button(state.rawValue) { practiceFilter = state }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("状态：\(practiceFilter.rawValue)")
                        Image(systemName: "chevron.down").font(.caption2)
                    }
                    .font(.caption.bold())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color(.systemBackground))
                    .foregroundStyle(.primary)
                    .clipShape(Capsule())
                    .shadow(color: Color.black.opacity(0.03), radius: 4, y: 2)
                }

                Menu {
                    ForEach([6.0, 6.5, 7.0, 7.5], id: \.self) { band in
                        Button("目标 ≥ \(String(format: "%.1f", band))") { minTargetBand = band }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("目标 ≥ \(String(format: "%.1f", minTargetBand))")
                        Image(systemName: "chevron.down").font(.caption2)
                    }
                    .font(.caption.bold())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color(.systemBackground))
                    .foregroundStyle(.primary)
                    .clipShape(Capsule())
                    .shadow(color: Color.black.opacity(0.03), radius: 4, y: 2)
                }

                ForEach(categoriesForCurrentPart, id: \.self) { cat in
                    Button {
                        withAnimation { selectedCategory = cat }
                    } label: {
                        Text(cat)
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(selectedCategory == cat ? TalkaaTheme.brandIndigo : Color(.systemBackground))
                            .foregroundStyle(selectedCategory == cat ? Color.white : Color.secondary)
                            .clipShape(Capsule())
                            .shadow(color: Color.black.opacity(0.03), radius: 4, y: 2)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 2)
        }
    }
}

private struct QuestionRowCard: View {
    let question: IELTSQuestion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(question.category)
                    .font(.caption2.bold())
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(TalkaaTheme.brandIndigo.opacity(0.11))
                    .foregroundStyle(TalkaaTheme.brandIndigo)
                    .clipShape(Capsule())

                if question.isHighFrequency {
                    Label("高频", systemImage: "flame.fill")
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(TalkaaTheme.amber.opacity(0.14))
                        .foregroundStyle(TalkaaTheme.amber)
                        .clipShape(Capsule())
                }

                Text("目标 \(String(format: "%.1f", question.targetBandTag))")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                if let score = question.latestScore {
                    Text(String(format: "Band %.1f", score))
                        .font(.caption.bold().monospacedDigit())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(TalkaaTheme.emerald.opacity(0.15))
                        .foregroundStyle(TalkaaTheme.emerald)
                        .clipShape(Capsule())
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(.tertiary)
                }
            }

            Text(question.topicTitle)
                .font(.headline)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)

            Text(question.promptText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            if !question.clusterGroupName.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles.rectangle.stack.fill")
                    Text("支持串题分组：\(question.clusterGroupName)")
                }
                .font(.caption2.bold())
                .foregroundStyle(TalkaaTheme.brandViolet)
                .padding(.top, 2)
            }
        }
        .premiumCard(cornerRadius: 20, padding: 16)
    }
}

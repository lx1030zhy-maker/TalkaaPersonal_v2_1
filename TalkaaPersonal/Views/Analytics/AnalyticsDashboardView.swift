import SwiftUI
import SwiftData
import Charts

struct AnalyticsDashboardView: View {
    @Query(sort: \PracticeRecord.createdAt) private var practiceRecords: [PracticeRecord]
    @Query(sort: \MockExamSessionRecord.createdAt) private var mockRecords: [MockExamSessionRecord]
    @Query private var vaultItems: [StudyVaultItem]

    @State private var showingSettings = false

    private struct TrendPoint: Identifiable {
        let id = UUID()
        let date: Date
        let score: Double
        let source: String
    }

    private var trendPoints: [TrendPoint] {
        let p = practiceRecords.map { TrendPoint(date: $0.createdAt, score: $0.overallBand, source: "单题练习") }
        let m = mockRecords.map { TrendPoint(date: $0.createdAt, score: $0.overallBand, source: "全真模考") }
        return (p + m).sorted { $0.date < $1.date }
    }

    private var totalMinutes: Int {
        let pSec = practiceRecords.reduce(0) { $0 + $1.durationSeconds }
        let mSec = mockRecords.reduce(0) { $0 + $1.totalDurationSeconds }
        return Int((pSec + mSec) / 60.0)
    }

    private var avgFluency: Double { averageDimension(\.fluencyScore, mockKeyPath: \.fluencyScore) }
    private var avgPronunciation: Double { averageDimension(\.pronunciationScore, mockKeyPath: \.pronunciationScore) }
    private var avgLexical: Double { averageDimension(\.lexicalScore, mockKeyPath: \.lexicalScore) }
    private var avgGrammar: Double { averageDimension(\.grammarScore, mockKeyPath: \.grammarScore) }

    private var overallAverage: Double {
        guard !trendPoints.isEmpty else { return 0 }
        return trendPoints.map(\.score).reduce(0, +) / Double(trendPoints.count)
    }

    private var weakestDimensionAdvice: (name: String, score: Double, suggestion: String) {
        let dims: [(String, Double, String)] = [
            ("流利度与连贯性 (FC)", avgFluency, "建议每日进行 2 组 Part 2 计时脱稿复述，控制语速在 120–150 WPM，用自然过渡短语替换停顿。"),
            ("发音表现 (PR)", avgPronunciation, "建议优先复盘报告中标红的音素词，利用「点词回放 + 单句跟读重练」攻克重音与尾音清晰度。"),
            ("词汇多样性 (LR)", avgLexical, "建议前往「提分素材库」积累地道搭配，在表达中主动替换 good/very 等高频基础词。"),
            ("语法广度与准确性 (GRA)", avgGrammar, "建议在 Part 2 叙事保持时态一致，并在 Part 3 中每题加入 1 句让步或定语复合句。")
        ]
        return dims.min(by: { $0.1 < $1.1 }) ?? dims[0]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        StatTile(title: "累计开口", value: "\(totalMinutes) 分钟", icon: "clock.fill", tint: TalkaaTheme.brandIndigo)
                        StatTile(title: "已完成题数", value: "\(practiceRecords.count + mockRecords.count)", icon: "checkmark.seal.fill", tint: TalkaaTheme.emerald)
                        StatTile(title: "均分预估", value: overallAverage > 0 ? String(format: "%.1f", overallAverage) : "--", icon: "chart.line.uptrend.xyaxis", tint: TalkaaTheme.amber)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("雅思四维能力雷达图").font(.headline)
                        if trendPoints.isEmpty {
                            Text("完成任意一次练习或全真模考后，将在此绘制您的实时四维雷达图。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 24)
                        } else {
                            RadarChartView(
                                fluency: avgFluency,
                                pronunciation: avgPronunciation,
                                lexical: avgLexical,
                                grammar: avgGrammar
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .premiumCard(cornerRadius: 22, padding: 18)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("历史总分走势").font(.headline)
                        if trendPoints.isEmpty {
                            Text("暂无评分趋势数据。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 20)
                        } else {
                            Chart(trendPoints) { pt in
                                AreaMark(
                                    x: .value("日期", pt.date),
                                    yStart: .value("基线", 4.0),
                                    yEnd: .value("分数", pt.score)
                                )
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [TalkaaTheme.brandIndigo.opacity(0.28), TalkaaTheme.brandIndigo.opacity(0.02)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )

                                LineMark(
                                    x: .value("日期", pt.date),
                                    y: .value("分数", pt.score)
                                )
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(TalkaaTheme.brandIndigo)
                                .lineStyle(StrokeStyle(lineWidth: 2.8))

                                PointMark(
                                    x: .value("日期", pt.date),
                                    y: .value("分数", pt.score)
                                )
                                .foregroundStyle(pt.source == "全真模考" ? TalkaaTheme.amber : TalkaaTheme.brandIndigo)
                            }
                            .chartYScale(domain: 4.0...9.0)
                            .frame(height: 205)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .premiumCard(cornerRadius: 22, padding: 18)

                    if !trendPoints.isEmpty {
                        let weakest = weakestDimensionAdvice
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label("弱项定位与提分处方", systemImage: "target")
                                    .font(.headline)
                                    .foregroundStyle(TalkaaTheme.coral)
                                Spacer()
                                Text("短板：\(String(format: "%.1f", weakest.score))")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(TalkaaTheme.coral.opacity(0.12))
                                    .foregroundStyle(TalkaaTheme.coral)
                                    .clipShape(Capsule())
                            }
                            Text(weakest.name).font(.subheadline.bold())
                            Text(weakest.suggestion).font(.subheadline).foregroundStyle(.secondary).lineSpacing(4)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .premiumCard(cornerRadius: 22, padding: 18)
                    }

                    NavigationLink(destination: StudyVaultView()) {
                        HStack(spacing: 14) {
                            Image(systemName: "books.vertical.fill")
                                .font(.title2)
                                .foregroundStyle(TalkaaTheme.brandViolet)
                                .frame(width: 48, height: 48)
                                .background(TalkaaTheme.brandViolet.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 14))

                            VStack(alignment: .leading, spacing: 3) {
                                Text("提分素材库 (Study Vault)")
                                    .font(.headline)
                                Text("已收录 \(vaultItems.count) 条高分连接词、习语、框架与个人收藏")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .premiumCard(cornerRadius: 22, padding: 16)
                    }
                    .buttonStyle(.plain)
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("学习报告")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .foregroundStyle(TalkaaTheme.brandIndigo)
                    }
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
        }
    }

    private func averageDimension(
        _ practiceKeyPath: KeyPath<PracticeRecord, Double>,
        mockKeyPath: KeyPath<MockExamSessionRecord, Double>
    ) -> Double {
        let pVals = practiceRecords.map { $0[keyPath: practiceKeyPath] }
        let mVals = mockRecords.map { $0[keyPath: mockKeyPath] }
        let all = pVals + mVals
        guard !all.isEmpty else { return 0 }
        return all.reduce(0, +) / Double(all.count)
    }
}

private struct StatTile: View {
    let title: String
    let value: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
            Text(value)
                .font(.system(.headline, design: .rounded, weight: .bold).monospacedDigit())
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .premiumCard(cornerRadius: 18, padding: 14)
    }
}

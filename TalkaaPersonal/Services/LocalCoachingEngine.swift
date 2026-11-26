import Foundation
import Speech
import NaturalLanguage
import AVFoundation

/// 本地端侧独立雅思口语引擎（无需联网、无需 API Key）
/// 利用 iPhone 17 端侧 Speech 框架转写逐词时间戳与置信度 + NaturalLanguage 词汇/语法分析 + 声学停顿检测
actor LocalCoachingEngine {
    static let shared = LocalCoachingEngine()

    private struct RecognizedWord: Sendable {
        let word: String
        let startMs: Int
        let endMs: Int
        let confidence: Float
    }

    private struct PitfallEntry: Sendable {
        let ipa: String
        let tipZh: String
        let severity: String // "warning" | "error"
    }

    // 针对中国雅思考生最高频发音易错词库（精准 IPA + 口腔纠音指导）
    private let pronunciationPitfalls: [String: PitfallEntry] = [
        "environment": PitfallEntry(ipa: "/ɪnˈvaɪrənmənt/", tipZh: "重音应在第二音节 vaɪ，注意不要漏读中间的 /n/，尾音 /t/ 轻收。", severity: "warning"),
        "world": PitfallEntry(ipa: "/wɜːld/", tipZh: "避免读成 word 或 war，先圆唇发 /wɜː/ 再将舌尖轻抬至上齿龈完成 /l/。", severity: "error"),
        "really": PitfallEntry(ipa: "/ˈrɪəli/", tipZh: "元音为清晰双元音 /ɪə/，避免卷舌过重或与 rarely 混淆。", severity: "warning"),
        "think": PitfallEntry(ipa: "/θɪŋk/", tipZh: "咬舌清辅音 /θ/ 需将舌尖轻放上下齿间送气，切勿发成 /s/。", severity: "error"),
        "three": PitfallEntry(ipa: "/θriː/", tipZh: "先轻咬舌尖发 /θ/ 再迅速滑向卷舌 /r/，避免读成 tree 或 sree。", severity: "error"),
        "through": PitfallEntry(ipa: "/θruː/", tipZh: "注意咬舌清辅音 /θ/ 与长元音 /uː/ 饱满衔接。", severity: "warning"),
        "usually": PitfallEntry(ipa: "/ˈjuːʒuəli/", tipZh: "中间浊辅音 /ʒ/ 声带需振动，重音落在第一音节。", severity: "warning"),
        "clothes": PitfallEntry(ipa: "/kləʊðz/", tipZh: "单音节词，现代自然英音可直接轻读为 /kləʊz/，切勿拆成两个音节。", severity: "warning"),
        "comfortable": PitfallEntry(ipa: "/ˈkʌmftəbl/", tipZh: "自然英音通常吞弱中间音节读作三音节，重音务必在最前面。", severity: "warning"),
        "vegetable": PitfallEntry(ipa: "/ˈvedʒtəbl/", tipZh: "读作三音节 /ˈvedʒ-tə-bl/，不要逐字母把 table 重读出来。", severity: "warning"),
        "technology": PitfallEntry(ipa: "/tekˈnɒlədʒi/", tipZh: "重音在第二音节 nɒ，避免错放在第一音节。", severity: "warning"),
        "opportunity": PitfallEntry(ipa: "/ˌɒpəˈtjuːnəti/", tipZh: "主重音在第三音节 tjuː，注意 /tjuː/ 连贯流畅。", severity: "warning"),
        "actually": PitfallEntry(ipa: "/ˈæktʃuəli/", tipZh: "开口大元音 /æ/ 需下巴下拉饱满，中间辅音清晰过渡。", severity: "warning"),
        "interesting": PitfallEntry(ipa: "/ˈɪntrəstɪŋ/", tipZh: "自然口语常读三音节，重音放在第一音节 ɪn。", severity: "warning"),
        "especially": PitfallEntry(ipa: "/ɪˈspeʃəli/", tipZh: "重音在第二音节 spe，清辅音 /p/ 在 /s/ 后不送气。", severity: "warning"),
        "experience": PitfallEntry(ipa: "/ɪkˈspɪəriəns/", tipZh: "重音在第二音节 spɪə，尾音 /ns/ 不要漏读。", severity: "warning"),
        "different": PitfallEntry(ipa: "/ˈdɪfrənt/", tipZh: "注意唇齿音 /f/ 轻咬下唇，避免过重拖音成三音节。", severity: "warning"),
        "important": PitfallEntry(ipa: "/ɪmˈpɔːtnt/", tipZh: "重音在第二音节 pɔː，注意长元音饱满度。", severity: "warning"),
        "develop": PitfallEntry(ipa: "/dɪˈveləp/", tipZh: "重音在第二音节 vel，注意 /v/ 必须上齿轻触下唇振动。", severity: "error"),
        "very": PitfallEntry(ipa: "/ˈveri/", tipZh: "上齿轻咬下唇发浊辅音 /v/，切忌圆唇发成 /w/。", severity: "error"),
        "visit": PitfallEntry(ipa: "/ˈvɪzɪt/", tipZh: "首音 /v/ 需唇齿摩擦，中间 /z/ 声带振动。", severity: "warning"),
        "work": PitfallEntry(ipa: "/wɜːk/", tipZh: "中元音 /ɜː/ 嘴型自然微展，避免与 walk (/wɔːk/) 混淆。", severity: "error"),
        "walk": PitfallEntry(ipa: "/wɔːk/", tipZh: "圆唇后长元音 /ɔː/，与 work 明确区分开。", severity: "warning"),
        "culture": PitfallEntry(ipa: "/ˈkʌltʃə/", tipZh: "注意暗音 /l/ 舌根微抬，避免丢掉 /l/ 读成 cut-cher。", severity: "warning"),
        "society": PitfallEntry(ipa: "/səˈsaɪəti/", tipZh: "重音在第二音节 saɪ，第一音节弱读为 /sə/。", severity: "warning"),
        "colleague": PitfallEntry(ipa: "/ˈkɒliːɡ/", tipZh: "重音在第一音节，长元音 /iː/，切勿与 college 混淆。", severity: "error"),
        "restaurant": PitfallEntry(ipa: "/ˈrestrɒnt/", tipZh: "自然英音读两音节，重音在首音节 res。", severity: "warning"),
        "schedule": PitfallEntry(ipa: "/ˈʃedjuːl/", tipZh: "英音读 /ˈʃedjuːl/，美音读 /ˈskedʒuːl/，保持全篇口音一致即可。", severity: "warning"),
        "definitely": PitfallEntry(ipa: "/ˈdefɪnətli/", tipZh: "重音在第一音节 def，注意不要受 finite 影响读错元音。", severity: "warning"),
        "probably": PitfallEntry(ipa: "/ˈprɒbəbli/", tipZh: "三个清晰音节，注意 /b/ 与 /l/ 衔接不要含糊吞音。", severity: "warning"),
        "influence": PitfallEntry(ipa: "/ˈɪnfluəns/", tipZh: "重音在第一音节 ɪn，而非第二音节。", severity: "warning"),
        "challenge": PitfallEntry(ipa: "/ˈtʃælɪndʒ/", tipZh: "首元音 /æ/ 开口饱满，尾音浊破擦 /dʒ/ 轻收。", severity: "warning"),
        "tourism": PitfallEntry(ipa: "/ˈtʊərɪzəm/", tipZh: "注意 /ʊə/ 到 /r/ 的平滑过渡，尾音 /zəm/ 声带振动。", severity: "warning"),
        "traffic": PitfallEntry(ipa: "/ˈtræfɪk/", tipZh: "首辅音丛 /tr/ 清晰利落，元音 /æ/ 需开口到位。", severity: "warning"),
        "weather": PitfallEntry(ipa: "/ˈweðə/", tipZh: "中间浊咬舌音 /ð/ 舌尖轻触齿间振动，避免发成 /z/ 或 /d/。", severity: "error"),
        "because": PitfallEntry(ipa: "/bɪˈkɒz/", tipZh: "尾音为浊辅音 /z/，句中流畅弱读可提升连贯度。", severity: "warning"),
        "although": PitfallEntry(ipa: "/ɔːlˈðəʊ/", tipZh: "注意暗 /l/ 与咬舌浊音 /ð/ 的精准衔接。", severity: "warning"),
        "people": PitfallEntry(ipa: "/ˈpiːpl/", tipZh: "长元音 /iː/ 拉满，尾音成音节 /pl/ 舌尖顶住上齿龈。", severity: "warning"),
        "always": PitfallEntry(ipa: "/ˈɔːlweɪz/", tipZh: "长元音 /ɔː/ + 暗 /l/，尾音 /z/ 保持浊化。", severity: "warning"),
        "student": PitfallEntry(ipa: "/ˈstjuːdnt/", tipZh: "清辅音 /t/ 在 /s/ 后浊化弱送气，长元音 /uː/ 饱满。", severity: "warning")
    ]

    private let advancedVocabulary: Set<String> = [
        "nevertheless", "consequently", "furthermore", "significantly", "undeniably",
        "perspective", "atmosphere", "authenticity", "sustainability", "transformative",
        "memorable", "inspiring", "overwhelming", "rewarding", "challenging",
        "particularly", "essentially", "ultimately", "specifically", "genuinely",
        "infrastructure", "urbanization", "collaboration", "innovation", "resilience",
        "appreciate", "encourage", "demonstrate", "contribute", "emphasize",
        "fascinating", "remarkable", "convenient", "efficient", "meaningful",
        "distinctive", "vibrant", "tranquil", "nostalgic", "ambitious",
        "balance", "priority", "lifestyle", "generation", "opportunity",
        "tradition", "preservation", "creativity", "motivation", "minimalism"
    ]

    private let discourseMarkers: Set<String> = [
        "however", "although", "whereas", "moreover", "actually", "honestly",
        "personally", "therefore", "besides", "meanwhile", "finally", "overall",
        "basically", "frankly", "especially", "instead", "otherwise", "unless",
        "because", "since", "while", "despite"
    ]

    private let fillerWords: Set<String> = [
        "um", "uh", "er", "erm", "hmm", "like", "well"
    ]

    private let complexClauseTriggers: Set<String> = [
        "which", "although", "though", "whereas", "unless", "because", "while",
        "who", "where", "whenever", "despite", "whether", "however", "if"
    ]

    // MARK: - 1. 本地离线音频四维评测 + 逐词纠音

    func evaluateAudioOffline(
        audioURL: URL,
        part: IELTSPart,
        topicTitle: String,
        promptText: String
    ) async -> IELTSScoringResponseDTO {
        let durationSec = max(1.0, readAudioDuration(url: audioURL))
        let speechAuthorized = await AudioManager.requestSpeechPermissionSafe()

        var recognizedWords: [RecognizedWord] = []
        if speechAuthorized {
            recognizedWords = await transcribeEnglishAudio(url: audioURL)
        }

        // 若未开启语音识别或录音几乎无清晰英语词，回退到纯声学分析并生成温和提示
        if recognizedWords.isEmpty {
            let acoustic = analyzeAcousticPauses(url: audioURL)
            let estWPM = acoustic.speechRatio > 0.15 ? Int(115 * acoustic.speechRatio + 20) : 0
            return buildNoTranscriptFallback(
                part: part,
                topicTitle: topicTitle,
                durationSec: durationSec,
                estimatedWPM: estWPM,
                longPauses: acoustic.longPauses,
                speechAuthorized: speechAuthorized
            )
        }

        return computeIELTSReport(
            words: recognizedWords,
            durationSec: durationSec,
            part: part,
            topicTitle: topicTitle
        )
    }

    func evaluateFullMockOffline(
        audioURLs: [URL],
        part2Topic: String
    ) async -> IELTSScoringResponseDTO {
        var allWords: [RecognizedWord] = []
        var totalDuration: Double = 0
        var offsetMs = 0

        let speechAuthorized = await AudioManager.requestSpeechPermissionSafe()
        for url in audioURLs {
            let dur = max(1.0, readAudioDuration(url: url))
            totalDuration += dur
            if speechAuthorized {
                let segs = await transcribeEnglishAudio(url: url)
                for s in segs {
                    allWords.append(
                        RecognizedWord(
                            word: s.word,
                            startMs: s.startMs + offsetMs,
                            endMs: s.endMs + offsetMs,
                            confidence: s.confidence
                        )
                    )
                }
            }
            offsetMs += Int(dur * 1000)
        }

        if allWords.isEmpty {
            return buildNoTranscriptFallback(
                part: .part2,
                topicTitle: part2Topic,
                durationSec: max(10, totalDuration),
                estimatedWPM: 105,
                longPauses: 2,
                speechAuthorized: speechAuthorized
            )
        }

        return computeIELTSReport(
            words: allWords,
            durationSec: max(5.0, totalDuration),
            part: .part2,
            topicTitle: part2Topic
        )
    }

    // MARK: - 端侧 Speech 逐词转写（支持离线 On-Device Recognition）

    private func transcribeEnglishAudio(url: URL) async -> [RecognizedWord] {
        let accent = UserDefaults.standard.string(forKey: "examiner_accent") ?? "en-GB"
        let localeCandidates = [accent, "en-US", "en-GB"]

        for localeID in localeCandidates {
            if let words = await Self.runURLRecognition(url: url, localeID: localeID), !words.isEmpty {
                return words
            }
        }
        return []
    }

    nonisolated private static func runURLRecognition(url: URL, localeID: String) async -> [RecognizedWord]? {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeID)),
              recognizer.isAvailable else {
            return nil
        }

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        request.addsPunctuation = false

        final class OnceBox: @unchecked Sendable {
            private let lock = NSLock()
            private var resumed = false
            private var task: SFSpeechRecognitionTask?

            func setTask(_ t: SFSpeechRecognitionTask) {
                lock.lock()
                defer { lock.unlock() }
                task = t
            }

            func tryResume() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                if resumed { return false }
                resumed = true
                return true
            }

            func cancelAndTryResume() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                if resumed { return false }
                resumed = true
                task?.cancel()
                return true
            }
        }

        return await withCheckedContinuation { continuation in
            let once = OnceBox()
            let task = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    if once.tryResume() {
                        let mapped = result.bestTranscription.segments.map { seg in
                            RecognizedWord(
                                word: seg.substring,
                                startMs: max(0, Int(seg.timestamp * 1000)),
                                endMs: max(0, Int((seg.timestamp + max(0.12, seg.duration)) * 1000)),
                                confidence: seg.confidence
                            )
                        }
                        continuation.resume(returning: mapped)
                    }
                } else if error != nil {
                    if once.tryResume() {
                        continuation.resume(returning: nil)
                    }
                }
            }
            once.setTask(task)
            // 超时安全兜底（最多等待 12 秒）
            DispatchQueue.global().asyncAfter(deadline: .now() + 12) {
                if once.cancelAndTryResume() {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    // MARK: - 四维算法评分引擎

    private func computeIELTSReport(
        words: [RecognizedWord],
        durationSec: Double,
        part: IELTSPart,
        topicTitle: String
    ) -> IELTSScoringResponseDTO {
        let wordCount = words.count
        let effectiveMinutes = max(durationSec / 60.0, 0.08)
        let wpm = min(220, max(35, Int(Double(wordCount) / effectiveMinutes)))

        // 统计异常停顿（词间间隔 > 1.2 秒）
        var longPauses = 0
        for i in 1..<words.count {
            let gapMs = words[i].startMs - words[i - 1].endMs
            if gapMs >= 1200 {
                longPauses += 1
            }
        }

        let lowerWords = words.map { $0.word.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        let fillerCount = lowerWords.filter { fillerWords.contains($0) }.count
        let markerCount = lowerWords.filter { discourseMarkers.contains($0) }.count
        let uniqueWords = Set(lowerWords.filter { $0.count > 2 })
        let ttr = wordCount > 0 ? Double(uniqueWords.count) / Double(wordCount) : 0.0
        let advancedHits = Set(lowerWords.filter { advancedVocabulary.contains($0) })
        let complexHits = lowerWords.filter { complexClauseTriggers.contains($0) }.count

        // 1) 流利度 FC 评分
        var fcScore = 5.5
        if (115...155).contains(wpm) { fcScore += 1.2 }
        else if (95...175).contains(wpm) { fcScore += 0.6 }
        else { fcScore -= 0.4 }

        if wordCount >= (part == .part2 ? 150 : 35) { fcScore += 0.7 }
        else if wordCount >= (part == .part2 ? 90 : 20) { fcScore += 0.3 }
        else { fcScore -= 0.6 }

        fcScore -= Double(min(longPauses, 5)) * 0.25
        fcScore -= Double(min(fillerCount, 6)) * 0.12
        fcScore += Double(min(markerCount, 4)) * 0.2
        fcScore = clampBand(fcScore)

        // 2) 发音 PR 逐词诊断与评分
        let hasRealConfidence = words.contains { $0.confidence > 0.01 }
        var wordDTOs: [IELTSScoringResponseDTO.WordAnalysisDTO] = []
        var errorCount = 0
        var warningCount = 0

        for item in words {
            let clean = item.word.lowercased().trimmingCharacters(in: .punctuationCharacters)
            let pitfall = pronunciationPitfalls[clean]

            var status = "accurate"
            var ipa: String? = pitfall?.ipa
            var issue: String? = nil

            if hasRealConfidence {
                if item.confidence < 0.62 {
                    status = "error"
                    errorCount += 1
                    issue = pitfall?.tipZh ?? "系统端侧语音识别置信度偏低（\(Int(item.confidence * 100))%），建议放慢速度把元音和尾音辅音发饱满，点击上方「听标准发音」对比跟读。"
                } else if item.confidence < 0.84 {
                    status = "warning"
                    warningCount += 1
                    issue = pitfall?.tipZh ?? "清晰度略弱或存在轻微重音/弱读偏差，建议回放原声检查连读与词尾清晰度。"
                } else if let pitfall, pitfall.severity == "error" && item.confidence < 0.92 {
                    status = "warning"
                    warningCount += 1
                    issue = pitfall.tipZh
                }
            } else {
                // 若当前系统端侧模型未返回 confidence 数值，按高频易错词库 + 多音节难度标注重点词
                if let pitfall {
                    status = pitfall.severity
                    if status == "error" { errorCount += 1 } else { warningCount += 1 }
                    issue = pitfall.tipZh
                } else if clean.count >= 10 {
                    status = "warning"
                    warningCount += 1
                    issue = "多音节长词，建议重点核对主重音位置与元音弱读节奏。"
                }
            }

            wordDTOs.append(
                IELTSScoringResponseDTO.WordAnalysisDTO(
                    word: item.word,
                    startMs: item.startMs,
                    endMs: item.endMs,
                    status: status,
                    ipaTarget: ipa,
                    issueZh: issue
                )
            )
        }

        let issueRatio = Double(errorCount * 2 + warningCount) / Double(max(wordCount, 1))
        var prScore = 7.5 - issueRatio * 4.5
        if wordCount < 12 { prScore = min(prScore, 6.0) }
        prScore = clampBand(prScore)

        // 3) 词汇 LR 评分与升级推荐
        var lrScore = 5.5
        if ttr >= 0.62 { lrScore += 0.9 }
        else if ttr >= 0.48 { lrScore += 0.5 }
        lrScore += Double(min(advancedHits.count, 5)) * 0.35
        let basicRepeats = ["good", "very", "nice", "big", "many", "thing"].filter { w in
            lowerWords.filter { $0 == w }.count >= 2
        }
        lrScore -= Double(basicRepeats.count) * 0.2
        lrScore = clampBand(lrScore)

        var upgraded: [String] = []
        if basicRepeats.contains("good") || lowerWords.contains("good") {
            upgraded.append("good → rewarding / worthwhile / genuinely enjoyable")
        }
        if basicRepeats.contains("very") || lowerWords.contains("very") {
            upgraded.append("very → remarkably / undeniably / profoundly")
        }
        if lowerWords.contains("like") {
            upgraded.append("I like... → I'm particularly drawn to... / I have a soft spot for...")
        }
        if upgraded.count < 3 {
            upgraded.append(contentsOf: [
                "What really stood out to me was...（自然引入高分细节）",
                "a breath of fresh air（令人耳目一新）",
                "strike a healthy balance between...（在……之间取得平衡）"
            ])
        }
        upgraded = Array(upgraded.prefix(4))

        // 4) 语法 GRA 评分与常见中式语法检测
        let fullTranscript = words.map(\.word).joined(separator: " ")
        let corrections = detectCommonGrammarIssues(transcript: fullTranscript)
        var graScore = 5.5 + Double(min(complexHits, 5)) * 0.35 - Double(corrections.count) * 0.35
        if wordCount >= 40 && corrections.isEmpty { graScore += 0.4 }
        graScore = clampBand(graScore)

        let rawOverall = (fcScore + prScore + lrScore + graScore) / 4.0
        let overall = clampBand(rawOverall)

        let fcFeedback = "本次共识别 \(wordCount) 词，平均语速 \(wpm) WPM（理想区间 120–150），检测到异常长停顿 \(longPauses) 次，填充词 \(fillerCount) 处，逻辑连接词 \(markerCount) 个。" +
            (wpm < 115 ? " 语速略慢，建议先搭好三段式提纲减少句中停顿。" : (wpm > 155 ? " 语速偏快，注意放慢节奏避免词尾吞音。" : " 语速落入理想考场节奏，继续保持自然衔接！"))

        let prFeedback = "端侧逐词诊断共标出 \(errorCount) 个重点纠音词与 \(warningCount) 个重音/清晰度提示词。点击下方标色单词即可精准切片回放你的原声，并对照标准英音跟读重练。"

        let lrFeedback = "有效词汇不重复率约 \(Int(ttr * 100))%，命中 \(advancedHits.count) 个中高阶词汇。" +
            (basicRepeats.isEmpty ? " 词汇分布较均衡，可进一步融入地道动词短语和习语冲刺 7.5+。" : " 检测到高频重复基础词（\(basicRepeats.joined(separator: ", "))），建议参考下方升级表达替换。")

        let graFeedback = "检测到 \(complexHits) 处从句与逻辑连词结构。" +
            (corrections.isEmpty ? " 未发现典型中式语法硬伤，建议在 Part 2/3 中主动增加非限制性定语从句与让步状语从句拉高语法广度。" : " 发现 \(corrections.count) 处可立即修正的中式表达，详见下方语法纠错清单。")

        return IELTSScoringResponseDTO(
            overallBand: overall,
            criteria: .init(
                fluencyCoherence: .init(score: fcScore, wpm: wpm, longPausesCount: longPauses, feedbackZh: fcFeedback),
                pronunciation: .init(score: prScore, feedbackZh: prFeedback),
                lexicalResource: .init(score: lrScore, upgradedExpressions: upgraded, feedbackZh: lrFeedback),
                grammaticalRange: .init(score: graScore, grammarCorrections: corrections, feedbackZh: graFeedback)
            ),
            wordAnalysis: wordDTOs,
            band8SampleAnswer: sampleAnswerForTopic(part: part, topicTitle: topicTitle)
        )
    }

    private func detectCommonGrammarIssues(transcript: String) -> [IELTSScoringResponseDTO.GrammarCorrectionDTO] {
        let lower = transcript.lowercased()
        let patterns: [(needle: String, original: String, corrected: String, reason: String)] = [
            ("very like", "I very like...", "I really enjoy / I'm quite fond of...", "英文中副词 very 不能直接修饰动词 like，应改用 really enjoy 或 be fond of。"),
            ("more better", "more better", "much better / far better", "better 已是比较级，不可与 more 叠加，强调程度用 much 或 far。"),
            ("there have", "there have...", "there is / there are...", "表示“某处存在某物”应使用 there be 句型，避免中式直译 there have。"),
            ("in my opinion i think", "in my opinion I think", "In my opinion, ... / Personally, I believe...", "in my opinion 与 I think 语义重复，保留其一更地道简洁。"),
            ("every people", "every people", "everyone / everybody", "people 为复数名词，不能直接接在 every 后。"),
            ("didn't went", "didn't went", "didn't go", "助动词 didn't 后动词必须还原为原形 go。"),
            ("i am agree", "I am agree", "I agree / I completely agree", "agree 是实义动词，不需要在前面加 be 动词 am。"),
            ("open the light", "open the light", "turn on the light", "电器开关英语习惯搭配 turn on / switch on。")
        ]

        var found: [IELTSScoringResponseDTO.GrammarCorrectionDTO] = []
        for p in patterns {
            if lower.contains(p.needle) {
                found.append(.init(original: p.original, corrected: p.corrected, reasonZh: p.reason))
            }
        }
        return found
    }

    // MARK: - 2. 本地离线个性化答案定制 & 微调

    func generateCustomAnswerOffline(
        part: IELTSPart,
        topicTitle: String,
        userStoryZh: String,
        targetBand: Double,
        styleMode: String
    ) -> CustomAnswerResponseDTO {
        let isFormal = styleMode.contains("学术")
        let storySnippet = userStoryZh.trimmingCharacters(in: .whitespacesAndNewlines)

        let opener = isFormal
            ? "To address the topic of \(topicTitle), I would like to draw upon a genuinely formative personal experience."
            : "To be completely honest, when it comes to \(topicTitle), one vivid memory immediately springs to mind."

        let coreBody: String
        switch part {
        case .part1:
            coreBody = isFormal
                ? "Generally speaking, this plays a remarkably constructive role in my daily routine. What makes it particularly meaningful is the sense of focus and balance it brings, allowing me to unwind while staying intellectually engaged."
                : "Honestly, it's become a huge part of my everyday routine. I really love how it gives me a breath of fresh air after a hectic day, and it's something I genuinely look forward to whenever I have some downtime."
        case .part2:
            coreBody = isFormal
                ? "Initially, I underestimated how deeply this experience would reshape my perspective. However, as events unfolded, I noticed a decisive turning point that pushed me well outside my comfort zone. What truly stood out to me was not merely the outcome itself, but the resilience and clarity I cultivated along the way. Looking back, it remains a milestone I frequently reflect on whenever I face fresh challenges."
                : "At first, I honestly didn't expect it to leave such a lasting impression on me. But halfway through, something unexpected happened that completely shifted how I looked at the whole situation. What really stuck with me was the warm, authentic atmosphere and the feeling of finally breaking out of my comfort zone. Even today, whenever I look back on it, I still feel a quiet sense of gratitude."
        case .part3:
            coreBody = isFormal
                ? "That is undeniably a nuanced issue with competing priorities. On the one hand, modern developments have significantly broadened accessibility and efficiency; yet on the other hand, rapid change can erode traditional values if left unchecked. Consequently, striking a sustainable long-term balance requires thoughtful effort from both individuals and institutions."
                : "That's a really interesting question, and I think it's a bit of a double-edged sword. On one side, things have definitely become way more convenient compared to twenty years ago; on the other, people sometimes lose that personal touch. Overall, I'd say the key is finding a healthy middle ground."
        }

        let answerEn = "\(opener) \(coreBody)"
        let answerZh = "【已基于你的个人背景离线生成 · 目标 Band \(String(format: "%.1f", targetBand))】\n你的故事核心：「\(storySnippet)」\n\n参考中文思路：说实话，提到「\(topicTitle)」，我脑海里立刻浮现出这段难忘经历。起初我并未意识到它会对我有如此深远的影响，但过程中的关键转折点让我彻底走出舒适圈。真正令我印象深刻的是那份真实氛围与成长感，至今每当回顾这段经历，我都倍感珍惜。（注：本地离线模式已为你搭建标准高分骨架，如需将中文细节逐字深度融入英文长句，可在「设置」切换至云端 Gemini 模式。）"

        return CustomAnswerResponseDTO(
            answerEn: answerEn,
            answerZh: answerZh,
            highlights: [
                .init(phrase: "springs to mind", explanationZh: "立刻浮现在脑海中（替代 I think of，自然地道）"),
                .init(phrase: "step outside my comfort zone", explanationZh: "走出舒适圈（Part 2/3 高频万金油动作表达）"),
                .init(phrase: "leave a lasting impression", explanationZh: "留下持久而深刻的印象（高分动宾搭配）"),
                .init(phrase: "strike a healthy balance", explanationZh: "取得健康平衡（Part 3 辩证高分句型）")
            ],
            coachNoteZh: "当前为「本地独立离线模式」生成的高分骨架。朗读时请结合你的真实中文故事细节自由补充 1–2 句具体时间、地点或人物动作，效果最佳！"
        )
    }

    func refineCustomAnswerOffline(
        currentAnswerEn: String,
        instruction: String
    ) -> CustomAnswerResponseDTO {
        let lower = instruction.lowercased()
        var updated = currentAnswerEn
        var note = "已按你的指令完成本地离线微调。"

        if lower.contains("简短") || lower.contains("短") {
            let sentences = currentAnswerEn.components(separatedBy: ". ").filter { !$0.isEmpty }
            updated = sentences.prefix(3).joined(separator: ". ")
            if !updated.hasSuffix(".") { updated += "." }
            note = "已精简至核心 3 句结构，适合 35–50 秒流畅脱稿输出。"
        } else if lower.contains("口语") || lower.contains("自然") {
            updated = updated
                .replacingOccurrences(of: "To address the topic of", with: "Honestly, talking about")
                .replacingOccurrences(of: "Consequently,", with: "So at the end of the day,")
                .replacingOccurrences(of: "However,", with: "But you know what,")
            note = "已替换为更贴近英美母语者的自然口语连接词。"
        } else if lower.contains("词汇") || lower.contains("升级") || lower.contains("good") {
            updated = updated
                .replacingOccurrences(of: "really love", with: "am genuinely captivated by")
                .replacingOccurrences(of: "good", with: "remarkably rewarding")
                .replacingOccurrences(of: "important", with: "pivotal")
            note = "已将基础词汇升级为 Band 7.5+ 地道搭配。"
        } else {
            updated += " What made that moment truly unforgettable was the genuine sense of personal growth it sparked in me."
            note = "已在结尾补充了一句情绪升华高分句。"
        }

        return CustomAnswerResponseDTO(
            answerEn: updated,
            answerZh: "（本地离线微调版）已保留原核心故事框架，并按「\(instruction)」完成了长度、语气或高分搭配优化。",
            highlights: [
                .init(phrase: "at the end of the day", explanationZh: "归根结底（自然口语总结语）"),
                .init(phrase: "genuinely captivated by", explanationZh: "被深深吸引（替代 very like）"),
                .init(phrase: "spark personal growth", explanationZh: "激发个人成长（地道动词搭配）")
            ],
            coachNoteZh: note
        )
    }

    // MARK: - 3. 本地离线 Part 2 智能串题 + 逐句 Diff

    func generatePart2ClusterOffline(
        groupName: String,
        userStoryZh: String,
        targetBand: Double,
        topics: [(id: String, title: String, bullets: [String])]
    ) -> Part2ClusteringResponseDTO {
        let sharedBodySentences: [(en: String, zh: String)]
        if groupName.contains("人") {
            sharedBodySentences = [
                ("I first crossed paths with them during a rather demanding chapter of my life, when I was struggling with self-doubt.", "我是在人生中一段颇具挑战的时期认识对方的，当时我正饱受自我怀疑的困扰。"),
                ("What really set them apart was their calm analytical mindset and genuine willingness to mentor others without ever sounding condescending.", "真正让对方与众不同的是冷静的分析思维，以及毫无说教感地真诚指导他人的品质。"),
                ("Whenever I hit a bottleneck, they would break complex problems down into manageable steps and encourage me to think independently.", "每当我遇到瓶颈时，对方总会把复杂问题拆解成可执行的小步骤，并鼓励我独立思考。"),
                ("Thanks to that turning point, I not only gained real confidence, but also adopted a far more resilient attitude toward setbacks.", "正因那个转折点，我不仅收获了真正的自信，面对挫折时也拥有了更有韧性的心态。")
            ]
        } else if groupName.contains("旅行") {
            sharedBodySentences = [
                ("The trip took place during an autumn holiday when I desperately needed a break from my hectic routine.", "那次旅行发生在一次秋日假期，当时我迫切需要从繁忙的日常中抽离喘口气。"),
                ("As soon as we arrived, we were greeted by a fascinating blend of historic architecture, lively local markets, and irresistible street food.", "一抵达那里，迎面而来的是历史建筑、热闹本地集市与诱人街头美食交织的迷人氛围。"),
                ("One afternoon, a sudden downpour forced us into a tucked-away neighborhood cafe, which unexpectedly became the highlight of the entire journey.", "有天下午一场突如其来的大雨让我们躲进一家隐秘的街角咖啡馆，竟意外成了整趟旅程的高光时刻。"),
                ("Looking back, it felt like a breath of fresh air that reminded me to slow down and genuinely savor the present moment.", "如今回想起来，那就像一阵清风，提醒我要放慢脚步、真正去享受当下。")
            ]
        } else {
            sharedBodySentences = [
                ("I have owned it for quite a while now, and its sleek, minimalist design still looks as timeless as the day I first unboxed it.", "我拥有它已经有一段时间了，它极简优雅的设计至今仍像刚拆箱那天一样耐看。"),
                ("In my everyday life, it streamlines my workflow and accompanies me through both intense study sessions and quiet evenings.", "在日常生活中，它极大提升了我的效率，陪伴我度过专注学习与安静放松的时光。"),
                ("Beyond its sheer practicality, what makes it truly irreplaceable is the sentimental memory attached to how I got it.", "除了极高的实用价值外，真正让它无可替代的是它背后承载的情感记忆。"),
                ("Even if newer models come out in the future, I know I will always treasure it as a reminder of how far I have come.", "哪怕未来出现更新的款式，我也会一直珍藏它，作为自己一路成长的见证。")
            ]
        }

        let masterEn = sharedBodySentences.map { $0.en }.joined(separator: " ")
        let masterZh = "【核心个人背景：\(userStoryZh.prefix(40))】" + sharedBodySentences.map { $0.zh }.joined()

        let adaptedList = topics.map { topic -> Part2ClusteringResponseDTO.AdaptedTopicDTO in
            let hook = Part2ClusteringResponseDTO.AdaptedSentenceDTO(
                en: "I'd love to tell you about something that fits '\(topic.title)' perfectly.",
                zh: "我想向你分享一个完美契合「\(topic.title)」的真实经历。",
                isAdapted: true
            )
            let reused = sharedBodySentences.map {
                Part2ClusteringResponseDTO.AdaptedSentenceDTO(en: $0.en, zh: $0.zh, isAdapted: false)
            }
            let closer = Part2ClusteringResponseDTO.AdaptedSentenceDTO(
                en: "All in all, that is precisely why this experience stands out whenever I think about \(topic.title.lowercased()).",
                zh: "总而言之，这正是每当提到该话题时，这段经历总能脱颖而出的原因。",
                isAdapted: true
            )
            return .init(topicId: topic.id, topicTitle: topic.title, sentences: [hook] + reused + [closer])
        }

        return Part2ClusteringResponseDTO(
            masterStory: .init(
                en: masterEn,
                zh: masterZh,
                keyVocabulary: [
                    .init(phrase: "cross paths with", meaningZh: "与某人结识/有交集"),
                    .init(phrase: "hit a bottleneck", meaningZh: "遇到瓶颈"),
                    .init(phrase: "a breath of fresh air", meaningZh: "令人耳目一新"),
                    .init(phrase: "sentimental value", meaningZh: "情感纪念价值")
                ]
            ),
            adaptedTopics: adaptedList
        )
    }

    // MARK: - 4. 本地离线 Part 3 追问生成

    func generatePart3FollowUpsOffline(part2TopicTitle: String) -> Part3FollowUpResponseDTO {
        let lower = part2TopicTitle.lowercased()
        let qs: [String]
        if lower.contains("person") || lower.contains("leader") || lower.contains("intelligent") {
            qs = [
                "What personal qualities make someone a truly inspiring role model today?",
                "Do you think young people are influenced more by their parents or by public figures online?",
                "Can leadership and emotional intelligence be taught, or are they mostly innate?",
                "How has the definition of a successful person changed over the past twenty years?"
            ]
        } else if lower.contains("trip") || lower.contains("place") || lower.contains("city") {
            qs = [
                "Why do you think people travel far more frequently than previous generations?",
                "Does mass tourism bring more benefits or challenges to historic destinations?",
                "How can governments protect local culture while promoting economic growth?",
                "Do you think virtual travel experiences will ever replace physical journeys?"
            ]
        } else {
            qs = [
                "Why do people attach strong emotional meaning to certain everyday objects?",
                "How has modern technology reshaped the way we work and relax at home?",
                "Do advertisements encourage consumers to replace products faster than necessary?",
                "Do you think younger generations are becoming more conscious about sustainability?"
            ]
        }
        return Part3FollowUpResponseDTO(summaryOfPart2: part2TopicTitle, questions: qs)
    }

    // MARK: - 辅助工具函数

    private func clampBand(_ raw: Double) -> Double {
        let clamped = min(8.5, max(4.5, raw))
        return (clamped * 2.0).rounded() / 2.0
    }

    private func readAudioDuration(url: URL) -> Double {
        guard let file = try? AVAudioFile(forReading: url) else { return 5.0 }
        let sampleRate = file.processingFormat.sampleRate
        guard sampleRate > 0 else { return 5.0 }
        return Double(file.length) / sampleRate
    }

    private func analyzeAcousticPauses(url: URL) -> (speechRatio: Double, longPauses: Int) {
        guard let file = try? AVAudioFile(forReading: url),
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: file.processingFormat.sampleRate, channels: 1, interleaved: false) else {
            return (0.5, 1)
        }
        let frameCount = AVAudioFrameCount(min(file.length, 24_000 * 180))
        guard frameCount > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return (0.5, 1)
        }
        do {
            try file.read(into: buffer, frameCount: frameCount)
        } catch {
            return (0.5, 1)
        }
        guard let channel = buffer.floatChannelData?[0] else { return (0.5, 1) }

        let sr = Int(format.sampleRate)
        let windowSize = max(1, sr / 5) // 200ms 窗口
        let totalSamples = Int(buffer.frameLength)
        var speechWindows = 0
        var totalWindows = 0
        var consecutiveSilent = 0
        var longPauses = 0

        var idx = 0
        while idx + windowSize <= totalSamples {
            var sumSq: Float = 0
            for j in idx..<(idx + windowSize) {
                let v = channel[j]
                sumSq += v * v
            }
            let rms = sqrt(sumSq / Float(windowSize))
            totalWindows += 1
            if rms > 0.015 {
                speechWindows += 1
                if consecutiveSilent >= 6 { // >= 1.2s
                    longPauses += 1
                }
                consecutiveSilent = 0
            } else {
                consecutiveSilent += 1
            }
            idx += windowSize
        }
        let ratio = totalWindows > 0 ? Double(speechWindows) / Double(totalWindows) : 0.5
        return (ratio, longPauses)
    }

    private func buildNoTranscriptFallback(
        part: IELTSPart,
        topicTitle: String,
        durationSec: Double,
        estimatedWPM: Int,
        longPauses: Int,
        speechAuthorized: Bool
    ) -> IELTSScoringResponseDTO {
        let hint = speechAuthorized
            ? "未从音频中识别到清晰英文语句（可能是录音时间过短、环境安静或音量偏低）。请靠近麦克风清晰朗读英文 10 秒以上再试。"
            : "尚未开启「语音识别」权限，本地离线引擎仅完成了声学停顿分析。请前往 iPhone「设置 → Talkaa 个人版」开启语音识别以解锁逐词标色与点词纠音。"
        return IELTSScoringResponseDTO(
            overallBand: 5.5,
            criteria: .init(
                fluencyCoherence: .init(score: 5.5, wpm: estimatedWPM, longPausesCount: longPauses, feedbackZh: "录音时长约 \(Int(durationSec)) 秒。\(hint)"),
                pronunciation: .init(score: 5.5, feedbackZh: hint),
                lexicalResource: .init(score: 5.5, upgradedExpressions: [
                    "To be completely honest, ...",
                    "What really stood out to me was...",
                    "strike a healthy balance between..."
                ], feedbackZh: "检测到有效转写文本较少，建议开启语音识别权限后完整作答 20 秒以上获取词汇丰富度评估。"),
                grammaticalRange: .init(score: 5.5, grammarCorrections: [], feedbackZh: "请清晰输出 2–3 句以上英文完整回答，以激活本地复合句与中式语法纠错分析。")
            ),
            wordAnalysis: [],
            band8SampleAnswer: sampleAnswerForTopic(part: part, topicTitle: topicTitle)
        )
    }

    private func sampleAnswerForTopic(part: IELTSPart, topicTitle: String) -> String {
        switch part {
        case .part1:
            return "To be completely honest, when it comes to \(topicTitle.lowercased()), it plays quite a meaningful role in my day-to-day routine. I find that keeping a balanced approach helps me stay energized without feeling overwhelmed, especially during busy workdays."
        case .part2:
            return "I'd love to talk about an experience closely connected to \(topicTitle.lowercased()). It took place a couple of years ago at a time when I was eager to step outside my comfort zone. What really stood out to me wasn't just the immediate excitement, but the quiet sense of perspective it left behind. Looking back, it felt like a breath of fresh air that genuinely reshaped how I approach challenges today."
        case .part3:
            return "That's a nuanced question, and I think it's undeniably a double-edged sword. On the one hand, rapid modernization has opened up remarkable opportunities that previous generations could barely imagine; yet on the other, it also places new pressures on communities to preserve authenticity. Ultimately, striking a sustainable balance between innovation and tradition is essential."
        }
    }
}

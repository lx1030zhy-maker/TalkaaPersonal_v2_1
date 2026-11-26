import Foundation

enum AIEngineMode: String, CaseIterable, Identifiable, Sendable {
    case offline = "offline"
    case cloud = "cloud"

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .offline: return "本地独立引擎（免 Key 免联网）"
        case .cloud: return "Gemini 云端深度引擎"
        }
    }

    var shortBadge: String {
        switch self {
        case .offline: return "独立离线引擎"
        case .cloud: return "Gemini 云端"
        }
    }
}

/// 统一 AI 业务入口：支持完全不连云端 AI 独立运行，也支持随时切入 Gemini 云端增强模式
actor AIEngineRouter {
    static let shared = AIEngineRouter()

    var currentMode: AIEngineMode {
        let raw = UserDefaults.standard.string(forKey: "ai_engine_mode") ?? AIEngineMode.offline.rawValue
        return AIEngineMode(rawValue: raw) ?? .offline
    }

    func evaluateAudioAnswer(
        audioURL: URL,
        part: IELTSPart,
        topicTitle: String,
        promptText: String,
        cueCardBullets: [String] = []
    ) async throws -> (dto: IELTSScoringResponseDTO, usedCloud: Bool) {
        if currentMode == .cloud, KeychainManager.shared.loadAPIKey() != nil {
            let dto = try await GeminiNeonService.shared.evaluateAudioAnswer(
                audioURL: audioURL,
                part: part,
                topicTitle: topicTitle,
                promptText: promptText,
                cueCardBullets: cueCardBullets
            )
            return (dto, true)
        } else {
            let dto = await LocalCoachingEngine.shared.evaluateAudioOffline(
                audioURL: audioURL,
                part: part,
                topicTitle: topicTitle,
                promptText: promptText
            )
            return (dto, false)
        }
    }

    func evaluateFullMockExam(
        audioURLs: [URL],
        part1Summary: String,
        part2Topic: String,
        part3Questions: [String]
    ) async throws -> IELTSScoringResponseDTO {
        if currentMode == .cloud, KeychainManager.shared.loadAPIKey() != nil {
            return try await GeminiNeonService.shared.evaluateFullMockExam(
                audioURLs: audioURLs,
                part1Summary: part1Summary,
                part2Topic: part2Topic,
                part3Questions: part3Questions
            )
        } else {
            return await LocalCoachingEngine.shared.evaluateFullMockOffline(
                audioURLs: audioURLs,
                part2Topic: part2Topic
            )
        }
    }

    func generatePart3FollowUpQuestions(
        part2AudioURL: URL,
        part2TopicTitle: String
    ) async throws -> Part3FollowUpResponseDTO {
        if currentMode == .cloud, KeychainManager.shared.loadAPIKey() != nil {
            return try await GeminiNeonService.shared.generatePart3FollowUpQuestions(
                part2AudioURL: part2AudioURL,
                part2TopicTitle: part2TopicTitle
            )
        } else {
            return await LocalCoachingEngine.shared.generatePart3FollowUpsOffline(
                part2TopicTitle: part2TopicTitle
            )
        }
    }

    func generatePart2ClusterAdaptation(
        groupName: String,
        userStoryZh: String,
        targetBand: Double,
        topics: [(id: String, title: String, bullets: [String])]
    ) async throws -> Part2ClusteringResponseDTO {
        if currentMode == .cloud, KeychainManager.shared.loadAPIKey() != nil {
            return try await GeminiNeonService.shared.generatePart2ClusterAdaptation(
                userStoryZh: userStoryZh,
                targetBand: targetBand,
                topics: topics
            )
        } else {
            return await LocalCoachingEngine.shared.generatePart2ClusterOffline(
                groupName: groupName,
                userStoryZh: userStoryZh,
                targetBand: targetBand,
                topics: topics
            )
        }
    }

    func generateCustomAnswer(
        part: IELTSPart,
        topicTitle: String,
        promptText: String,
        userStoryZh: String,
        targetBand: Double,
        styleMode: String
    ) async throws -> CustomAnswerResponseDTO {
        if currentMode == .cloud, KeychainManager.shared.loadAPIKey() != nil {
            return try await GeminiNeonService.shared.generateCustomAnswer(
                part: part,
                topicTitle: topicTitle,
                promptText: promptText,
                userStoryZh: userStoryZh,
                targetBand: targetBand,
                styleMode: styleMode
            )
        } else {
            return await LocalCoachingEngine.shared.generateCustomAnswerOffline(
                part: part,
                topicTitle: topicTitle,
                userStoryZh: userStoryZh,
                targetBand: targetBand,
                styleMode: styleMode
            )
        }
    }

    func refineCustomAnswer(
        topicTitle: String,
        currentAnswerEn: String,
        targetBand: Double,
        styleMode: String,
        refinementInstruction: String
    ) async throws -> CustomAnswerResponseDTO {
        if currentMode == .cloud, KeychainManager.shared.loadAPIKey() != nil {
            return try await GeminiNeonService.shared.refineCustomAnswer(
                topicTitle: topicTitle,
                currentAnswerEn: currentAnswerEn,
                targetBand: targetBand,
                styleMode: styleMode,
                refinementInstruction: refinementInstruction
            )
        } else {
            return await LocalCoachingEngine.shared.refineCustomAnswerOffline(
                currentAnswerEn: currentAnswerEn,
                instruction: refinementInstruction
            )
        }
    }
}

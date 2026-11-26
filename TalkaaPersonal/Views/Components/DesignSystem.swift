import SwiftUI

// MARK: - 视觉主题系统（旗舰极简质感）

enum TalkaaTheme {
    static let brandIndigo = Color(red: 0.29, green: 0.25, blue: 0.88)      // #4A40E0
    static let brandViolet = Color(red: 0.49, green: 0.24, blue: 0.93)      // #7D3DED
    static let brandSky = Color(red: 0.22, green: 0.56, blue: 0.98)         // #388FFA
    static let emerald = Color(red: 0.08, green: 0.72, blue: 0.51)          // #14B882
    static let amber = Color(red: 0.96, green: 0.62, blue: 0.07)            // #F59E12
    static let coral = Color(red: 0.94, green: 0.27, blue: 0.36)            // #F0455C

    static var heroGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.14, green: 0.13, blue: 0.36),
                brandIndigo,
                brandViolet
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var primaryButtonGradient: LinearGradient {
        LinearGradient(
            colors: [brandIndigo, brandViolet],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    static var recordingGradient: LinearGradient {
        LinearGradient(
            colors: [coral, Color(red: 0.85, green: 0.15, blue: 0.35)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

// MARK: - 高级悬浮卡片修饰符

struct PremiumCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 22
    var padding: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.primary.opacity(0.06), lineWidth: 0.8)
            )
            .shadow(color: Color.black.opacity(0.045), radius: 14, x: 0, y: 6)
    }
}

extension View {
    func premiumCard(cornerRadius: CGFloat = 22, padding: CGFloat = 18) -> some View {
        modifier(PremiumCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}

// MARK: - 渐变主行动按钮样式

struct GradientPrimaryButtonStyle: ButtonStyle {
    var isDisabled: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                Group {
                    if isDisabled {
                        Color.secondary.opacity(0.35)
                    } else {
                        TalkaaTheme.primaryButtonGradient
                    }
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: isDisabled ? Color.clear : TalkaaTheme.brandIndigo.opacity(0.32), radius: 10, y: 5)
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - 雅思总分圆环仪表 (0.0 - 9.0)

struct BandRingGauge: View {
    let score: Double
    var size: CGFloat = 124
    var lineWidth: CGFloat = 11

    @State private var animatedProgress: Double = 0

    private var targetProgress: Double {
        min(max(score / 9.0, 0), 1.0)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(TalkaaTheme.brandIndigo.opacity(0.12), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: animatedProgress)
                .stroke(
                    AngularGradient(
                        colors: [TalkaaTheme.brandSky, TalkaaTheme.brandIndigo, TalkaaTheme.brandViolet, TalkaaTheme.brandSky],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            VStack(spacing: 2) {
                Text("BAND")
                    .font(.system(size: size * 0.09, weight: .bold, design: .rounded))
                    .tracking(1.5)
                    .foregroundStyle(.secondary)
                Text(String(format: "%.1f", score))
                    .font(.system(size: size * 0.34, weight: .heavy, design: .rounded))
                    .foregroundStyle(TalkaaTheme.brandIndigo)
                    .contentTransition(.numericText())
                Text("/ 9.0")
                    .font(.system(size: size * 0.10, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: size, height: size)
        .onAppear {
            withAnimation(.spring(response: 0.85, dampingFraction: 0.78)) {
                animatedProgress = targetProgress
            }
        }
        .onChange(of: score) { _, _ in
            withAnimation(.spring(response: 0.65, dampingFraction: 0.8)) {
                animatedProgress = targetProgress
            }
        }
    }
}

// MARK: - AI 考官呼吸光球（朗读英文时柔和律动）

struct ExaminerVoiceOrb: View {
    let isSpeaking: Bool
    var size: CGFloat = 54

    @State private var pulse = false

    var body: some View {
        ZStack {
            if isSpeaking {
                Circle()
                    .fill(TalkaaTheme.brandViolet.opacity(0.22))
                    .frame(width: size * (pulse ? 1.55 : 1.15), height: size * (pulse ? 1.55 : 1.15))
                    .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)

                Circle()
                    .stroke(TalkaaTheme.brandSky.opacity(0.45), lineWidth: 1.5)
                    .frame(width: size * (pulse ? 1.32 : 1.05), height: size * (pulse ? 1.32 : 1.05))
                    .animation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true), value: pulse)
            }

            Circle()
                .fill(TalkaaTheme.heroGradient)
                .frame(width: size, height: size)
                .shadow(color: TalkaaTheme.brandIndigo.opacity(0.35), radius: 10, y: 4)

            Image(systemName: isSpeaking ? "waveform" : "person.wave.2.fill")
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(.white)
                .symbolEffect(.variableColor.iterative, isActive: isSpeaking)
        }
        .onAppear { pulse = isSpeaking }
        .onChange(of: isSpeaking) { _, newValue in
            pulse = newValue
        }
    }
}

// MARK: - 引擎运行模式胶囊标签

struct EngineModePill: View {
    @AppStorage("ai_engine_mode") private var modeRaw = AIEngineMode.offline.rawValue

    private var isCloud: Bool {
        modeRaw == AIEngineMode.cloud.rawValue && KeychainManager.shared.loadAPIKey() != nil
    }

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(isCloud ? TalkaaTheme.brandSky : TalkaaTheme.emerald)
                .frame(width: 7, height: 7)
            Text(isCloud ? "Gemini 云端引擎" : "本地独立引擎")
                .font(.caption2.bold())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
    }
}

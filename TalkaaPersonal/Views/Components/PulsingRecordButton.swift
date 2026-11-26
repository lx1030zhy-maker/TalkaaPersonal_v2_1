import SwiftUI

struct PulsingRecordButton: View {
    let isRecording: Bool
    let amplitude: Float
    let waveformSamples: [Float]
    let duration: TimeInterval
    @Binding var isLocked: Bool
    let onStart: () -> Void
    let onStop: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            if isRecording {
                VStack(spacing: 8) {
                    HStack(alignment: .center, spacing: 3.5) {
                        ForEach(Array(waveformSamples.enumerated()), id: \.offset) { idx, sample in
                            let centerWeight = 1.0 - abs(Double(idx) - 17.5) / 22.0
                            RoundedRectangle(cornerRadius: 3)
                                .fill(TalkaaTheme.recordingGradient)
                                .frame(width: 4, height: max(6, CGFloat(sample) * 48 * CGFloat(max(0.45, centerWeight))))
                                .animation(.interpolatingSpring(stiffness: 240, damping: 20), value: sample)
                        }
                    }
                    .frame(height: 50)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(TalkaaTheme.coral)
                            .frame(width: 8, height: 8)
                        Text(formatDuration(duration))
                            .font(.system(.title3, design: .rounded, weight: .bold).monospacedDigit())
                            .foregroundStyle(TalkaaTheme.coral)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .background(TalkaaTheme.coral.opacity(0.1))
                    .clipShape(Capsule())
                }
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }

            HStack(spacing: 32) {
                if isRecording {
                    Button {
                        if !isLocked { onCancel() }
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 18, weight: .semibold))
                                .frame(width: 46, height: 46)
                                .background(Color(.secondarySystemBackground))
                                .clipShape(Circle())
                            Text("重录")
                                .font(.caption2.bold())
                        }
                        .foregroundStyle(isLocked ? Color.secondary.opacity(0.3) : Color.secondary)
                    }
                    .disabled(isLocked)
                }

                // 中央光环主按键
                ZStack {
                    if isRecording {
                        Circle()
                            .fill(TalkaaTheme.coral.opacity(0.14))
                            .frame(width: 108 + CGFloat(amplitude) * 38, height: 108 + CGFloat(amplitude) * 38)
                            .animation(.easeOut(duration: 0.08), value: amplitude)

                        Circle()
                            .stroke(TalkaaTheme.coral.opacity(0.38), lineWidth: 2)
                            .frame(width: 92 + CGFloat(amplitude) * 22, height: 92 + CGFloat(amplitude) * 22)
                            .animation(.easeOut(duration: 0.08), value: amplitude)
                    } else {
                        Circle()
                            .fill(TalkaaTheme.brandIndigo.opacity(0.10))
                            .frame(width: 98, height: 98)
                        Circle()
                            .stroke(TalkaaTheme.brandIndigo.opacity(0.18), lineWidth: 1.5)
                            .frame(width: 112, height: 112)
                    }

                    Button {
                        if isRecording {
                            guard !isLocked else { return }
                            onStop()
                        } else {
                            onStart()
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(isRecording ? TalkaaTheme.recordingGradient : TalkaaTheme.primaryButtonGradient)
                                .frame(width: 80, height: 80)
                                .shadow(
                                    color: (isRecording ? TalkaaTheme.coral : TalkaaTheme.brandIndigo).opacity(0.42),
                                    radius: 16,
                                    y: 8
                                )

                            if isRecording {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.white)
                                    .frame(width: 24, height: 24)
                                    .opacity(isLocked ? 0.5 : 1.0)
                            } else {
                                Image(systemName: "mic.fill")
                                    .font(.system(size: 30, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                    .sensoryFeedback(.impact(weight: .medium), trigger: isRecording)
                }
                .frame(width: 120, height: 120)

                if isRecording {
                    Button {
                        withAnimation(.spring(duration: 0.25)) {
                            isLocked.toggle()
                        }
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: isLocked ? "lock.fill" : "lock.open")
                                .font(.system(size: 18, weight: .semibold))
                                .frame(width: 46, height: 46)
                                .background(isLocked ? TalkaaTheme.amber.opacity(0.16) : Color(.secondarySystemBackground))
                                .clipShape(Circle())
                            Text(isLocked ? "已锁定" : "防误触")
                                .font(.caption2.bold())
                        }
                        .foregroundStyle(isLocked ? TalkaaTheme.amber : Color.secondary)
                    }
                }
            }

            Text(hintText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 6)
    }

    private var hintText: String {
        if !isRecording {
            return "轻点麦克风开始作答 · 支持免联网独立评测与云端深度评分"
        }
        return isLocked ? "防误触已开启 · 点右侧橙色锁解锁后即可结束并评分" : "正在收录清晰英文语音 · 点击中央红钮提交评测"
    }

    private func formatDuration(_ t: TimeInterval) -> String {
        let mins = Int(t) / 60
        let secs = Int(t) % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

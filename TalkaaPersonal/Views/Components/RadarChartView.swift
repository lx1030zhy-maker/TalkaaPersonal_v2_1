import SwiftUI

struct RadarChartView: View {
    let fluency: Double
    let pronunciation: Double
    let lexical: Double
    let grammar: Double

    private let maxScore: Double = 9.0
    private let labels = ["流利度 FC", "发音 PR", "词汇 LR", "语法 GRA"]

    private var values: [Double] {
        [fluency, pronunciation, lexical, grammar]
    }

    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radius = min(geo.size.width, geo.size.height) * 0.34

            ZStack {
                ForEach([0.33, 0.66, 1.0], id: \.self) { scale in
                    polygonPath(center: center, radius: radius * scale, ratios: [1, 1, 1, 1])
                        .fill(TalkaaTheme.brandIndigo.opacity(scale == 1.0 ? 0.03 : 0.02))
                    polygonPath(center: center, radius: radius * scale, ratios: [1, 1, 1, 1])
                        .stroke(TalkaaTheme.brandIndigo.opacity(0.16), lineWidth: 1)
                }

                ForEach(0..<4, id: \.self) { idx in
                    let pt = point(center: center, radius: radius, index: idx)
                    Path { path in
                        path.move(to: center)
                        path.addLine(to: pt)
                    }
                    .stroke(Color.secondary.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                }

                let ratios = values.map { max(0.08, min(1.0, $0 / maxScore)) }
                polygonPath(center: center, radius: radius, ratios: ratios)
                    .fill(
                        LinearGradient(
                            colors: [TalkaaTheme.brandViolet.opacity(0.38), TalkaaTheme.brandSky.opacity(0.22)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                polygonPath(center: center, radius: radius, ratios: ratios)
                    .stroke(TalkaaTheme.primaryButtonGradient, lineWidth: 2.8)

                ForEach(0..<4, id: \.self) { idx in
                    let pt = point(center: center, radius: radius * ratios[idx], index: idx)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().stroke(TalkaaTheme.brandIndigo, lineWidth: 3))
                        .position(pt)
                }

                ForEach(0..<4, id: \.self) { idx in
                    let labelPt = point(center: center, radius: radius + 34, index: idx)
                    VStack(spacing: 2) {
                        Text(labels[idx])
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.1f", values[idx]))
                            .font(.caption.bold().monospacedDigit())
                            .foregroundStyle(TalkaaTheme.brandIndigo)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(TalkaaTheme.brandIndigo.opacity(0.1))
                            .clipShape(Capsule())
                    }
                    .position(labelPt)
                }
            }
        }
        .frame(height: 245)
    }

    private func angle(for index: Int) -> Double {
        (Double(index) * .pi / 2.0) - (.pi / 2.0)
    }

    private func point(center: CGPoint, radius: CGFloat, index: Int) -> CGPoint {
        let a = angle(for: index)
        return CGPoint(x: center.x + CoreGraphics.cos(CGFloat(a)) * radius, y: center.y + CoreGraphics.sin(CGFloat(a)) * radius)
    }

    private func polygonPath(center: CGPoint, radius: CGFloat, ratios: [Double]) -> Path {
        Path { path in
            for i in 0..<4 {
                let pt = point(center: center, radius: radius * ratios[i], index: i)
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
        }
    }
}

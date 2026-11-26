import SwiftUI

struct StoryStudioHubView: View {
    enum StudioTab: String, CaseIterable {
        case clustering = "Part 2 智能串题"
        case customAnswer = "个性化答案定制"
    }

    @State private var selectedTab: StudioTab = .clustering

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    ForEach(StudioTab.allCases, id: \.self) { tab in
                        let active = (selectedTab == tab)
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                                selectedTab = tab
                            }
                        } label: {
                            Text(tab.rawValue)
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(active ? TalkaaTheme.brandIndigo : Color(.systemBackground))
                                .foregroundStyle(active ? Color.white : Color.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .shadow(color: active ? TalkaaTheme.brandIndigo.opacity(0.24) : Color.black.opacity(0.02), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 10)

                if selectedTab == .clustering {
                    TopicClusteringView()
                } else {
                    CustomAnswerView(preselectedQuestion: nil)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("串题与专属定制")
        }
    }
}

import SwiftUI

@main
struct DshPocketApp: App {
    @StateObject private var settingsStore = SettingsStore()
    @StateObject private var client = ChatClient()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settingsStore)
                .environmentObject(client)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: SettingsStore
    @EnvironmentObject private var client: ChatClient
    @State private var showSettings = false

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            if store.settings.isValid {
                ChatView(showSettings: $showSettings)
            } else {
                OnboardingView(showSettings: $showSettings)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(store)
                .environmentObject(client)
                .preferredColorScheme(.dark)
        }
    }
}

/// 首次启动的引导页
struct OnboardingView: View {
    @Binding var showSettings: Bool

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Theme.card)
                    .frame(width: 96, height: 96)
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .stroke(Theme.stroke, lineWidth: 1)
                    )
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 38, weight: .medium))
                    .foregroundStyle(LinearGradient(colors: [Theme.accent, Theme.accentSoft],
                                                    startPoint: .top, endPoint: .bottom))
            }
            .padding(.bottom, 28)

            Text("口袋 DSH")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.text)

            Text("在手机上连接你的 DSH，随时问一句。")
                .font(.system(size: 15))
                .foregroundStyle(Theme.textDim)
                .multilineTextAlignment(.center)
                .padding(.top, 10)
                .padding(.horizontal, 40)

            Spacer()

            Button {
                showSettings = true
            } label: {
                Text("开始配置")
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, 28)
            .padding(.bottom, 40)
        }
    }
}

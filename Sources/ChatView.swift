import SwiftUI

struct ChatView: View {
    @EnvironmentObject private var store: SettingsStore
    @EnvironmentObject private var client: ChatClient
    @Binding var showSettings: Bool

    @State private var draft = ""
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.stroke)
            messageList
            composer
        }
    }

    // MARK: - 顶栏

    private var header: some View {
        HStack(spacing: 10) {
            StatusDot(state: client.state)
            Text("口袋 DSH")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.text)

            Spacer()

            Button {
                Task { await client.startNewChat() }
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                    .frame(width: 34, height: 34)
            }
            .disabled(!client.state.isReady)

            Button {
                showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                    .frame(width: 34, height: 34)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.background)
    }

    // MARK: - 消息区

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if client.messages.isEmpty {
                        emptyState
                            .padding(.top, 80)
                    }

                    ForEach(client.messages) { message in
                        MessageBubble(message: message)
                            .id(message.id)
                    }

                    if client.isBusy {
                        ThinkingRow()
                            .id("thinking")
                    }

                    if case .failed(let reason) = client.state {
                        ErrorBanner(text: reason) {
                            Task { await client.connect(settings: store.settings) }
                        }
                        .id("error")
                    }

                    if let lastError = client.lastError {
                        ErrorBanner(text: lastError) {
                            client.lastError = nil
                        }
                        .id("lastError")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 18)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: client.messages.count) { _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(client.messages.last?.id, anchor: .bottom)
                }
            }
            .onChange(of: client.isBusy) { busy in
                guard busy else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thinking", anchor: .bottom)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Theme.textDim)
            Text("问点什么吧")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.textDim)
            Text(store.settings.mode == .dsh
                 ? "消息会发到你自己电脑上的 DSH"
                 : "直连模型接口，不经过电脑")
                .font(.system(size: 13))
                .foregroundStyle(Color.white.opacity(0.3))
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 输入区

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("说点什么…", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .font(.system(size: 15))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Theme.card)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(Theme.stroke, lineWidth: 1)
                        )
                )
                .focused($inputFocused)

            Button {
                send()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(
                        Circle().fill(canSend
                                      ? AnyShapeStyle(LinearGradient(colors: [Theme.accent, Theme.accentSoft],
                                                                     startPoint: .top, endPoint: .bottom))
                                      : AnyShapeStyle(Theme.cardSoft))
                    )
            }
            .disabled(!canSend)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(Theme.background)
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && client.state.isReady
    }

    private func send() {
        let text = draft
        draft = ""
        Task { await client.send(text) }
    }
}

// MARK: - 气泡

struct MessageBubble: View {
    let message: ChatMessage

    private var isUser: Bool { message.role == .user }

    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 48) }

            Text(message.text)
                .font(.system(size: 15.5))
                .lineSpacing(3)
                .foregroundStyle(isUser ? Color.white : Theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(isUser
                              ? AnyShapeStyle(LinearGradient(colors: [Theme.accent, Theme.accentSoft],
                                                             startPoint: .topLeading,
                                                             endPoint: .bottomTrailing))
                              : AnyShapeStyle(Theme.card))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Theme.stroke, lineWidth: isUser ? 0 : 1)
                )
                .textSelection(.enabled)

            if !isUser { Spacer(minLength: 48) }
        }
    }
}

struct ThinkingRow: View {
    @State private var phase = 0
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { index in
                Circle()
                    .fill(Theme.textDim)
                    .frame(width: 6, height: 6)
                    .opacity(phase == index ? 1 : 0.28)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Theme.stroke, lineWidth: 1)
                )
        )
        .onReceive(timer) { _ in
            phase = (phase + 1) % 3
        }
    }
}

struct ErrorBanner: View {
    let text: String
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13))
                Text(text)
                    .font(.system(size: 13))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Theme.danger)

            Button("重试连接", action: retry)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accent)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.danger.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Theme.danger.opacity(0.25), lineWidth: 1)
                )
        )
    }
}

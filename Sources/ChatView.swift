import SwiftUI
import PhotosUI
import UIKit

struct ChatView: View {
    let conversationID: UUID

    @EnvironmentObject private var store: SettingsStore
    @EnvironmentObject private var client: ChatClient
    @EnvironmentObject private var history: HistoryStore
    @Environment(\.dismiss) private var dismiss

    @State private var draft = ""
    @State private var showSettings = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var pickedImage: Data?
    @State private var opened = false
    @FocusState private var inputFocused: Bool

    private var title: String {
        history.conversation(id: conversationID)?.title ?? "对话"
    }

    /// 这条对话自己的后端模式（不跟随设置页的默认值，切了也不会串）
    private var conversationMode: BackendMode {
        history.conversation(id: conversationID)?.mode ?? store.settings.mode
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.stroke)
            messageList
            composer
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            guard !opened else { return }
            opened = true
            await openConversation()
        }
        .onChange(of: client.messages.count) { _ in persist() }
        .onChange(of: client.isBusy) { busy in
            if !busy { persist() }
        }
        .onChange(of: client.activeSessionId) { _ in persist() }
        .onDisappear { persist() }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(store)
                .environmentObject(client)
                .preferredColorScheme(.dark)
        }
    }

    // MARK: - 顶栏

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textDim)
                    .frame(width: 34, height: 34)
            }

            StatusDot(state: client.state)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)

                Text(conversationMode.label)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.3))
            }

            Spacer()

            Button {
                showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                    .frame(width: 34, height: 34)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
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
                            Task { await openConversation() }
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
            Text(conversationMode == .dsh
                 ? "消息会发到你自己电脑上的 DSH"
                 : "直连模型接口，不经过电脑")
                .font(.system(size: 13))
                .foregroundStyle(Color.white.opacity(0.3))
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 输入区

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let pickedImage, let preview = UIImage(data: pickedImage) {
                HStack(spacing: 8) {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Text("图片已选好，发送时一起发出去")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textDim)

                    Spacer()

                    Button {
                        self.pickedImage = nil
                        self.pickedItem = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.textDim)
                    }
                }
            }

            HStack(alignment: .bottom, spacing: 10) {
                PhotosPicker(selection: $pickedItem, matching: .images, photoLibrary: .shared()) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .frame(width: 40, height: 42)
                }
                .onChange(of: pickedItem) { item in
                    guard let item else { return }
                    Task {
                        if let data = try? await item.loadTransferable(type: Data.self) {
                            pickedImage = Self.downscale(data)
                        }
                    }
                }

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
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(Theme.background)
    }

    private var canSend: Bool {
        let hasText = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return (hasText || pickedImage != nil) && client.state.isReady
    }

    private func send() {
        let text = draft
        let image = pickedImage
        draft = ""
        pickedImage = nil
        pickedItem = nil
        Task { await client.send(text, image: image) }
    }

    /// 图片太大就直接发会很慢，压到长边 1280、JPEG 0.75
    private static func downscale(_ data: Data, maxSide: CGFloat = 1280) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let side = max(image.size.width, image.size.height)
        let scale = side > maxSide ? maxSide / side : 1
        let target = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: target)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        return resized.jpegData(compressionQuality: 0.75)
    }

    // MARK: - 打开与存档

    private func openConversation() async {
        guard let conversation = history.conversation(id: conversationID) else { return }
        await client.open(conversation, settings: store.settings)
    }

    private func persist() {
        var conversation = history.conversation(id: conversationID)
            ?? Conversation(mode: store.settings.mode)
        conversation.id = conversationID

        conversation.dshSessionId = client.activeSessionId
        conversation.messages = client.messages.map { message in
            StoredMessage(role: message.role == .user ? "user" : "assistant",
                          text: message.text,
                          date: Date(),
                          image: message.image)
        }
        history.upsert(conversation)
    }
}

// MARK: - 气泡

struct MessageBubble: View {
    let message: ChatMessage

    private var isUser: Bool { message.role == .user }

    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 48) }

            VStack(alignment: .leading, spacing: 8) {
                if let data = message.image, let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if !message.text.isEmpty {
                    Text(message.text)
                        .font(.system(size: 15.5))
                        .lineSpacing(3)
                        .foregroundStyle(isUser ? Color.white : Theme.text)
                }
            }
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

            Button("重试", action: retry)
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

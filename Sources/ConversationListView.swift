import SwiftUI

struct ConversationListView: View {
    @EnvironmentObject private var store: SettingsStore
    @EnvironmentObject private var history: HistoryStore
    @EnvironmentObject private var client: ChatClient

    @State private var path: [UUID] = []
    @State private var showSettings = false

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Theme.background.ignoresSafeArea()

                if history.conversations.isEmpty {
                    emptyState
                } else {
                    conversationList
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .navigationDestination(for: UUID.self) { id in
                ChatView(conversationID: id)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(store)
                .environmentObject(client)
                .preferredColorScheme(.dark)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("对话")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Theme.text)

                Spacer()

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.textDim)
                        .frame(width: 36, height: 36)
                }

                Button {
                    let conversation = history.create(mode: store.settings.mode)
                    path.append(conversation.id)
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(
                            Circle().fill(LinearGradient(colors: [Theme.accent, Theme.accentSoft],
                                                         startPoint: .top, endPoint: .bottom))
                        )
                }
            }

            modeSwitch
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(Theme.background)
    }

    /// 新建对话用哪个后端，一键切
    private var modeSwitch: some View {
        HStack(spacing: 8) {
            ForEach(BackendMode.allCases) { item in
                Button {
                    switchMode(to: item)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: item == .dsh ? "desktopcomputer" : "cloud")
                            .font(.system(size: 10.5))
                        Text(item.label)
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(store.settings.mode == item ? Color.white : Theme.textDim)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(
                        Capsule().fill(store.settings.mode == item
                                       ? AnyShapeStyle(LinearGradient(colors: [Theme.accent, Theme.accentSoft],
                                                                      startPoint: .top, endPoint: .bottom))
                                       : AnyShapeStyle(Theme.card))
                    )
                    .overlay(
                        Capsule().stroke(Theme.stroke, lineWidth: store.settings.mode == item ? 0 : 1)
                    )
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
    }

    private func switchMode(to mode: BackendMode) {
        guard store.settings.mode != mode else { return }
        store.settings.mode = mode
        // 这个模式还没配好，直接拉到设置页
        if !store.settings.isValid {
            showSettings = true
        }
    }

    private var conversationList: some View {
        List {
                ForEach(history.conversations) { conversation in
                    Button {
                        path.append(conversation.id)
                    } label: {
                        row(conversation)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                }
                .onDelete { offsets in
                    history.delete(at: offsets)
                }
            }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
    }

    private func row(_ conversation: Conversation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(conversation.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)

                Spacer()

                Text(relativeTime(conversation.updatedAt))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.white.opacity(0.32))
            }

            Text(conversation.preview)
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.textDim)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            HStack(spacing: 6) {
                Image(systemName: conversation.mode == .dsh ? "desktopcomputer" : "cloud")
                    .font(.system(size: 9.5))
                Text(conversation.mode.label)
                    .font(.system(size: 10.5))
            }
            .foregroundStyle(Color.white.opacity(0.28))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Theme.stroke, lineWidth: 1)
                )
        )
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Theme.textDim)
            Text("还没有对话")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.textDim)
            Text("点右上角写一个")
                .font(.system(size: 13))
                .foregroundStyle(Color.white.opacity(0.3))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func relativeTime(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

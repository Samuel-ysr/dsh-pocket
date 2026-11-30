import Foundation

/// 落盘的一条消息
struct StoredMessage: Codable, Equatable {
    var role: String          // "user" / "assistant"
    var text: String
    var date: Date
    var image: Data? = nil    // 图片消息（JPEG 字节，Codable 会自动转 base64）
}

/// 一段对话（本地存档）
struct Conversation: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String = "新对话"
    var mode: BackendMode = .api
    var dshSessionId: String?      // DSH 模式：电脑上那个会话的 id，用来接着聊
    var messages: [StoredMessage] = []
    var updatedAt: Date = Date()

    var preview: String {
        messages.last(where: { $0.role == "assistant" })?.text
            ?? messages.last?.text
            ?? "还没有消息"
    }
}

/// 对话历史：一个 JSON 文件存在 App 的 Application Support 里
@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var conversations: [Conversation] = []

    private let fileURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("conversations.json")
        load()
    }

    func conversation(id: UUID) -> Conversation? {
        conversations.first { $0.id == id }
    }

    @discardableResult
    func create(mode: BackendMode) -> Conversation {
        let conversation = Conversation(mode: mode)
        conversations.insert(conversation, at: 0)
        save()
        return conversation
    }

    func upsert(_ conversation: Conversation) {
        var updated = conversation
        updated.updatedAt = Date()
        if updated.title == "新对话",
           let first = updated.messages.first(where: { $0.role == "user" })?.text,
           !first.isEmpty {
            updated.title = String(first.prefix(24))
        }
        if let index = conversations.firstIndex(where: { $0.id == updated.id }) {
            conversations[index] = updated
        } else {
            conversations.insert(updated, at: 0)
        }
        conversations.sort { $0.updatedAt > $1.updatedAt }
        save()
    }

    func delete(id: UUID) {
        conversations.removeAll { $0.id == id }
        save()
    }

    func delete(at offsets: IndexSet) {
        conversations.remove(atOffsets: offsets)
        save()
    }

    // MARK: - 存取

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([Conversation].self, from: data) {
            conversations = decoded.sorted { $0.updatedAt > $1.updatedAt }
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(conversations) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

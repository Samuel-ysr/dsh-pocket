import Foundation

/// 一条聊天消息（只保留渲染需要的部分）
struct ChatMessage: Identifiable, Equatable {
    enum Role: String {
        case user
        case assistant
        case system
    }

    let id: Int          // 用事件的 seq 做稳定 id
    let role: Role
    var text: String
}

/// 连接配置：服务器地址 + 令牌 + 工作目录
struct DshSettings: Codable, Equatable {
    var server: String = ""
    var token: String = ""
    var cwd: String = "D:\\dsh\\workspace"

    static let storageKey = "dsh.settings.v1"

    /// 允许用户直接粘贴带 token 的完整链接：http://127.0.0.1:53629/?token=abc
    static func parse(_ rawInput: String, token rawToken: String) -> (server: String, token: String)? {
        var server = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !server.isEmpty else { return nil }
        if !server.lowercased().hasPrefix("http") {
            server = "http://" + server
        }
        var token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)

        if let comps = URLComponents(string: server) {
            if token.isEmpty,
               let value = comps.queryItems?.first(where: { $0.name == "token" })?.value {
                token = value
            }
            var cleaned = comps
            cleaned.query = nil
            cleaned.fragment = nil
            if let rebuilt = cleaned.url?.absoluteString {
                server = rebuilt
            }
        }

        while server.hasSuffix("/") { server.removeLast() }
        return (server, token)
    }

    var isValid: Bool {
        !server.isEmpty && !token.isEmpty
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    @Published var settings: DshSettings {
        didSet { save() }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: DshSettings.storageKey),
           let decoded = try? JSONDecoder().decode(DshSettings.self, from: data) {
            settings = decoded
        } else {
            settings = DshSettings()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: DshSettings.storageKey)
    }
}

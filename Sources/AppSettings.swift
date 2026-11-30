import Foundation

/// 一条聊天消息（只保留渲染需要的部分）
struct ChatMessage: Identifiable, Equatable {
    enum Role: String {
        case user
        case assistant
        case system
    }

    let id: Int          // DSH 模式用事件 seq；API 模式用本地递增序号
    let role: Role
    var text: String
    var image: Data? = nil   // 用户随消息发出去的图片（JPEG 字节）
}

/// 两种后端：遥控电脑上的 DSH，或者直连模型 API（OpenAI 兼容协议）
enum BackendMode: String, Codable, CaseIterable, Identifiable {
    case dsh
    case api

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dsh: return "电脑上的 DSH"
        case .api: return "直连模型 API"
        }
    }

    var hint: String {
        switch self {
        case .dsh:
            return "手机上遥控这台电脑干活：能读文件、跑命令、有记忆。需要电脑开机并运行 DSH。"
        case .api:
            return "不依赖电脑，填模型 API key 就能聊。只是纯对话，不能碰你电脑上的东西。"
        }
    }
}

/// 账户余额（DeepSeek /user/balance 的返回）
struct BalanceInfo: Equatable {
    var available: Bool
    var currency: String
    var total: String
    var granted: String
    var toppedUp: String

    var symbol: String {
        switch currency.uppercased() {
        case "CNY", "RMB": return "¥"
        case "USD": return "$"
        default: return currency + " "
        }
    }
}

/// 连接配置
struct DshSettings: Codable, Equatable {
    var mode: BackendMode = .dsh

    // DSH 模式
    var server: String = ""
    var token: String = ""
    var cwd: String = "D:\\dsh\\workspace"

    // API 模式（OpenAI 兼容）
    var apiBase: String = "https://api.deepseek.com"
    var apiKey: String = ""
    var model: String = "deepseek-flash"

    static let storageKey = "dsh.settings.v2"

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
        switch mode {
        case .dsh:
            return !server.isEmpty && !token.isEmpty
        case .api:
            return !apiKey.isEmpty && !apiBase.isEmpty && !model.isEmpty
        }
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

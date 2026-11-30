import Foundation

enum ChatError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

/// 拦截重定向：换取 DSH Cookie 的那次请求不能跟随 302，否则拿不到 Set-Cookie。
final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// 聊天客户端：两种后端共用一套对外接口
/// - `.dsh`：令牌换 Cookie → 建会话 → session/prompt 发消息 → remote.mux 订阅事件流
/// - `.api`：直接打 OpenAI 兼容的 /chat/completions
@MainActor
final class ChatClient: ObservableObject {
    enum ConnectionState: Equatable {
        case idle
        case connecting
        case ready
        case failed(String)

        var label: String {
            switch self {
            case .idle: return "未连接"
            case .connecting: return "连接中…"
            case .ready: return "已连接"
            case .failed(let reason): return reason
            }
        }

        var isReady: Bool {
            if case .ready = self { return true }
            return false
        }
    }

    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var state: ConnectionState = .idle
    @Published private(set) var isBusy = false
    /// DSH 模式：当前电脑上的会话 id（建好或复用后写入，供本地存档记住）
    @Published private(set) var activeSessionId: String?
    /// 单次请求的错误（不影响连接状态，展示后清掉）
    @Published var lastError: String?

    private var mode: BackendMode = .dsh

    // DSH 模式
    private var server: URL?
    private var token: String = ""
    private var cookie: String = ""
    private var cwd: String = ""
    private var sessionId: String?
    private var socket: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var followStreamId: String?

    // API 模式
    private var apiBase: String = ""
    private var apiKey: String = ""
    private var model: String = "deepseek-flash"
    private var nextLocalId = 0

    private let http: URLSession

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 120
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        http = URLSession(configuration: config, delegate: NoRedirectDelegate(), delegateQueue: nil)
    }

    // MARK: - 对外接口

    /// 打开一段历史对话：把存档的消息放回来，并连上对应的后端
    func open(_ conversation: Conversation, settings: DshSettings) async {
        mode = conversation.mode
        lastError = nil
        messages = conversation.messages.enumerated().map { index, stored in
            ChatMessage(id: index,
                        role: stored.role == "user" ? .user : .assistant,
                        text: stored.text,
                        image: stored.image)
        }
        nextLocalId = conversation.messages.count
        activeSessionId = nil

        switch conversation.mode {
        case .api:
            apiBase = settings.apiBase
            apiKey = settings.apiKey
            model = settings.model
            state = settings.isValid ? .ready : .failed("请先在设置里填 API 地址和 key")
        case .dsh:
            await connectDSH(settings: settings, existingSessionId: conversation.dshSessionId)
        }
    }

    func connect(settings: DshSettings) async {
        mode = settings.mode
        messages = []
        lastError = nil
        nextLocalId = 0
        activeSessionId = nil

        switch settings.mode {
        case .dsh:
            await connectDSH(settings: settings)
        case .api:
            apiBase = settings.apiBase
            apiKey = settings.apiKey
            model = settings.model
            guard settings.isValid else {
                state = .failed("请先填 API 地址、key 和模型名")
                return
            }
            state = .ready
        }
    }

    func testConnection(settings: DshSettings) async -> Result<String, Error> {
        switch settings.mode {
        case .dsh:
            return await testDSH(settings: settings)
        case .api:
            return await testAPI(settings: settings)
        }
    }

    func send(_ text: String, image: Data? = nil) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || image != nil else { return }
        guard state.isReady else {
            lastError = "还没连上，先去设置页检查配置"
            return
        }

        switch mode {
        case .dsh:
            await sendViaDSH(trimmed, image: image)
        case .api:
            await sendViaAPI(trimmed, image: image)
        }
    }

    func startNewChat() async {
        lastError = nil
        messages = []
        isBusy = false
        nextLocalId = 0

        guard mode == .dsh else { return }
        guard state.isReady else { return }
        socket?.cancel(with: .goingAway, reason: nil)
        receiveTask?.cancel()
        do {
            let created = try await createSession()
            sessionId = created
            activeSessionId = created
            try await openEventStream()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func disconnect() async {
        receiveTask?.cancel()
        receiveTask = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        followStreamId = nil
        sessionId = nil
        activeSessionId = nil
        isBusy = false
        if case .ready = state { state = .idle }
    }

    // MARK: - DSH 模式

    private func connectDSH(settings: DshSettings, existingSessionId: String? = nil) async {
        guard let parsed = DshSettings.parse(settings.server, token: settings.token),
              let url = URL(string: parsed.server) else {
            state = .failed("请先在设置里填写服务器地址和令牌")
            return
        }

        await disconnect()
        server = url
        token = parsed.token
        cwd = settings.cwd
        state = .connecting

        do {
            cookie = try await exchangeToken(for: url, token: parsed.token)
            if let existingSessionId, !existingSessionId.isEmpty {
                sessionId = existingSessionId
                activeSessionId = existingSessionId
            } else {
                let created = try await createSession()
                sessionId = created
                activeSessionId = created
            }
            state = .ready
            try await openEventStream()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func testDSH(settings: DshSettings) async -> Result<String, Error> {
        guard let parsed = DshSettings.parse(settings.server, token: settings.token),
              let url = URL(string: parsed.server) else {
            return .failure(ChatError.message("地址或令牌为空"))
        }
        do {
            let testCookie = try await exchangeToken(for: url, token: parsed.token)
            let saved = cookie
            cookie = testCookie
            defer { cookie = saved }
            let value = try await rpc("session/list", args: ["_request": [:]])
            let items = value["items"] as? [[String: Any]] ?? []
            return .success("连接成功，电脑上共有 \(items.count) 个会话")
        } catch {
            return .failure(error)
        }
    }

    private func sendViaDSH(_ text: String, image: Data? = nil) async {
        guard let sessionId else {
            lastError = "会话还没建好，重连一次试试"
            return
        }

        let provisional = ChatMessage(id: Int.max - messages.count, role: .user, text: text, image: image)
        messages.append(provisional)
        isBusy = true

        do {
            var content: [[String: Any]] = []
            if !text.isEmpty { content.append(["type": "text", "text": text]) }
            if let image {
                content.append([
                    "type": "image",
                    "mediaType": "image/jpeg",
                    "data": image.base64EncodedString(),
                    "name": "photo.jpg"
                ])
            }
            _ = try await rpc("session/prompt", args: [
                "request": [
                    "sessionId": sessionId,
                    "mode": "queue",
                    "content": content,
                    "requestId": UUID().uuidString
                ]
            ])
        } catch {
            isBusy = false
            messages.removeAll { $0.id == provisional.id }
            lastError = error.localizedDescription
        }
    }

    private func exchangeToken(for base: URL, token: String) async throws -> String {
        if token.hasPrefix("dsh-auth-") { return token }

        guard var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw ChatError.message("服务器地址解析失败")
        }
        comps.queryItems = [URLQueryItem(name: "token", value: token)]
        guard let url = comps.url else { throw ChatError.message("令牌无效") }

        let (_, response) = try await http.data(for: URLRequest(url: url))
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ChatError.message("服务器没有响应")
        }
        if let fields = httpResponse.allHeaderFields as? [String: String],
           let raw = fields["Set-Cookie"] {
            let value = raw.split(separator: ";").first.map(String.init) ?? raw
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if httpResponse.statusCode == 401 {
            throw ChatError.message("令牌被拒绝（DSH 重启后旧令牌失效，重新复制一次带 token 的链接）")
        }
        throw ChatError.message("没有拿到会话凭据（HTTP \(httpResponse.statusCode)）")
    }

    private func rpc(_ endpoint: String, args: [String: Any]) async throws -> [String: Any] {
        guard let server else { throw ChatError.message("没有设置服务器") }
        guard let url = URL(string: server.absoluteString + "/api/" + endpoint) else {
            throw ChatError.message("接口地址拼装失败")
        }

        let body: [String: Any] = [
            "type": "client-request",
            "rpcId": UUID().uuidString,
            "method": endpoint,
            "payload": ["args": args]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(cookie, forHTTPHeaderField: "Cookie")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await http.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let hint = String(data: data, encoding: .utf8)?.prefix(120) ?? ""
            throw ChatError.message("HTTP \(status)：\(hint)")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = json["result"] as? [String: Any] else {
            throw ChatError.message("返回格式不对")
        }
        if let ok = result["ok"] as? Bool, ok == false {
            let error = result["error"] as? [String: Any]
            throw ChatError.message(error?["message"] as? String ?? "服务端拒绝了请求")
        }
        return result["value"] as? [String: Any] ?? [:]
    }

    private func createSession() async throws -> String {
        let value = try await rpc("session/create", args: [
            "request": ["cwd": cwd]
        ])
        guard let id = value["sessionId"] as? String else {
            throw ChatError.message("新建会话失败")
        }
        return id
    }

    private func openEventStream() async throws {
        guard let server, let sessionId else { throw ChatError.message("会话未就绪") }

        var comps = URLComponents(url: server, resolvingAgainstBaseURL: false)
        comps?.scheme = server.scheme == "https" ? "wss" : "ws"
        comps?.path = "/api/remote.mux"
        comps?.query = nil
        guard let wsURL = comps?.url else { throw ChatError.message("事件流地址无效") }

        var request = URLRequest(url: wsURL)
        request.setValue(cookie, forHTTPHeaderField: "Cookie")

        let task = http.webSocketTask(with: request)
        socket = task
        task.resume()

        let streamId = UUID().uuidString
        followStreamId = streamId
        let open: [String: Any] = [
            "type": "open",
            "streamId": streamId,
            "endpoint": "session/follow",
            "payload": ["args": ["request": [
                "address": ["kind": "session", "sessionId": sessionId],
                "maxMessages": 100
            ]]]
        ]
        try await task.send(.string(try jsonString(open)))

        receiveTask = Task { [weak self] in
            await self?.receiveLoop()
        }
    }

    private func receiveLoop() async {
        while !Task.isCancelled {
            guard let socket else { return }
            do {
                let frame = try await socket.receive()
                switch frame {
                case .string(let text):
                    handleFrame(text)
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) { handleFrame(text) }
                @unknown default:
                    break
                }
            } catch {
                if Task.isCancelled { return }
                if state.isReady {
                    state = .failed("连接断开：\(error.localizedDescription)")
                }
                return
            }
        }
    }

    private func handleFrame(_ text: String) {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let streamId = json["streamId"] as? String,
              streamId == followStreamId,
              let type = json["type"] as? String else { return }

        switch type {
        case "item":
            guard let value = json["value"] as? [String: Any],
                  let valueType = value["type"] as? String else { return }
            if valueType == "snapshot" {
                let records = value["records"] as? [[String: Any]] ?? []
                for record in records {
                    if let event = record["event"] as? [String: Any] {
                        ingest(event)
                    }
                }
            } else if valueType == "event", let event = value["event"] as? [String: Any] {
                ingest(event)
            }
        case "end":
            if state.isReady { state = .failed("事件流已结束，请重新连接") }
        case "error":
            let error = json["error"] as? [String: Any]
            state = .failed(error?["message"] as? String ?? "事件流出错")
        default:
            break
        }
    }

    private func ingest(_ event: [String: Any]) {
        guard let type = event["type"] as? String,
              let seq = event["seq"] as? Int,
              let data = event["data"] as? [String: Any] else { return }

        switch type {
        case "user/message":
            let blocks = data["content"] as? [[String: Any]] ?? []
            let text = textOf(blocks)
            guard !text.isEmpty, !text.hasPrefix("<") else { return }
            upsert(ChatMessage(id: seq, role: .user, text: text))

        case "assistant/message":
            let message = data["message"] as? [String: Any]
            let blocks = message?["content"] as? [[String: Any]] ?? []
            let text = textOf(blocks)
            guard !text.isEmpty else { return }
            upsert(ChatMessage(id: seq, role: .assistant, text: text))

        case "turn/start":
            isBusy = true

        case "turn/end":
            isBusy = false
            messages.removeAll { $0.id > Int.max - 1000 }

        default:
            break
        }
    }

    private func textOf(_ blocks: [[String: Any]]) -> String {
        blocks.compactMap { block -> String? in
            guard (block["type"] as? String) == "text" else { return nil }
            return block["text"] as? String
        }
        .joined()
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func upsert(_ message: ChatMessage) {
        if let index = messages.firstIndex(where: { $0.id == message.id }) {
            messages[index] = message
        } else {
            messages.append(message)
            messages.sort { $0.id < $1.id }
        }
    }

    private func jsonString(_ object: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object)
        guard let text = String(data: data, encoding: .utf8) else {
            throw ChatError.message("编码失败")
        }
        return text
    }

    // MARK: - API 模式（OpenAI 兼容）

    private func completionURL(_ base: String) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if !trimmed.lowercased().hasSuffix("/chat/completions") {
            trimmed += "/chat/completions"
        }
        return URL(string: trimmed)
    }

    private func apiRequest(settings: DshSettings, messages payload: [[String: Any]]) async throws -> Data {
        guard let url = completionURL(settings.apiBase) else {
            throw ChatError.message("API 地址格式不对")
        }
        let body: [String: Any] = [
            "model": settings.model,
            "stream": false,
            "messages": payload
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(settings.apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await http.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let error = json["error"] as? [String: Any],
               let message = error["message"] as? String {
                throw ChatError.message("HTTP \(status)：\(message)")
            }
            let hint = String(data: data, encoding: .utf8)?.prefix(120) ?? ""
            throw ChatError.message("HTTP \(status)：\(hint)")
        }
        return data
    }

    /// 把历史裁到「最近 N 条 + 总字数预算」以内，避免长对话把 token 烧光
    private func payloadHistory(maxMessages: Int = 16, maxChars: Int = 12_000) -> [[String: Any]] {
        var picked: [[String: Any]] = []
        var chars = 0
        for message in messages.reversed() {
            if message.role == .assistant && message.text.isEmpty { continue }
            guard picked.count < maxMessages else { break }
            let cost = message.text.count
            if !picked.isEmpty && chars + cost > maxChars { break }
            var content: Any = message.text
            if let image = message.image {
                var parts: [[String: Any]] = []
                if !message.text.isEmpty { parts.append(["type": "text", "text": message.text]) }
                parts.append([
                    "type": "image_url",
                    "image_url": ["url": "data:image/jpeg;base64,\(image.base64EncodedString())"]
                ])
                content = parts
            }
            picked.insert([
                "role": message.role == .user ? "user" : "assistant",
                "content": content
            ], at: 0)
            chars += cost
        }
        return picked
    }

    private func sendViaAPI(_ text: String, image: Data? = nil) async {
        var settings = DshSettings()
        settings.mode = .api
        settings.apiBase = apiBase
        settings.apiKey = apiKey
        settings.model = model

        let userMessage = ChatMessage(id: nextLocalId, role: .user, text: text, image: image)
        nextLocalId += 1
        messages.append(userMessage)

        let history = payloadHistory()
        isBusy = true
        defer { isBusy = false }

        // 占位的 assistant 气泡，流式内容一边到一边填
        let replyId = nextLocalId
        nextLocalId += 1
        messages.append(ChatMessage(id: replyId, role: .assistant, text: ""))

        do {
            try await streamCompletion(settings: settings, history: history, replyId: replyId)
            if let index = messages.firstIndex(where: { $0.id == replyId }),
               messages[index].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                messages.remove(at: index)
                throw ChatError.message("模型没有返回内容")
            }
        } catch {
            if let index = messages.firstIndex(where: { $0.id == replyId }),
               messages[index].text.isEmpty {
                messages.remove(at: index)
            }
            lastError = error.localizedDescription
        }
    }

    /// SSE 流式请求：逐行读 `data: {...}`，把 delta 追加到指定的气泡
    private func streamCompletion(settings: DshSettings,
                                  history: [[String: Any]],
                                  replyId: Int) async throws {
        guard let url = completionURL(settings.apiBase) else {
            throw ChatError.message("API 地址格式不对")
        }
        let body: [String: Any] = [
            "model": settings.model,
            "stream": true,
            "messages": history
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(settings.apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await http.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            var collected = Data()
            for try await byte in bytes {
                collected.append(byte)
                if collected.count > 4096 { break }
            }
            if let json = try? JSONSerialization.jsonObject(with: collected) as? [String: Any],
               let error = json["error"] as? [String: Any],
               let message = error["message"] as? String {
                throw ChatError.message("HTTP \(status)：\(message)")
            }
            let hint = String(data: collected, encoding: .utf8)?.prefix(120) ?? ""
            throw ChatError.message("HTTP \(status)：\(hint)")
        }

        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let data = payload.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }

            if let error = json["error"] as? [String: Any],
               let message = error["message"] as? String {
                throw ChatError.message(message)
            }
            guard let choices = json["choices"] as? [[String: Any]],
                  let delta = choices.first?["delta"] as? [String: Any],
                  let piece = delta["content"] as? String,
                  !piece.isEmpty else { continue }

            if let index = messages.firstIndex(where: { $0.id == replyId }) {
                messages[index].text += piece
            }
        }
    }

    /// 账户余额（DeepSeek 的 /user/balance；其他服务商多半没有这个接口）
    func fetchBalance(settings: DshSettings) async -> Result<BalanceInfo, Error> {
        guard !settings.apiKey.isEmpty else {
            return .failure(ChatError.message("先填 API key"))
        }
        guard let url = balanceURL(settings.apiBase) else {
            return .failure(ChatError.message("API 地址格式不对"))
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(settings.apiKey)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await http.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(status) else {
                if status == 404 {
                    throw ChatError.message("该服务商没有余额查询接口")
                }
                throw ChatError.message("查询失败（HTTP \(status)）")
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let infos = json["balance_infos"] as? [[String: Any]],
                  let first = infos.first else {
                throw ChatError.message("余额返回格式不对")
            }
            return .success(BalanceInfo(
                available: json["is_available"] as? Bool ?? false,
                currency: first["currency"] as? String ?? "",
                total: first["total_balance"] as? String ?? "0",
                granted: first["granted_balance"] as? String ?? "0",
                toppedUp: first["topped_up_balance"] as? String ?? "0"
            ))
        } catch {
            return .failure(error)
        }
    }

    private func balanceURL(_ base: String) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        for suffix in ["/chat/completions", "/chat", "/v1"] where trimmed.hasSuffix(suffix) {
            trimmed.removeLast(suffix.count)
        }
        return URL(string: trimmed + "/user/balance")
    }

    private func testAPI(settings: DshSettings) async -> Result<String, Error> {
        guard !settings.apiKey.isEmpty else {
            return .failure(ChatError.message("API key 为空"))
        }
        do {
            let payload: [[String: Any]] = [["role": "user", "content": "ping"]]
            let data = try await apiRequest(settings: settings, messages: payload)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = json["choices"] as? [[String: Any]],
                  choices.first?["message"] is [String: Any] else {
                return .failure(ChatError.message("接口能通，但返回格式不对"))
            }
            let model = json["model"] as? String ?? settings.model
            return .success("连接成功，模型 \(model) 已响应")
        } catch {
            return .failure(error)
        }
    }
}

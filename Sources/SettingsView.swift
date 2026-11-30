import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: SettingsStore
    @EnvironmentObject private var client: ChatClient
    @Environment(\.dismiss) private var dismiss

    @State private var mode: BackendMode = .dsh
    @State private var server = ""
    @State private var token = ""
    @State private var cwd = ""
    @State private var apiBase = ""
    @State private var apiKey = ""
    @State private var model = ""
    @State private var testing = false
    @State private var testResult: String?
    @State private var testOK = false
    @State private var balance: BalanceInfo?
    @State private var balanceMessage: String?
    @State private var balanceLoading = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        modePicker

                        if mode == .dsh {
                            field(title: "服务器地址",
                                  hint: "电脑上 DSH 的地址，例如 http://192.168.1.20:53629（装了 Tailscale 就用它的 100.x 地址）",
                                  text: $server,
                                  placeholder: "http://127.0.0.1:53629")

                            field(title: "令牌",
                                  hint: "从 DSH 启动链接里复制 ?token= 后面那串；也可以把整条链接粘到上面，这里留空",
                                  text: $token,
                                  placeholder: "粘贴 token",
                                  secure: true)

                            field(title: "工作目录",
                                  hint: "新会话默认在哪个目录里干活",
                                  text: $cwd,
                                  placeholder: "D:\\dsh\\workspace")
                        } else {
                            field(title: "API 地址",
                                  hint: "OpenAI 兼容接口。DeepSeek 用 https://api.deepseek.com，OpenAI 用 https://api.openai.com/v1",
                                  text: $apiBase,
                                  placeholder: "https://api.deepseek.com")

                            field(title: "API Key",
                                  hint: "只保存在这台手机上，用来直接请求模型接口",
                                  text: $apiKey,
                                  placeholder: "sk-…",
                                  secure: true)

                            field(title: "模型",
                                  hint: "DeepSeek 的两种写法：\n• deepseek-flash —— V4.1 Flash，便宜、快，支持看图（旧名 deepseek-v4-flash 也能用）\n• deepseek-v4-pro —— V4 Pro，纯文本、贵一些\nOpenAI 填 gpt-4o-mini 这类。",
                                  text: $model,
                                  placeholder: "deepseek-flash")

                            HStack(spacing: 8) {
                                modelChip("deepseek-flash")
                                modelChip("deepseek-v4-pro")
                                Spacer()
                            }

                            balanceCard
                        }

                        if let testResult {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: testOK ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                    .font(.system(size: 13))
                                Text(testResult)
                                    .font(.system(size: 13))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .foregroundStyle(testOK ? Color(red: 0.35, green: 0.86, blue: 0.55) : Theme.danger)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Theme.card)
                            )
                        }

                        VStack(spacing: 10) {
                            Button {
                                Task { await save(connect: true) }
                            } label: {
                                Text("保存并连接")
                            }
                            .buttonStyle(PrimaryButtonStyle())

                            Button {
                                Task { await runTest() }
                            } label: {
                                HStack(spacing: 6) {
                                    if testing { ProgressView().controlSize(.small) }
                                    Text(testing ? "测试中…" : "测试连接")
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle(filled: false))
                            .disabled(testing)
                        }
                        .padding(.top, 4)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("小提示")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.textDim)
                            Text(mode == .dsh
                                 ? "• DSH 重启后令牌会变，连不上时重新复制一次链接\n• 手机和电脑不在同一网络时，用 Tailscale 组网，别把 DSH 直接暴露到公网"
                                 : "• API 模式和电脑无关，但也就不能读文件、跑命令\n• key 泄漏要立刻去服务商后台作废")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.white.opacity(0.38))
                                .lineSpacing(4)
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .onAppear(perform: load)
        .task {
            if mode == .api, !apiKey.isEmpty {
                await loadBalance()
            }
        }
    }

    private var modePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("连接方式", selection: $mode) {
                ForEach(BackendMode.allCases) { item in
                    Text(item.label).tag(item)
                }
            }
            .pickerStyle(.segmented)

            Text(mode.hint)
                .font(.system(size: 12))
                .foregroundStyle(Color.white.opacity(0.38))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func field(title: String,
                       hint: String,
                       text: Binding<String>,
                       placeholder: String,
                       secure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)

            Group {
                if secure {
                    SecureField(placeholder, text: text)
                } else {
                    TextField(placeholder, text: text)
                }
            }
            .font(.system(size: 15))
            .foregroundStyle(Theme.text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Theme.stroke, lineWidth: 1)
                    )
            )

            Text(hint)
                .font(.system(size: 11.5))
                .foregroundStyle(Color.white.opacity(0.35))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func load() {
        let settings = store.settings
        mode = settings.mode
        server = settings.server
        token = settings.token
        cwd = settings.cwd
        apiBase = settings.apiBase
        apiKey = settings.apiKey
        model = settings.model
    }

    // MARK: - 模型快捷键与余额

    private func modelChip(_ name: String) -> some View {
        Button {
            model = name
        } label: {
            Text(name)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(model == name ? Color.white : Theme.textDim)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(model == name
                                   ? AnyShapeStyle(LinearGradient(colors: [Theme.accent, Theme.accentSoft],
                                                                  startPoint: .top, endPoint: .bottom))
                                   : AnyShapeStyle(Theme.card))
                )
                .overlay(
                    Capsule().stroke(Theme.stroke, lineWidth: model == name ? 0 : 1)
                )
        }
        .buttonStyle(.plain)
    }

    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("账户余额")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.text)

                Spacer()

                Button {
                    Task { await loadBalance() }
                } label: {
                    if balanceLoading {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("刷新")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }
                }
                .disabled(balanceLoading)
            }

            if let balance {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(balance.symbol)\(balance.total)")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    if !balance.available {
                        Text("余额不足")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.danger)
                    }
                }
                Text("赠送 \(balance.symbol)\(balance.granted) · 充值 \(balance.symbol)\(balance.toppedUp)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.white.opacity(0.35))
            } else if let balanceMessage {
                Text(balanceMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("点刷新查询（这是 DeepSeek 的接口，别的服务商可能没有）")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.32))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Theme.stroke, lineWidth: 1)
                )
        )
    }

    private func loadBalance() async {
        balanceLoading = true
        balanceMessage = nil
        let settings = collect()
        let result = await client.fetchBalance(settings: settings)
        switch result {
        case .success(let info):
            balance = info
        case .failure(let error):
            balance = nil
            balanceMessage = error.localizedDescription
        }
        balanceLoading = false
    }

    private func collect() -> DshSettings {
        var settings = store.settings
        settings.mode = mode
        settings.server = server
        settings.token = token
        settings.cwd = cwd
        settings.apiBase = apiBase
        settings.apiKey = apiKey
        settings.model = model
        return settings
    }

    private func runTest() async {
        testing = true
        testResult = nil
        var settings = collect()
        if mode == .dsh, let parsed = DshSettings.parse(settings.server, token: settings.token) {
            settings.server = parsed.server
            settings.token = parsed.token
            server = parsed.server
            token = parsed.token
        }
        let result = await client.testConnection(settings: settings)
        switch result {
        case .success(let message):
            testOK = true
            testResult = message
            if mode == .api {
                await loadBalance()
            }
        case .failure(let error):
            testOK = false
            testResult = error.localizedDescription
        }
        testing = false
    }

    private func save(connect: Bool) async {
        var settings = collect()
        if mode == .dsh, let parsed = DshSettings.parse(settings.server, token: settings.token) {
            settings.server = parsed.server
            settings.token = parsed.token
            server = parsed.server
            token = parsed.token
        }
        store.settings = settings
        guard connect else { return }
        await client.connect(settings: settings)
        if client.state.isReady { dismiss() }
    }
}

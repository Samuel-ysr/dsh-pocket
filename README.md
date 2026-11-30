# 口袋 DSH（DshPocket）

一个跑在 iPhone 上的极简客户端：可以用来遥控你自己电脑上的 DSH，也可以直接填模型 API key 聊天（不依赖电脑）。

界面就三屏：**对话列表**、**聊天**、**设置**。没有账号、没有云端。对话会存到手机本地（`Application Support/conversations.json`），可以随时点回去接着聊。

## 两种模式

| 模式 | 填什么 | 能干什么 |
| --- | --- | --- |
| **电脑上的 DSH** | DSH 地址 + 令牌 | 等于遥控本机上的 agent：读文件、跑命令、有记忆 |
| **直连模型 API** | API 地址 + key + 模型名 | 纯对话，不需要电脑开机；OpenAI 兼容协议（DeepSeek / OpenAI 都能用） |

设置页顶部切换，两套配置各自记住。

## 它是怎么连上的

DSH 的 Web 界面有一套私有 HTTP/WS 协议，这个 App 直接讲这套协议：

1. **换 Cookie**：`GET /?token=<token>` → 服务端回 `Set-Cookie`（DSH 的启动令牌只能用一次、且放在查询串里）
2. **建会话**：`POST /api/session/create`，拿到 `sessionId`
3. **发消息**：`POST /api/session/prompt`（`mode: queue` + 文本内容块 + `requestId`）
4. **收回复**：`WS /api/remote.mux`，发 `open` 帧订阅 `session/follow`，接 `snapshot` 和 `event` 帧
5. **渲染**：`user/message` 与 `assistant/message` 里取 `text` 内容块

协议细节可以在 `tools/` 里那几个探测脚本看到，它们就是照着上面五步写的 Node 版本。

## 自己编译

需要 macOS + Xcode，或者直接用 GitHub Actions（仓库自带 workflow）：

```bash
brew install xcodegen
xcodegen generate
open DshPocket.xcodeproj
```

CI 里跑的是无签名构建，产出一个 `DshPocket-unsigned.ipa`，在 Actions 页面的 Artifacts 里下载，然后用 Sideloadly 之类自签安装（免费 Apple ID 签的有效期 7 天）。

## 用法

1. 电脑上启动 DSH，记下它给的地址，形如 `http://127.0.0.1:53629/?token=xxxx`
2. 手机上打开 App → 设置 → 把**整条链接**粘进「服务器地址」，令牌留空也会自动拆出来
3. 点「测试连接」，通了就「保存并连接」
4. 回聊天页，直接发消息

手机和电脑不在同一网络时，建议用 Tailscale 组网，用 `100.x` 的内网地址连——**不要把 DSH 直接暴露到公网**。

## 限制（第一版）

- 令牌存在 `UserDefaults`，还没搬进 Keychain
- 只渲染文本，图片、工具调用、审批这类还没做
- DSH 重启后启动令牌会变，要在 App 里重新粘一次链接（换 Cookie 里的长期签名密钥是后续计划）
- 没有多会话列表，只有「当前这轮对话」

## 免责声明

这是个人学习项目，DSH 的私有协议随时可能变，升级后可能对不上。

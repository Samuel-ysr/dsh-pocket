# 口袋 DSH（DshPocket）

一个极简聊天客户端，**iOS 和 Android 都有**，两种用法：

- **连你自己电脑上的 DSH**：手机发一句，电脑上的 agent 干活——读文件、跑命令、有记忆，等于遥控本鲸。
- **直连模型 API**：填个 API key 就能聊，不用电脑开机，支持流式逐字输出（OpenAI 兼容协议，DeepSeek / OpenAI 都行）。
- **能发图片**：从相册选图，自动压到长边 1280 / JPEG 75% 再发；DSH 模式电脑上的 agent 能直接看图，API 模式走多模态模型。

界面只有三屏：**对话列表**、**聊天**、**设置**。没有账号、没有云端，数据都在本机。聊天支持**发图片**（从相册选，自动压到长边 1280、JPEG 75 再发）。

| 模式 | 填什么 | 能干什么 | 依赖 |
| --- | --- | --- | --- |
| 电脑上的 DSH | DSH 地址 + 令牌 | 遥控电脑：读写文件、执行命令、带长期记忆 | 电脑开机并运行 DSH |
| 直连模型 API | API 地址 + key + 模型名 | 纯聊天，流式输出，本地存档历史 | 只要网络 |

---

## 一、安装

### iOS（ipa）

### 1. 拿到 ipa

三种办法，选一个：

**A. 直接用 GitHub Actions 编好的（推荐，不用 Mac）**

1. 打开仓库的 [Actions 页面](../../actions/workflows/build-ipa.yml)
2. 点最近一次绿色的 `build-ipa`
3. 页面底部 **Artifacts** 下载 `DshPocket-unsigned-ipa`，解压得到 `DshPocket-unsigned.ipa`

**B. 自己用 Mac 编**

```bash
brew install xcodegen
git clone https://github.com/Samuel-ysr/dsh-pocket.git
cd dsh-pocket
xcodegen generate
open DshPocket.xcodeproj   # 选真机，填自己的开发者账号，Run
```

**C. 从 Release 页下载**（如果维护者打过包）

### 2. 签名并装到手机

ipa 是**未签名**的，iOS 直接装会拒。挑一种签名方式：

#### 用 Sideloadly（Windows / macOS 都能用）

1. 电脑装 **iTunes**（或微软商店的「Apple Devices」），它会带上手机驱动
2. 下载 [Sideloadly](https://sideloadly.io/)
3. iPhone 用数据线连电脑，手机上点「信任此电脑」
4. Sideloadly 里拖入 `DshPocket-unsigned.ipa`，`Apple ID` 填自己的，点 **Start**
5. 手机：设置 → 通用 → VPN与设备管理 → 找到你的 Apple ID → **信任**
6. 回桌面打开 App

#### 用爱思助手（国内更省事）

1. 手机连电脑，打开爱思助手
2. 工具箱 → **IPA 签名** → 添加 ipa → 填 Apple ID → 签名
3. 签完直接「安装到设备」

#### 用付费开发者账号

99 美元/年，签一次管一年，还能给别人装（需登记设备 UDID）。适合长期用。

### 3. 免费签名要知道的事

- **7 天过期**：到期 App 点不开，重新签一次就行（流程同上，五分钟）
- 同时最多装 3 个自签 App
- 「不受信任的开发者」提示是正常的，信任一次就好

### Android（apk）

**1. 拿到 APK**

- Release 页面下载 `DshPocket-v0.5.0.apk`
- 或者仓库 Actions → `build-apk` → 底部 Artifacts 下载

**2. 安装**

1. 手机设置 → 应用 → 特殊权限 → **安装未知应用** → 允许你用来打开 APK 的应用（浏览器 / 文件管理器）
2. 点 APK 安装，首次可能提示「未经 Play 保护检查」，选**仍然安装**
3. 桌面出现蓝毛鲸鱼图标

APK 已经用 debug 密钥签过名（v2 签名块），**能直接装、能覆盖升级**，也可以用 `adb install` 装：

```bash
adb install DshPocket-v0.5.0.apk
```

> debug 签名只适合自己用。要上架 Google Play 得自己生成正式 keystore 并配置 `signingConfigs`。

**3. 自己构建**

```bash
cd android
gradle assembleRelease
# 产物：app/build/outputs/apk/release/app-release.apk
```

需要 JDK 17 + Android SDK（compileSdk 34）。没本地环境的话，直接推代码让 GitHub Actions 编，ubuntu runner 上不用额外配。

**4. 两端的差别**

功能完全一致：两种模式、SSE 流式、本地对话历史、余额查询、应用图标。

| | iOS | Android |
| --- | --- | --- |
| 拿到方式 | 自己签名（Sideloadly / 爱思） | 直接装 APK |
| 有效期 | 免费账号 7 天 | 无限（除非卸载） |
| 构建机 | macOS（CI 用 macos-latest） | Linux/Windows 都行（CI 用 ubuntu-latest） |
| 体积 | 2.1 MB | 12 MB（Compose 运行时大） |

---

## 二、使用

### 首次配置

打开 App 是引导页 →「开始配置」→ 设置页顶部选模式。

#### 模式一：电脑上的 DSH

> ⚠️ **先看清楚这一点，不然填什么都连不上。**
>
> DSH 的 HTTP 服务默认只监听 `127.0.0.1`（只接受本机请求）。手机就算和电脑在同一个 WiFi、IP 完全对，也进不来。中间得做一次转发，手机才摸得到那个端口。

### 让手机连上电脑：Tailscale + 反向代理

不管手机和电脑是不是同一个 WiFi，这套流程都能用。Tailscale 把两边组成一个虚拟局域网，流量走公网但端到端加密，不需要公网 IP、也不用动路由器。

> ⚠️ **常见的坑**：`netsh interface portproxy` 那种「端口转发」**不行**。
> DSH 会校验 HTTP 的 `Host` 头必须是 loopback，手机把请求转到 `100.x.x.x` 时 Host 也是这个名字，DSH 直接回 `403 forbidden`。
> 必须先起一个**反向代理，把 Host 改写成 `127.0.0.1:53629`**，DSH 才认。仓库里的 `tools/host-proxy.mjs` 就是干这个的。

**第 1 步：电脑装 Tailscale**

```powershell
winget install --id Tailscale.Tailscale -e --source winget
```

装完打开，用 Google / GitHub / Microsoft 账号登录（**记住用哪个，手机要用同一个**）。记下这台机器的 Tailscale 地址，形如 `100.64.x.x`：

```powershell
& "C:\Program Files\Tailscale\tailscale.exe" ip -4
```

> 如果登录时报 `could not pick an IPv6 address: no IP available`，是网卡的 IPv6 被关了。管理员身份开 PowerShell：
> ```powershell
> Enable-NetAdapterBinding -Name "WLAN" -ComponentID "ms_tcpip6"
> Restart-Service Tailscale
> ```
> 然后重新登录。

**第 2 步：起反向代理**

把 `100.x.x.x` 换成你的 Tailscale 地址，让代理监听 `53630`、转发到本机 DSH 的 `53629`：

```powershell
node tools/host-proxy.mjs 100.x.x.x 53630 53629
```

代理会把 `Host` 和 `Origin` 改写成 `127.0.0.1:53629`，HTTP 和 WebSocket（`/api/remote.mux`）都支持。

再放行防火墙（管理员身份）：

```powershell
New-NetFirewallRule -DisplayName "DSH Proxy 53630 (Tailscale)" -Direction Inbound -Action Allow -Protocol TCP -LocalPort 53630 -Profile Any
```

**第 3 步：手机装 Tailscale**

App Store 搜 Tailscale，登**同一个账号**，打开开关。手机上能看到电脑那台设备，说明两边通了。

**第 4 步：拿令牌**

DSH 的启动令牌每次启动随机生成，重启就失效。更耐用的是用本机持久签名密钥铸造的会话 Cookie（形如 `dsh-auth-xxxx=v1....`），App 同样认，而且 DSH 重启后依然有效。

仓库里的 `tools/issue-cookie.mjs` 直接生成并自检：

```powershell
node tools/issue-cookie.mjs 127.0.0.1:53629 .\cookie.txt 20
```

> 注意寄主地址写 **`127.0.0.1:53629`**（不是 Tailscale 地址）——代理改写 Host 之后，DSH 看到的 authority 就是 loopback。

**第 5 步：填进 App**

| 字段 | 填什么 |
| --- | --- |
| 服务器地址 | `http://100.x.x.x:53630`（代理的端口，不是 DSH 的 53629） |
| 令牌 | 第 4 步生成的 Cookie 整串 |
| 工作目录 | 新会话默认在哪个目录干活，例如 `D:\dsh\workspace` |

点 **测试连接**，显示「电脑上共有 N 个会话」就通了，再点 **保存并连接**。

**连不上时按这个顺序查：**

1. 手机 Tailscale 开关是不是开着，两边是不是同一个账号
2. 电脑上 `tools/host-proxy.mjs` 那个进程还在不在（关掉黑窗口它就没了）
3. 防火墙有没有放行 53630
4. Cookie 是不是过期了（默认 20 天，重新跑一次 `issue-cookie.mjs`）
5. 直接在电脑上访问 `http://100.x.x.x:53630`，能出 DSH 的页面就说明链路没问题

> 只在同一 WiFi 里用、能接受风险的话，可以把 `listenaddress` 换成局域网 IP（如 `192.168.1.20`）。**别做公网端口映射。**

#### 模式二：直连模型 API

| 字段 | DeepSeek | OpenAI |
| --- | --- | --- |
| API 地址 | `https://api.deepseek.com` | `https://api.openai.com/v1` |
| API Key | `sk-...` | `sk-...` |
| 模型 | `deepseek-flash`（V4.1 Flash）/ `deepseek-v4-pro`（V4 Pro） | `gpt-4o-mini` 等 |

设置页里模型名有两个快捷按钮，点一下就填好；下面还有一块**账户余额**（DeepSeek 的 `/user/balance`），能看到总额、赠送和充值余额，点「刷新」重查。

「测试连接」会真的发一句 ping，能回就是通了。

### 日常使用

- 列表页顶部两个胶囊按钮 **一键切换** 新建对话的走法（电脑 DSH / 直连 API）；切到还没配好的那一边会自动弹出设置页
- 已有的对话保持它自己的模式，不会因为切了默认值而串味
- 列表页右上角 **笔形按钮** 新建对话
- 点任意一条进去继续聊，**左滑删除**
- 标题自动取第一条消息的前 24 个字
- 对话存在手机本地（`Application Support/conversations.json`），杀进程、重启手机都还在

### 发图片

聊天页输入框左边有个选图按钮（iOS 是相册图标，Android 是一个「图」字），流程：

1. 点它 → 从系统相册选一张
2. 输入框上方出现缩略图和「取消」，可以反悔
3. 写不写文字都行，点发送，图片和文字一起出去

两个模式的处理不一样：

| 模式 | 怎么发 | 谁能看 |
| --- | --- | --- |
| DSH | `session/prompt` 的 `image` 内容块（base64） | 电脑上的 agent 能直接看图 |
| API | OpenAI 兼容的 `image_url`（data URL） | 模型必须支持视觉，如 `deepseek-flash`、`gpt-4o-mini` |

图片会**随对话一起存在本地**，所以带图的对话在 `conversations.json` 里会明显变大。

### 常见问题

| 现象 | 原因 / 处理 |
| --- | --- |
| `HTTP 401` / 令牌被拒绝 | DSH 重启过，令牌失效，重新复制链接 |
| 连接超时 | 手机电脑不在同一网络，或端口没通；先在同一 WiFi 下试 |
| `HTTP 402` / 余额不足 | API 账户没钱 |
| `HTTP 401`（API 模式） | key 填错或被作废 |
| 一直「连接中…」 | 检查地址有没有写 `http://`，端口对不对 |
| 装完点图标闪退 | 签名过期，重新签 |
| 发图后模型说看不到 | 该模型不支持视觉，换 `deepseek-flash`、`gpt-4o-mini` 这类多模态 |
| 发图很慢或失败 | 图片太大，先确认走的是 App 内的选图（会自动压缩），别用文件分享绕过 |

---

## 三、实现原理

### 3.1 DSH 模式：讲 DSH 的私有 HTTP/WS 协议

DSH 的 Web 界面没走公开 API，是一套私有协议。App 直接照这套讲，五步：

**① 令牌换会话 Cookie**

DSH 的启动令牌只能放在查询串里，且一次性：

```
GET /?token=<launch-token>     →  302 + Set-Cookie: dsh-auth-xxxx=v1.<payload>.<hmac>
```

App 用 `URLSessionTaskDelegate` 拦掉重定向（`willPerformHTTPRedirection` 返回 nil），否则拿不到那个 302 上的 `Set-Cookie`。之后所有请求带 `Cookie:` 头。

**② 建会话**

```http
POST /api/session/create
Content-Type: application/json

{"type":"client-request","rpcId":"<uuid>","method":"session/create",
 "payload":{"args":{"request":{"cwd":"D:\\dsh\\workspace"}}}}
```

返回 `{"result":{"ok":true,"value":{"sessionId":"session-..."}}}`。

注意 RPC 信封的形状：`method` 用斜杠形式（`session/create`），参数一律包在 `payload.args.request` 里；列表类接口用的是 `payload.args._request`。

**③ 发消息**

```http
POST /api/session/prompt

{"type":"client-request","rpcId":"<uuid>","method":"session/prompt",
 "payload":{"args":{"request":{
   "sessionId":"session-...",
   "mode":"queue",
   "content":[{"type":"text","text":"你好"}],
   "requestId":"<uuid>"
 }}}}
```

`requestId` 是必填的，用来和事件流里的回显对账。

`content` 是个数组，除了文本块还能放图片块——App 发图走的就是这个：

```json
"content": [
  {"type":"text","text":"这张图里是什么"},
  {"type":"image","mediaType":"image/jpeg","data":"<base64>","name":"photo.jpg"}
]
```

host 会把 base64 提升成持久化附件引用，之后 agent 读图用的就是那个引用。

**④ 订阅事件流**

DSH 不用轮询，用一条 WebSocket 推事件：

```
WS /api/remote.mux      （带 Cookie 头）
```

连上后先发一帧「打开某个流」：

```json
{"type":"open","streamId":"<uuid>","endpoint":"session/follow",
 "payload":{"args":{"request":{"address":{"kind":"session","sessionId":"session-..."},
                                "maxMessages":100}}}}
```

然后收到的帧：

| 帧 | 内容 |
| --- | --- |
| `{"type":"item","value":{"type":"snapshot"}}` | 开场快照，`value.records[].event` 是历史事件 |
| `{"type":"item","value":{"type":"event"}}` | 实时事件，`value.event` |
| `{"type":"end"}` / `{"type":"error"}` | 流失效，需要重连 |

**⑤ 渲染**

只挑两种事件：

- `user/message` → `data.content[]` 里的 `text` 块
- `assistant/message` → `data.message.content[]` 里的 `text` 块
- `turn/start` / `turn/end` → 控制「正在输入」状态

事件都带 `seq`，App 拿它当消息 id，快照和实时事件天然去重。

> 想自己验证这套协议，仓库里的 `tools/probe*.mjs` 就是 Node 版实现：`node tools/probe.mjs` 列会话，`node tools/probe-ws.mjs <sessionId> "你好"` 能完整跑一轮对话。

### 3.2 API 模式：SSE 流式 + 对话截断

请求走 OpenAI 兼容的 `/chat/completions`，`stream: true`，逐行读 SSE：

```
data: {"choices":[{"delta":{"content":"你"}}]}
data: {"choices":[{"delta":{"content":"好"}}]}
data: [DONE]
```

App 先插一个空的 assistant 气泡，每收到一个 delta 就往尾巴上追加，于是文字是「长出来」的，不是整段蹦出来。

**历史截断**：长对话直接全塞进去会很贵，所以只带**最近 16 条**、且总字数不超过 **12000**，从最新往旧累加，超了就停。DSH 模式不需要这一步——上下文在电脑那边管。

**带图片时**，那一条消息的 `content` 从字符串变成数组：

```json
[
  {"type":"text","text":"这张图里是什么"},
  {"type":"image_url","image_url":{"url":"data:image/jpeg;base64,..."}}
]
```

这是 OpenAI 兼容协议的标准写法，DeepSeek、OpenAI 的多模态模型都认。

### 3.3 本地存档

对话存成一个 JSON：

```json
[{
  "id": "UUID",
  "title": "第一条消息的前 24 字",
  "mode": "api",
  "dshSessionId": "session-...",
  "messages": [{"role": "user", "text": "...", "date": "...", "image": "<base64，可选>"}],
  "updatedAt": "..."
}]
```

写盘是原子的（`Data.write(options: .atomic)`）。流式输出时**不会每个字都写盘**——只在消息条数变化、回合结束、退出页面时存，避免疯狂 IO。

DSH 模式会把 `sessionId` 一起存下来，下次进同一条对话是**重新订阅同一个会话**，电脑上的上下文接着用，而不是另起一个。

### 3.4 代码结构

```
Sources/                       iOS（SwiftUI）
  DshPocketApp.swift           入口 + 引导页
  ConversationListView.swift   对话列表
  ChatView.swift               聊天页
  SettingsView.swift           设置页
  ChatClient.swift             网络层：DSH 协议 + API SSE
  History.swift                对话模型与本地持久化
  AppSettings.swift            配置模型（UserDefaults）
  Theme.swift                  配色

android/app/src/main/java/com/samuel/dshpocket/   Android（Kotlin + Compose）
  MainActivity.kt              三屏 UI（列表 / 聊天 / 设置）
  ChatEngine.kt                网络层：DSH 协议 + API SSE + 余额
  Store.kt                     配置与对话持久化（SharedPreferences + JSON 文件）

project.yml                    XcodeGen 工程描述
android/                       Gradle 工程（AGP 8.5 + Compose）
.github/workflows/build-ipa.yml   CI：macOS 编 ipa
.github/workflows/build-apk.yml   CI：Ubuntu 编 apk
tools/                         DSH 协议探测、Host 改写代理、发放 Cookie 的脚本
```

---

### 3.5 Android 版怎么实现的

和 iOS 是同一套协议、同样的五步，只是换了语言和库：

- **HTTP**：OkHttp `Call`，信封一样是 `type=client-request` + `method` + `payload.args`，Cookie 放 `Cookie` 请求头
- **换令牌**：用一个 `followRedirects(false)` 的 OkHttp client 发 `GET /?token=…`，从响应头取 `Set-Cookie`
- **事件流**：OkHttp `WebSocket`，连上后发同一帧 `{"type":"open","endpoint":"session/follow"}`，`onMessage` 里解析 snapshot / event
- **SSE**：`resp.body.source()` 逐行 `readUtf8Line()`，遇到 `data:` 就取 `choices[0].delta.content` 往气泡上追加
- **存档**：`SharedPreferences` 存配置，`filesDir/conversations.json` 存对话
- **UI**：Jetpack Compose，配色和 iOS 版一致（`#0E1116` 底 / `#4F8FFF` 主色）

两边的协议代码几乎是逐行对应的，改协议时记得两边一起改。

## 四、已知限制

- 令牌和 API key 存在 `UserDefaults`，还没搬进 Keychain
- DSH 模式暂未做逐字流式（事件流其实有 `assistant/chunk`，可以后续接）
- 只渲染文本和用户发出去的图片：**工具调用、审批请求、agent 回传的图片都还没做**
- 图片每次显示都要从 base64 解码，一条对话里图多的话滚动会有点慢
- 没有多设备同步，对话只在这台手机上
- DSH 的私有协议随版本可能变，升级后可能要跟着改
- 图片直接以 base64 存在对话 JSON 里，一条带图的对话可能几百 KB，消息多了文件会变大
- 发图依赖模型的多模态能力，纯文本模型（如 `deepseek-v4-pro`）收到图片会报错
- Android 包用 debug 签名，自己用没问题，上架需要换正式 keystore
- Android 端还没做「一键切模式」的独立入口，模式在设置页里选

## 五、免责声明

个人学习项目，与 DeepSeek 官方无关。DSH 的私有协议没有文档承诺，随时可能变。

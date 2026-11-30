package com.samuel.dshpocket

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.TimeUnit

/**
 * 两个后端共用一套状态：
 * - dsh：换 Cookie → 建会话 → session/prompt → remote.mux 事件流
 * - api：OpenAI 兼容 /chat/completions，SSE 流式
 */
class ChatEngine {

    val messages = MutableStateFlow<List<Msg>>(emptyList())
    val busy = MutableStateFlow(false)
    val status = MutableStateFlow("idle")
    val error = MutableStateFlow<String?>(null)

    var activeSessionId: String? = null
        private set

    private val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())

    private val jsonMedia = "application/json; charset=utf-8".toMediaType()
    private val client = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(0, TimeUnit.MILLISECONDS)
        .writeTimeout(30, TimeUnit.SECONDS)
        .build()

    private var settings: Settings = Settings()
    private var cookie: String = ""
    private var dshSessionId: String? = null
    private var socket: WebSocket? = null
    private var nextId: Long = 1

    // ---------- 打开对话 ----------

    fun open(conversation: Conversation, s: Settings) {
        settings = s
        socket?.cancel()
        socket = null
        activeSessionId = null
        messages.value = conversation.messages.map { Msg(it.id, it.role, it.text) }
        nextId = (messages.value.maxOfOrNull { it.id } ?: 0) + 1
        error.value = null

        when (s.mode) {
            "api" -> status.value = if (s.valid) "ready" else "failed:先在设置里填 API key"
            else -> connectDsh(s, conversation.dshSessionId)
        }
    }

    fun connect(s: Settings) {
        settings = s
        error.value = null
        messages.value = emptyList()
        nextId = 1
        activeSessionId = null
        when (s.mode) {
            "api" -> status.value = if (s.valid) "ready" else "failed:先在设置里填 API key"
            else -> connectDsh(s, null)
        }
    }

    fun close() {
        socket?.cancel()
        socket = null
        status.value = "idle"
    }

    // ---------- 发送 ----------

    fun send(text: String, imageBase64: String? = null) {
        val trimmed = text.trim()
        if (trimmed.isEmpty() && imageBase64 == null) return
        if (status.value != "ready") {
            error.value = "还没连上，先去设置检查配置"
            return
        }
        if (settings.mode == "api") sendViaApi(trimmed, imageBase64) else sendViaDsh(trimmed, imageBase64)
    }

    // ---------- DSH ----------

    private fun connectDsh(s: Settings, existingSessionId: String?) {
        status.value = "connecting"
        scope.launch {
            try {
                val base = s.server.trimEnd('/')
                cookie = exchangeToken(base, s.token)
                dshSessionId = existingSessionId ?: createSession(base, s.cwd)
                activeSessionId = dshSessionId
                status.value = "ready"
                openSocket(base, dshSessionId!!)
            } catch (e: Exception) {
                status.value = "failed:" + (e.message ?: "连接失败")
            }
        }
    }

    private fun exchangeToken(base: String, token: String): String {
        if (token.startsWith("dsh-auth-")) return token
        val noRedirect = client.newBuilder().followRedirects(false).followSslRedirects(false).build()
        val url = "$base/?token=" + java.net.URLEncoder.encode(token, "UTF-8")
        noRedirect.newCall(Request.Builder().url(url).get().build()).execute().use { resp ->
            val raw = resp.header("Set-Cookie")
            if (raw != null) return raw.substringBefore(";").trim()
            if (resp.code == 401) throw IllegalStateException("令牌被拒绝（DSH 重启后旧令牌失效）")
            throw IllegalStateException("没拿到凭据（HTTP ${resp.code}）")
        }
    }

    private fun createSession(base: String, cwd: String): String {
        val args = JSONObject().put("request", JSONObject().put("cwd", cwd.ifBlank { "/" }))
        val value = rpc(base, "session/create", args)
        return value.optString("sessionId").ifBlank { throw IllegalStateException("新建会话失败") }
    }

    private fun rpc(base: String, endpoint: String, args: JSONObject): JSONObject {
        val envelope = JSONObject().apply {
            put("type", "client-request")
            put("rpcId", UUID.randomUUID().toString())
            put("method", endpoint)
            put("payload", JSONObject().put("args", args))
        }
        val request = Request.Builder()
            .url("$base/api/$endpoint")
            .addHeader("Cookie", cookie)
            .post(envelope.toString().toRequestBody(jsonMedia))
            .build()
        client.newCall(request).execute().use { resp ->
            val body = resp.body?.string() ?: ""
            if (!resp.isSuccessful) throw IllegalStateException("HTTP ${resp.code}: ${body.take(120)}")
            val json = JSONObject(body)
            val result = json.optJSONObject("result") ?: throw IllegalStateException("返回格式不对")
            if (!result.optBoolean("ok", false)) {
                val err = result.optJSONObject("error")
                throw IllegalStateException(err?.optString("message") ?: "服务端拒绝了请求")
            }
            return result.optJSONObject("value") ?: JSONObject()
        }
    }

    private fun sendViaDsh(text: String, imageBase64: String? = null) {
        val base = settings.server.trimEnd('/')
        val sid = dshSessionId ?: run { error.value = "会话还没建好，重连一次"; return }

        val userMsg = Msg(nextId++, "user", text, imageBase64)
        messages.value = messages.value + userMsg
        busy.value = true

        scope.launch {
            try {
                val args = JSONObject().apply {
                    put("request", JSONObject().apply {
                        put("sessionId", sid)
                        put("mode", "queue")
                        put("content", JSONArray().apply {
                            if (text.isNotEmpty()) put(JSONObject().apply {
                                put("type", "text"); put("text", text)
                            })
                            if (imageBase64 != null) put(JSONObject().apply {
                                put("type", "image")
                                put("mediaType", "image/jpeg")
                                put("data", imageBase64)
                                put("name", "photo.jpg")
                            })
                        })
                        put("requestId", UUID.randomUUID().toString())
                    })
                }
                rpc(base, "session/prompt", args)
            } catch (e: Exception) {
                busy.value = false
                messages.value = messages.value.filterNot { it.id == userMsg.id }
                error.value = e.message
            }
        }
    }

    private fun openSocket(base: String, sessionId: String) {
        val wsUrl = base.replaceFirst("https://", "wss://").replaceFirst("http://", "ws://") + "/api/remote.mux"
        val request = Request.Builder().url(wsUrl).addHeader("Cookie", cookie).build()
        val streamId = UUID.randomUUID().toString()

        socket = client.newWebSocket(request, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                val open = JSONObject().apply {
                    put("type", "open")
                    put("streamId", streamId)
                    put("endpoint", "session/follow")
                    put("payload", JSONObject().put("args", JSONObject().put("request", JSONObject().apply {
                        put("address", JSONObject().apply {
                            put("kind", "session")
                            put("sessionId", sessionId)
                        })
                        put("maxMessages", 100)
                    })))
                }
                webSocket.send(open.toString())
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                runCatching { handleFrame(text, streamId) }
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                if (status.value == "ready") status.value = "failed:连接断开（${t.message ?: "未知错误"}）"
            }
        })
    }

    private fun handleFrame(text: String, streamId: String) {
        val json = JSONObject(text)
        if (json.optString("streamId") != streamId) return
        when (json.optString("type")) {
            "item" -> {
                val value = json.optJSONObject("value") ?: return
                when (value.optString("type")) {
                    "snapshot" -> {
                        val records = value.optJSONArray("records") ?: return
                        for (i in 0 until records.length()) {
                            records.optJSONObject(i)?.optJSONObject("event")?.let { ingest(it) }
                        }
                    }
                    "event" -> value.optJSONObject("event")?.let { ingest(it) }
                }
            }
            "end" -> if (status.value == "ready") status.value = "failed:事件流已结束，请重新连接"
            "error" -> error.value = json.optJSONObject("error")?.optString("message") ?: "事件流出错"
        }
    }

    private fun ingest(event: JSONObject) {
        val type = event.optString("type")
        val seq = event.optLong("seq", -1)
        val data = event.optJSONObject("data") ?: return

        when (type) {
            "user/message" -> {
                val text = textOf(data.optJSONArray("content"))
                if (text.isNotBlank() && !text.startsWith("<")) upsert(Msg(seq, "user", text))
            }
            "assistant/message" -> {
                val text = textOf(data.optJSONObject("message")?.optJSONArray("content"))
                if (text.isNotBlank()) upsert(Msg(seq, "assistant", text))
            }
            "turn/start" -> busy.value = true
            "turn/end" -> {
                busy.value = false
                messages.value = messages.value.filterNot { it.id > Long.MAX_VALUE - 1000 }
            }
        }
    }

    private fun textOf(array: JSONArray?): String {
        if (array == null) return ""
        val sb = StringBuilder()
        for (i in 0 until array.length()) {
            val block = array.optJSONObject(i) ?: continue
            if (block.optString("type") == "text") sb.append(block.optString("text", ""))
        }
        return sb.toString().trim()
    }

    private fun upsert(msg: Msg) {
        val list = messages.value.toMutableList()
        val index = list.indexOfFirst { it.id == msg.id }
        if (index >= 0) list[index] = msg else list.add(msg)
        messages.value = list.sortedBy { it.id }
    }

    // ---------- API ----------

    private fun completionUrl(base: String): String {
        var b = base.trim().trimEnd('/')
        if (!b.endsWith("/chat/completions")) b += "/chat/completions"
        return b
    }

    private fun payloadHistory(maxMessages: Int = 16, maxChars: Int = 12_000): JSONArray {
        val picked = ArrayList<JSONObject>()
        var chars = 0
        for (msg in messages.value.asReversed()) {
            if (msg.role == "assistant" && msg.text.isEmpty()) continue
            if (picked.size >= maxMessages) break
            if (picked.isNotEmpty() && chars + msg.text.length > maxChars) break
            val content: Any = if (msg.imageBase64 != null) {
                JSONArray().apply {
                    if (msg.text.isNotEmpty()) put(JSONObject().apply {
                        put("type", "text"); put("text", msg.text)
                    })
                    put(JSONObject().apply {
                        put("type", "image_url")
                        put("image_url", JSONObject().put("url", "data:image/jpeg;base64," + msg.imageBase64))
                    })
                }
            } else msg.text
            picked.add(0, JSONObject().apply {
                put("role", if (msg.role == "user") "user" else "assistant")
                put("content", content)
            })
            chars += msg.text.length
        }
        return JSONArray().apply { picked.forEach { put(it) } }
    }

    private fun sendViaApi(text: String, imageBase64: String? = null) {
        val userMsg = Msg(nextId++, "user", text, imageBase64)
        messages.value = messages.value + userMsg
        val history = payloadHistory()
        val replyId = nextId++
        messages.value = messages.value + Msg(replyId, "assistant", "")
        busy.value = true

        scope.launch {
            try {
                val body = JSONObject().apply {
                    put("model", settings.model)
                    put("stream", true)
                    put("messages", history)
                }
                val request = Request.Builder()
                    .url(completionUrl(settings.apiBase))
                    .addHeader("Authorization", "Bearer ${settings.apiKey}")
                    .addHeader("Accept", "text/event-stream")
                    .post(body.toString().toRequestBody(jsonMedia))
                    .build()

                client.newCall(request).execute().use { resp ->
                    if (!resp.isSuccessful) {
                        val err = resp.body?.string().orEmpty()
                        throw IllegalStateException("HTTP ${resp.code}: ${err.take(160)}")
                    }
                    val source = resp.body?.source() ?: throw IllegalStateException("没有响应体")
                    while (!source.exhausted()) {
                        val line = source.readUtf8Line() ?: break
                        if (!line.startsWith("data:")) continue
                        val payload = line.removePrefix("data:").trim()
                        if (payload == "[DONE]") break
                        val json = runCatching { JSONObject(payload) }.getOrNull() ?: continue
                        val piece = json.optJSONArray("choices")
                            ?.optJSONObject(0)
                            ?.optJSONObject("delta")
                            ?.optString("content")
                            .orEmpty()
                        if (piece.isNotEmpty()) appendTo(replyId, piece)
                    }
                }
                val reply = messages.value.firstOrNull { it.id == replyId }
                if (reply == null || reply.text.isBlank()) {
                    messages.value = messages.value.filterNot { it.id == replyId }
                    throw IllegalStateException("模型没有返回内容")
                }
            } catch (e: Exception) {
                messages.value = messages.value.filterNot { it.id == replyId && it.text.isBlank() }
                error.value = e.message
            } finally {
                busy.value = false
            }
        }
    }

    private fun appendTo(id: Long, piece: String) {
        messages.value = messages.value.map { if (it.id == id) Msg(it.id, it.role, it.text + piece) else it }
    }

    // ---------- 余额 ----------

    fun fetchBalance(s: Settings, callback: (String?) -> Unit) {
        scope.launch {
            try {
                var base = s.apiBase.trim().trimEnd('/')
                for (suffix in listOf("/chat/completions", "/v1")) {
                    if (base.endsWith(suffix)) base = base.removeSuffix(suffix)
                }
                val request = Request.Builder()
                    .url("$base/user/balance")
                    .addHeader("Authorization", "Bearer ${s.apiKey}")
                    .get()
                    .build()
                client.newCall(request).execute().use { resp ->
                    if (resp.code == 404) { callback("该服务商没有余额查询接口"); return@use }
                    if (!resp.isSuccessful) { callback("查询失败（HTTP ${resp.code}）"); return@use }
                    val json = JSONObject(resp.body?.string().orEmpty())
                    val info = json.optJSONArray("balance_infos")?.optJSONObject(0)
                        ?: run { callback("余额返回格式不对"); return@use }
                    val symbol = when (info.optString("currency")) {
                        "CNY", "RMB" -> "¥"
                        "USD" -> "$"
                        else -> info.optString("currency") + " "
                    }
                    callback("$symbol${info.optString("total_balance")} · 赠送 $symbol${info.optString("granted_balance")} · 充值 $symbol${info.optString("topped_up_balance")}")
                }
            } catch (e: Exception) {
                callback("查询失败：${e.message}")
            }
        }
    }
}

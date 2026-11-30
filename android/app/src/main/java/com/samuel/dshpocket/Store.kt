package com.samuel.dshpocket

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

data class Msg(val id: Long, val role: String, val text: String, val imageBase64: String? = null)

class Conversation(
    val id: String,
    var title: String,
    var mode: String,
    var dshSessionId: String?,
    val messages: MutableList<Msg>,
    var updatedAt: Long
) {
    fun preview(): String = messages.lastOrNull { it.role == "assistant" }?.text
        ?: messages.lastOrNull()?.text
        ?: "还没有消息"

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("title", title)
        put("mode", mode)
        put("dshSessionId", dshSessionId ?: JSONObject.NULL)
        put("updatedAt", updatedAt)
        put("messages", JSONArray().apply {
            messages.forEach { m ->
                put(JSONObject().apply {
                    put("id", m.id)
                    put("role", m.role)
                    put("text", m.text)
                    if (m.imageBase64 != null) put("image", m.imageBase64)
                })
            }
        })
    }

    companion object {
        fun fromJson(o: JSONObject): Conversation {
            val arr = o.optJSONArray("messages") ?: JSONArray()
            val list = ArrayList<Msg>(arr.length())
            for (i in 0 until arr.length()) {
                val m = arr.getJSONObject(i)
                list.add(
                    Msg(
                        m.optLong("id", i.toLong()),
                        m.optString("role", "user"),
                        m.optString("text", ""),
                        if (m.has("image")) m.optString("image") else null
                    )
                )
            }
            return Conversation(
                id = o.optString("id", UUID.randomUUID().toString()),
                title = o.optString("title", "新对话"),
                mode = o.optString("mode", "api"),
                dshSessionId = if (o.isNull("dshSessionId")) null else o.optString("dshSessionId"),
                messages = list,
                updatedAt = o.optLong("updatedAt", System.currentTimeMillis())
            )
        }
    }
}

data class Settings(
    var mode: String = "dsh",
    var server: String = "",
    var token: String = "",
    var cwd: String = "",
    var apiBase: String = "https://api.deepseek.com",
    var apiKey: String = "",
    var model: String = "deepseek-flash"
) {
    val valid: Boolean
        get() = if (mode == "dsh") server.isNotBlank() && token.isNotBlank() else apiKey.isNotBlank()

    fun toJson(): JSONObject = JSONObject().apply {
        put("mode", mode)
        put("server", server)
        put("token", token)
        put("cwd", cwd)
        put("apiBase", apiBase)
        put("apiKey", apiKey)
        put("model", model)
    }

    companion object {
        fun fromJson(o: JSONObject) = Settings(
            mode = o.optString("mode", "dsh"),
            server = o.optString("server", ""),
            token = o.optString("token", ""),
            cwd = o.optString("cwd", ""),
            apiBase = o.optString("apiBase", "https://api.deepseek.com"),
            apiKey = o.optString("apiKey", ""),
            model = o.optString("model", "deepseek-flash")
        )
    }
}

class Store(private val context: Context) {

    private val prefs = context.getSharedPreferences("dsh_pocket", Context.MODE_PRIVATE)
    private val convFile = File(context.filesDir, "conversations.json")

    fun loadSettings(): Settings {
        val raw = prefs.getString("settings", null) ?: return Settings()
        return runCatching { Settings.fromJson(JSONObject(raw)) }.getOrElse { Settings() }
    }

    fun saveSettings(settings: Settings) {
        prefs.edit().putString("settings", settings.toJson().toString()).apply()
    }

    fun loadConversations(): MutableList<Conversation> {
        if (!convFile.exists()) return mutableListOf()
        return runCatching {
            val arr = JSONArray(convFile.readText())
            val list = ArrayList<Conversation>(arr.length())
            for (i in 0 until arr.length()) list.add(Conversation.fromJson(arr.getJSONObject(i)))
            list.sortedByDescending { it.updatedAt }.toMutableList()
        }.getOrElse { mutableListOf() }
    }

    fun saveConversations(list: List<Conversation>) {
        runCatching { convFile.writeText(JSONArray().apply { list.forEach { put(it.toJson()) } }.toString()) }
    }

    fun newConversation(mode: String): Conversation =
        Conversation(UUID.randomUUID().toString(), "新对话", mode, null, mutableListOf(), System.currentTimeMillis())
}

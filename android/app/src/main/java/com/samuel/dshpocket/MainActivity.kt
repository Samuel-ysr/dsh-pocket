package com.samuel.dshpocket

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Bundle
import android.util.Base64
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.compose.setContent
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.Cloud
import androidx.compose.material.icons.filled.Computer
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import java.io.ByteArrayOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

private val Bg = Color(0xFF0E1116)
private val Card = Color(0xFF171B22)
private val Accent = Color(0xFF4F8FFF)
private val AccentDark = Color(0xFF3B6ED6)
private val TextMain = Color(0xFFF2F4F8)
private val TextDim = Color(0x88FFFFFF)
private val TextFaint = Color(0x55FFFFFF)
private val Danger = Color(0xFFFF6B6B)

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            MaterialTheme(colorScheme = darkColorScheme(background = Bg, surface = Card, primary = Accent)) {
                App()
            }
        }
    }
}

private sealed class Screen {
    data object List : Screen()
    data class Chat(val id: String) : Screen()
    data object Settings : Screen()
}

@Composable
private fun App() {
    val context = LocalContext.current
    val store = remember { Store(context) }
    val engine = remember { ChatEngine() }

    var settings by remember { mutableStateOf(store.loadSettings()) }
    var conversations by remember { mutableStateOf(store.loadConversations()) }
    var screen by remember { mutableStateOf<Screen>(Screen.List) }
    var current by remember { mutableStateOf<Conversation?>(null) }

    val msgs by engine.messages.collectAsState()
    val busy by engine.busy.collectAsState()
    val status by engine.status.collectAsState()
    val error by engine.error.collectAsState()

    // 流式输出时不要每个字都写盘，只在条数变化 / 回合结束时存
    LaunchedEffect(msgs.size, busy) {
        val conv = current ?: return@LaunchedEffect
        conv.messages.clear()
        conv.messages.addAll(msgs.map { Msg(it.id, it.role, it.text, it.imageBase64) })
        conv.dshSessionId = engine.activeSessionId
        if (conv.title == "新对话") {
            conv.messages.firstOrNull { it.role == "user" && it.text.isNotBlank() }?.let {
                conv.title = it.text.take(24)
            }
        }
        conv.updatedAt = System.currentTimeMillis()
        conversations = conversations.filterNot { it.id == conv.id }.toMutableList().also { it.add(0, conv) }
        store.saveConversations(conversations)
    }

    when (val s = screen) {
        is Screen.List -> ConversationList(
            conversations = conversations,
            mode = settings.mode,
            onSwitchMode = { mode ->
                settings = settings.copy(mode = mode)
                store.saveSettings(settings)
            },
            onOpen = { conv ->
                current = conv
                engine.open(conv, settings)
                screen = Screen.Chat(conv.id)
            },
            onNew = {
                if (!settings.valid) {
                    screen = Screen.Settings
                } else {
                    val conv = store.newConversation(settings.mode)
                    conversations = conversations.toMutableList().also { it.add(0, conv) }
                    store.saveConversations(conversations)
                    current = conv
                    engine.open(conv, settings)
                    screen = Screen.Chat(conv.id)
                }
            },
            onDelete = { conv ->
                conversations = conversations.filterNot { it.id == conv.id }.toMutableList()
                store.saveConversations(conversations)
            },
            onSettings = { screen = Screen.Settings }
        )

        is Screen.Chat -> ChatScreen(
            title = current?.title ?: "对话",
            mode = settings.mode,
            messages = msgs,
            busy = busy,
            status = status,
            error = error,
            onBack = { engine.close(); screen = Screen.List; current = null },
            onSettings = { screen = Screen.Settings },
            onSend = { text, image -> engine.send(text, image) },
            onDismissError = { engine.error.value = null }
        )

        is Screen.Settings -> SettingsScreen(
            initial = settings,
            engine = engine,
            onBack = { screen = if (current != null) Screen.Chat(current!!.id) else Screen.List },
            onSave = { updated ->
                settings = updated
                store.saveSettings(updated)
                if (current != null) engine.open(current!!, updated)
            }
        )
    }
}

@Composable
private fun ConversationList(
    conversations: List<Conversation>,
    mode: String,
    onSwitchMode: (String) -> Unit,
    onOpen: (Conversation) -> Unit,
    onNew: () -> Unit,
    onDelete: (Conversation) -> Unit,
    onSettings: () -> Unit
) {
    Column(Modifier.fillMaxSize().background(Bg)) {
        Column(Modifier.padding(horizontal = 20.dp).padding(top = 20.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("对话", fontSize = 28.sp, fontWeight = FontWeight.Bold, color = TextMain)
                Spacer(Modifier.weight(1f))
                IconButton(onClick = onSettings) {
                    Icon(Icons.Default.Settings, contentDescription = "设置", tint = TextDim)
                }
                IconButton(
                    onClick = onNew,
                    modifier = Modifier.background(Brush.verticalGradient(listOf(Accent, AccentDark)), CircleShape)
                ) {
                    Icon(Icons.Default.Edit, contentDescription = "新对话", tint = Color.White)
                }
            }
            Spacer(Modifier.height(12.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                ModeChip("dsh", "电脑上的 DSH", mode == "dsh") { onSwitchMode("dsh") }
                ModeChip("api", "直连模型 API", mode == "api") { onSwitchMode("api") }
            }
            Spacer(Modifier.height(8.dp))
        }

        if (conversations.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("还没有对话", color = TextDim, fontSize = 16.sp)
                    Spacer(Modifier.height(6.dp))
                    Text("点右上角写一个", color = TextFaint, fontSize = 13.sp)
                }
            }
        } else {
            LazyColumn(
                Modifier.fillMaxSize(),
                contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                items(conversations, key = { it.id }) { conv ->
                    RowCard(onClick = { onOpen(conv) }) {
                        Column(Modifier.weight(1f)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(conv.title, color = TextMain, fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
                                Spacer(Modifier.weight(1f))
                                Text(timeLabel(conv.updatedAt), color = TextFaint, fontSize = 11.sp)
                            }
                            Spacer(Modifier.height(6.dp))
                            Text(conv.preview(), color = TextDim, fontSize = 13.sp, maxLines = 2)
                            Spacer(Modifier.height(6.dp))
                            Text(
                                if (conv.mode == "dsh") "电脑上的 DSH" else "直连模型 API",
                                color = TextFaint,
                                fontSize = 10.5.sp
                            )
                        }
                        IconButton(onClick = { onDelete(conv) }) {
                            Text("删", color = TextFaint, fontSize = 12.sp)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun RowCard(onClick: () -> Unit, content: @Composable RowScope.() -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .background(Card, RoundedCornerShape(16.dp))
            .clickable { onClick() }
            .padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
        content = content
    )
}

@Composable
private fun ModeChip(key: String, label: String, selected: Boolean, onClick: () -> Unit) {
    Row(
        Modifier
            .background(
                if (selected) Brush.horizontalGradient(listOf(Accent, AccentDark))
                else Brush.horizontalGradient(listOf(Card, Card)),
                RoundedCornerShape(50)
            )
            .clickable { onClick() }
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Icon(
            if (key == "dsh") Icons.Default.Computer else Icons.Default.Cloud,
            contentDescription = null,
            tint = if (selected) Color.White else TextDim,
            modifier = Modifier.size(14.dp)
        )
        Text(label, color = if (selected) Color.White else TextDim, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun ChatScreen(
    title: String,
    mode: String,
    messages: List<Msg>,
    busy: Boolean,
    status: String,
    error: String?,
    onBack: () -> Unit,
    onSettings: () -> Unit,
    onSend: (String, String?) -> Unit,
    onDismissError: () -> Unit
) {
    var draft by remember { mutableStateOf("") }
    var pickedImage by remember { mutableStateOf<String?>(null) }
    val context = LocalContext.current
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri: Uri? ->
        if (uri != null) pickedImage = encodeImage(context, uri)
    }
    val listState = rememberLazyListState()
    val scope = rememberCoroutineScope()

    LaunchedEffect(messages.size, busy) {
        if (messages.isNotEmpty()) listState.animateScrollToItem(messages.size - 1)
    }

    Column(Modifier.fillMaxSize().background(Bg)) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            IconButton(onClick = onBack) {
                Icon(Icons.Default.ArrowBack, contentDescription = "返回", tint = TextDim)
            }
            Column(Modifier.weight(1f)) {
                Text(title, color = TextMain, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                Text(
                    if (mode == "dsh") "电脑上的 DSH" else "直连模型 API",
                    color = TextFaint, fontSize = 10.5.sp
                )
            }
            IconButton(onClick = onSettings) {
                Icon(Icons.Default.Settings, contentDescription = "设置", tint = TextDim)
            }
        }

        if (status.startsWith("failed:")) {
            Notice(message = status.removePrefix("failed:"), retry = null, onDismiss = null)
        }
        if (error != null) {
            Notice(message = error, retry = null, onDismiss = onDismissError)
        }

        LazyColumn(
            state = listState,
            modifier = Modifier.weight(1f).fillMaxWidth(),
            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            items(messages, key = { it.id }) { msg ->
                val isUser = msg.role == "user"
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = if (isUser) Arrangement.End else Arrangement.Start
                ) {
                    Column(
                        Modifier
                            .widthIn(max = 300.dp)
                            .background(
                                if (isUser) Brush.horizontalGradient(listOf(Accent, AccentDark))
                                else Brush.horizontalGradient(listOf(Card, Card)),
                                RoundedCornerShape(18.dp)
                            )
                            .padding(horizontal = 14.dp, vertical = 11.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        val bitmap = msg.imageBase64?.let { decodeBase64(it) }
                        if (bitmap != null) {
                            Image(
                                bitmap = bitmap.asImageBitmap(),
                                contentDescription = "图片",
                                modifier = Modifier
                                    .widthIn(max = 240.dp)
                                    .heightIn(max = 300.dp)
                                    .clip(RoundedCornerShape(12.dp)),
                                contentScale = ContentScale.Fit
                            )
                        }
                        if (msg.text.isNotBlank()) {
                            Text(msg.text, color = if (isUser) Color.White else TextMain, fontSize = 15.sp, lineHeight = 21.sp)
                        }
                    }
                }
            }
        }

        if (pickedImage != null) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                val thumb = decodeBase64(pickedImage!!)
                if (thumb != null) {
                    Image(
                        bitmap = thumb.asImageBitmap(),
                        contentDescription = "已选图片",
                        modifier = Modifier.size(52.dp).clip(RoundedCornerShape(10.dp)),
                        contentScale = ContentScale.Crop
                    )
                }
                Text("图片已选好，发送时一起发出去", color = TextDim, fontSize = 12.sp)
                Spacer(Modifier.weight(1f))
                Text("取消", color = Accent, fontSize = 12.5.sp, modifier = Modifier.clickable { pickedImage = null })
            }
        }

        Row(
            Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.Bottom,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            IconButton(
                onClick = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
                modifier = Modifier.size(46.dp)
            ) {
                Text("图", color = TextDim, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            }

            OutlinedTextField(
                value = draft,
                onValueChange = { draft = it },
                modifier = Modifier.weight(1f),
                placeholder = { Text("说点什么…", color = TextFaint) },
                shape = RoundedCornerShape(18.dp),
                maxLines = 5,
                colors = OutlinedTextFieldDefaults.colors(
                    focusedBorderColor = Accent,
                    unfocusedBorderColor = Color(0x22FFFFFF),
                    focusedTextColor = TextMain,
                    unfocusedTextColor = TextMain,
                    focusedContainerColor = Card,
                    unfocusedContainerColor = Card
                )
            )
            IconButton(
                onClick = {
                    val text = draft
                    val image = pickedImage
                    draft = ""
                    pickedImage = null
                    onSend(text, image)
                    scope.launch { if (messages.isNotEmpty()) listState.animateScrollToItem(messages.size - 1) }
                },
                enabled = (draft.isNotBlank() || pickedImage != null) && status == "ready",
                modifier = Modifier.size(46.dp).background(
                    if (draft.isNotBlank() && status == "ready") Brush.verticalGradient(listOf(Accent, AccentDark))
                    else Brush.verticalGradient(listOf(Card, Card)),
                    CircleShape
                )
            ) {
                Icon(Icons.Default.ArrowUpward, contentDescription = "发送", tint = Color.White)
            }
        }
    }
}

@Composable
private fun Notice(message: String, retry: (() -> Unit)?, onDismiss: (() -> Unit)?) {
    Row(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 6.dp)
            .background(Danger.copy(alpha = 0.10f), RoundedCornerShape(12.dp))
            .clickable { onDismiss?.invoke() }
            .padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Text(message, color = Danger, fontSize = 12.5.sp, modifier = Modifier.weight(1f))
        if (retry != null) Text("重试", color = Accent, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
        if (onDismiss != null) Text("关闭", color = TextDim, fontSize = 12.sp)
    }
}

@Composable
private fun SettingsScreen(
    initial: Settings,
    engine: ChatEngine,
    onBack: () -> Unit,
    onSave: (Settings) -> Unit
) {
    var draft by remember { mutableStateOf(initial) }
    var balance by remember { mutableStateOf<String?>(null) }

    Column(Modifier.fillMaxSize().background(Bg)) {
        Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.Default.ArrowBack, contentDescription = "返回", tint = TextDim) }
            Text("设置", color = TextMain, fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
        }

        Column(
            Modifier.weight(1f).padding(horizontal = 20.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                ModeChip("dsh", "电脑上的 DSH", draft.mode == "dsh") { draft = draft.copy(mode = "dsh") }
                ModeChip("api", "直连模型 API", draft.mode == "api") { draft = draft.copy(mode = "api") }
            }

            if (draft.mode == "dsh") {
                Field("服务器地址", draft.server, { draft = draft.copy(server = it) }, "http://100.x.x.x:53630")
                Field("令牌", draft.token, { draft = draft.copy(token = it) }, "dsh-auth-… 或 ?token= 那串")
                Field("工作目录", draft.cwd, { draft = draft.copy(cwd = it) }, "/data/data/… 或 D:\\dsh\\workspace")
            } else {
                Field("API 地址", draft.apiBase, { draft = draft.copy(apiBase = it) }, "https://api.deepseek.com")
                Field("API Key", draft.apiKey, { draft = draft.copy(apiKey = it) }, "sk-…")
                Field("模型", draft.model, { draft = draft.copy(model = it) }, "deepseek-flash")
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AssistChip(onClick = { draft = draft.copy(model = "deepseek-flash") }, label = { Text("deepseek-flash") })
                    AssistChip(onClick = { draft = draft.copy(model = "deepseek-v4-pro") }, label = { Text("deepseek-v4-pro") })
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("账户余额", color = TextMain, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                    Spacer(Modifier.weight(1f))
                    Text(
                        balance ?: "查询",
                        color = Accent,
                        fontSize = 12.5.sp,
                        modifier = Modifier.clickable {
                            engine.fetchBalance(draft) { balance = it }
                        }
                    )
                }
            }

            Button(
                onClick = { onSave(draft) },
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(14.dp),
                colors = ButtonDefaults.buttonColors(containerColor = Accent)
            ) {
                Text("保存并连接", color = Color.White, fontSize = 15.sp)
            }
        }
    }
}

@Composable
private fun Field(label: String, value: String, onChange: (String) -> Unit, placeholder: String) {
    Column {
        Text(label, color = TextMain, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.height(6.dp))
        OutlinedTextField(
            value = value,
            onValueChange = onChange,
            modifier = Modifier.fillMaxWidth(),
            placeholder = { Text(placeholder, color = TextFaint, fontSize = 13.sp) },
            singleLine = true,
            shape = RoundedCornerShape(12.dp),
            colors = OutlinedTextFieldDefaults.colors(
                focusedBorderColor = Accent,
                unfocusedBorderColor = Color(0x22FFFFFF),
                focusedTextColor = TextMain,
                unfocusedTextColor = TextMain,
                focusedContainerColor = Card,
                unfocusedContainerColor = Card
            )
        )
    }
}

private fun timeLabel(millis: Long): String =
    SimpleDateFormat("M/d HH:mm", Locale.CHINA).format(Date(millis))

/// 读取相册图片，长边压到 1280、JPEG 75，转 base64
private fun encodeImage(context: android.content.Context, uri: android.net.Uri): String? {
    return runCatching {
        val bytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return null
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return null
        val maxSide = 1280f
        val longest = maxOf(bitmap.width, bitmap.height)
        val scaled = if (longest > maxSide) {
            val ratio = maxSide / longest
            Bitmap.createScaledBitmap(bitmap, (bitmap.width * ratio).toInt(), (bitmap.height * ratio).toInt(), true)
        } else bitmap
        val out = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, 75, out)
        Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
    }.getOrNull()
}

private fun decodeBase64(base64: String): Bitmap? = runCatching {
    val bytes = Base64.decode(base64, Base64.DEFAULT)
    BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
}.getOrNull()

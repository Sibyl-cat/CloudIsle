package com.cloudisle.drive

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import openlistlib.Event
import openlistlib.LogCallback
import openlistlib.Openlistlib
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction
import java.text.SimpleDateFormat
import java.util.Collections
import java.util.Date
import java.util.Locale
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.cloudisle.drive/openlist"
    private val TAG = "OpenListNative"
    private val PICK_FILE_REQUEST_CODE = 9001
    private var pendingPickFileResult: MethodChannel.Result? = null

    companion object {
        private const val STATIC_TAG = "OpenListNative"
        private val logs = Collections.synchronizedList(ArrayList<String>())
        private val timeFormat = SimpleDateFormat("HH:mm:ss", Locale.getDefault())

        @Volatile
        private var isStarting = false

        fun addLog(log: String) {
            val time = timeFormat.format(Date())
            logs.add("[$time] $log")
            if (logs.size > 500) {
                logs.removeAt(0)
            }
        }

        fun startKeepAliveService(context: Context, port: Int = 5244, ip: String = "127.0.0.1") {
            try {
                val status = ShizukuKeepAliveManager.getKeepAliveStatus(context)
                val mode = if (status["keepAliveApplied"] == true) {
                    "Shizuku 特权保活"
                } else if (status["batteryOptimizationIgnored"] == true) {
                    "电池白名单 + 唤醒锁"
                } else {
                    "前台服务 + Wi-Fi 锁"
                }
                val serviceIntent = Intent(context, OpenListService::class.java).apply {
                    putExtra("port", port)
                    putExtra("ip", ip)
                    putExtra("mode", mode)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(serviceIntent)
                } else {
                    context.startService(serviceIntent)
                }
            } catch (e: Throwable) {
                Log.w(STATIC_TAG, "启动前台保活服务失败: ${e.message}")
            }
        }
    }

    private fun startKeepAliveService(port: Int, ip: String) {
        startKeepAliveService(this, port, ip)
    }

    private fun stopKeepAliveService() {
        try {
            stopService(Intent(this, OpenListService::class.java))
        } catch (e: Throwable) {
            Log.w(TAG, "停止前台保活服务失败: ${e.message}")
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startOpenList" -> {
                    // 1. 若内核已在运行中（如 Activity 重建或重复请求），直接返回运行态，避免对运行中的 Go 引擎重复调用 init
                    val alreadyRunning = try { Openlistlib.isRunning("") } catch (_: Throwable) { false }
                    if (alreadyRunning) {
                        val ip = try { Openlistlib.getOutboundIPString() ?: "127.0.0.1" } catch (_: Throwable) { "127.0.0.1" }
                        startKeepAliveService(5244, ip)
                        result.success(mapOf(
                            "success" to true,
                            "alreadyRunning" to true,
                            "running" to true,
                            "port" to 5244,
                            "url" to "http://127.0.0.1:5244",
                            "outboundIp" to ip
                        ))
                        return@setMethodCallHandler
                    }

                    // 2. 防重入：服务线程正在拉起窗口期内（尚未完成端口绑定）时，不再重复 init/start，避免双实例抢占 5244 端口
                    if (isStarting) {
                        Handler(Looper.getMainLooper()).postDelayed({
                            val running = try { Openlistlib.isRunning("") } catch (_: Throwable) { false }
                            val ip = try { Openlistlib.getOutboundIPString() ?: "127.0.0.1" } catch (_: Throwable) { "127.0.0.1" }
                            result.success(mapOf(
                                "success" to true,
                                "alreadyRunning" to true,
                                "running" to running,
                                "port" to 5244,
                                "url" to "http://127.0.0.1:5244",
                                "outboundIp" to ip
                            ))
                        }, 600)
                        return@setMethodCallHandler
                    }
                    isStarting = true
                    try {
                        val customDataDir = call.argument<String>("dataDir")
                        val defaultDir = File(context.filesDir, "openlist_data").absolutePath
                        val targetDir = customDataDir ?: defaultDir
                        val dirFile = File(targetDir)
                        if (!dirFile.exists()) {
                            dirFile.mkdirs()
                        }

                        // 灾难恢复保障：如果内部数据目录不存在但备份存在，自动还原
                        val backupDir = context.getExternalFilesDir("openlist_backup")
                        val dbFile = File(dirFile, "data.db")
                        if (!dbFile.exists() && backupDir != null && backupDir.exists()) {
                            val backupDb = File(backupDir, "data.db")
                            if (backupDb.exists()) {
                                try {
                                    backupDb.copyTo(dbFile, overwrite = true)
                                    val backupConfig = File(backupDir, "config.json")
                                    val internalConfig = File(dirFile, "config.json")
                                    if (backupConfig.exists()) {
                                        backupConfig.copyTo(internalConfig, overwrite = true)
                                    }
                                    addLog("[SYSTEM] 检测到覆盖安装或新环境，已成功从备份还原历史网盘数据")
                                } catch (e: Throwable) {
                                    Log.e(TAG, "还原备份数据失败", e)
                                }
                            }
                        }

                        // 跨包名迁移保护：自动修正 config.json 中遗留的旧包名路径，防止 Go 引擎因越权访问旧沙盒目录而触发 os.Exit(1) 闪退
                        val internalConfigFile = File(dirFile, "config.json")
                        if (internalConfigFile.exists()) {
                            try {
                                val rawConfig = internalConfigFile.readText(Charsets.UTF_8)
                                if (rawConfig.contains("com.example.hubdrive")) {
                                    val fixedConfig = rawConfig.replace("com.example.hubdrive", context.packageName)
                                    internalConfigFile.writeText(fixedConfig, Charsets.UTF_8)
                                    addLog("[SYSTEM] 已自动将 config.json 中的旧版路径迁移至 ${context.packageName}")
                                }
                            } catch (e: Throwable) {
                                Log.w(TAG, "修正 config.json 路径失败，移除后由引擎自动重建", e)
                                internalConfigFile.delete()
                            }
                        }

                        val isFirstInit = !dbFile.exists()

                        // Initialize Go Seq with Android context
                        go.Seq.setContext(context)

                        // Set config data path
                        Openlistlib.setConfigData(targetDir)
                        Openlistlib.setConfigLogStd(true)

                        // Init event & log listener
                        Openlistlib.init(object : Event {
                            override fun onProcessExit(code: Long) {
                                val msg = "OpenList 核心进程已退出，代码: $code"
                                Log.d(TAG, msg)
                                addLog("[SYSTEM] $msg")
                                isStarting = false
                            }

                            override fun onShutdown(msg: String?) {
                                val logMsg = "OpenList 核心已关闭: $msg"
                                Log.d(TAG, logMsg)
                                addLog("[SYSTEM] $logMsg")
                                isStarting = false
                            }

                            override fun onStartError(title: String?, msg: String?) {
                                val errorMsg = "OpenList 核心启动错误: $title - $msg"
                                Log.e(TAG, errorMsg)
                                addLog("[ERROR] $errorMsg")
                                isStarting = false
                            }
                        }, object : LogCallback {
                            override fun onLog(level: Short, timestamp: Long, log: String?) {
                                Log.d("OpenListGo", "$log")
                                if (!log.isNullOrBlank()) {
                                    addLog(log)
                                }
                            }
                        })

                        // 仅在首次生成数据库时初始化默认密码为 admin，已存在数据库则保留用户自行修改的密码
                        if (isFirstInit) {
                            val initialPwd = call.argument<String>("adminPassword") ?: "admin"
                            try {
                                Openlistlib.setAdminPassword(initialPwd)
                                Log.d(TAG, "首次初始化默认管理员密码: $initialPwd")
                                addLog("[SYSTEM] 首次初始化：默认管理员密码已设为 admin")
                            } catch (e: Throwable) {
                                Log.w(TAG, "setAdminPassword: ${e.message}")
                            }
                        } else {
                            addLog("[SYSTEM] 检测到历史数据库，完整保留现有网盘与密码数据")
                        }

                        // 定期异步将数据库备份到外部私有目录，确保覆盖安装万无一失
                        if (backupDir != null) {
                            thread(isDaemon = true, name = "OpenListDataBackupThread") {
                                try {
                                    Thread.sleep(4000)
                                    try {
                                        Openlistlib.forceDBSync()
                                    } catch (_: Throwable) {}
                                    val currentDb = File(dirFile, "data.db")
                                    if (currentDb.exists() && currentDb.length() > 0) {
                                        if (!backupDir.exists()) backupDir.mkdirs()
                                        currentDb.copyTo(File(backupDir, "data.db"), overwrite = true)
                                        val cfg = File(dirFile, "config.json")
                                        if (cfg.exists()) {
                                            cfg.copyTo(File(backupDir, "config.json"), overwrite = true)
                                        }
                                        Log.d(TAG, "OpenList 数据自动安全备份已完成")
                                    }
                                } catch (e: Throwable) {
                                    Log.w(TAG, "自动安全备份异常: ${e.message}")
                                }
                            }
                        }

                        // Start in a background thread because start() runs the server loop
                        thread(isDaemon = true, name = "OpenListServerThread") {
                            try {
                                Log.d(TAG, "Starting OpenList server...")
                                addLog("[SYSTEM] 正在启动 OpenList 后台服务引擎...")
                                Openlistlib.start()
                            } catch (e: Throwable) {
                                isStarting = false
                                Log.e(TAG, "Error in Openlistlib.start()", e)
                                addLog("[ERROR] Openlistlib.start() 异常: ${e.message}")
                            }
                        }

                        // Wait for server to bind port
                        Handler(Looper.getMainLooper()).postDelayed({
                            isStarting = false
                            val running = try { Openlistlib.isRunning("") } catch (_: Throwable) { false }
                            val ip = try { Openlistlib.getOutboundIPString() ?: "127.0.0.1" } catch (_: Throwable) { "127.0.0.1" }
                            if (running) {
                                startKeepAliveService(5244, ip)
                            }
                            addLog("[SYSTEM] OpenList 服务已就绪，运行状态: $running, 端口: 5244")
                            result.success(mapOf(
                                "success" to true,
                                "alreadyRunning" to false,
                                "running" to running,
                                "port" to 5244,
                                "url" to "http://127.0.0.1:5244",
                                "outboundIp" to ip
                            ))
                        }, 1200)

                    } catch (e: Throwable) {
                        isStarting = false
                        Log.e(TAG, "Failed to start OpenList", e)
                        addLog("[ERROR] 启动 OpenList 失败: ${e.message}")
                        result.error("START_FAILED", e.message, null)
                    }
                }
                "stopOpenList" -> {
                    try {
                        try {
                            Openlistlib.forceDBSync()
                        } catch (_: Throwable) {}
                        Openlistlib.shutdown(1000)
                        stopKeepAliveService()
                        isStarting = false
                        addLog("[SYSTEM] OpenList 服务已停止")
                        result.success(true)
                    } catch (e: Throwable) {
                        result.error("STOP_FAILED", e.message, null)
                    }
                }
                "isRunning" -> {
                    try {
                        val running = Openlistlib.isRunning("")
                        result.success(running)
                    } catch (e: Throwable) {
                        result.success(false)
                    }
                }
                "setAdminPassword" -> {
                    val password = call.argument<String>("password") ?: "admin"
                    try {
                        Openlistlib.setAdminPassword(password)
                        addLog("[SYSTEM] 管理员密码已更新")
                        result.success(true)
                    } catch (e: Throwable) {
                        result.error("SET_PWD_FAILED", e.message, null)
                    }
                }
                "getOutboundIP" -> {
                    try {
                        result.success(Openlistlib.getOutboundIPString() ?: "127.0.0.1")
                    } catch (e: Throwable) {
                        result.success("127.0.0.1")
                    }
                }
                "getLogs" -> {
                    result.success(ArrayList(logs))
                }
                "clearLogs" -> {
                    logs.clear()
                    result.success(true)
                }
                "pickFile" -> {
                    if (pendingPickFileResult != null) {
                        result.error("ALREADY_ACTIVE", "文件选择器已打开", null)
                        return@setMethodCallHandler
                    }
                    try {
                        pendingPickFileResult = result
                        val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                            type = "*/*"
                            addCategory(Intent.CATEGORY_OPENABLE)
                        }
                        startActivityForResult(
                            Intent.createChooser(intent, "选择要上传到网盘的文件"),
                            PICK_FILE_REQUEST_CODE
                        )
                    } catch (e: Throwable) {
                        pendingPickFileResult = null
                        result.error("PICK_FAILED", e.message, null)
                    }
                }
                "openWithExternalPlayer" -> {
                    val url = call.argument<String>("url") ?: ""
                    val mimeType = call.argument<String>("mimeType") ?: "video/*"
                    val title = call.argument<String>("title") ?: "媒体播放"
                    val pkg = call.argument<String>("packageName")
                    if (url.isEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    try {
                        val uri = Uri.parse(url)
                        val baseIntent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, mimeType)
                            putExtra("title", title)
                            putExtra("android.intent.extra.TITLE", title)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        if (!pkg.isNullOrEmpty()) {
                            val targetIntent = Intent(baseIntent).apply {
                                setPackage(pkg)
                            }
                            try {
                                startActivity(targetIntent)
                                result.success(true)
                                return@setMethodCallHandler
                            } catch (_: Throwable) {
                                // 指定播放器未安装，回退到系统选择器
                            }
                        }
                        val chooser = Intent.createChooser(baseIntent, "选择外部播放器打开: $title").apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(chooser)
                        result.success(true)
                    } catch (e: Throwable) {
                        Log.w(TAG, "唤起外部播放器失败: ${e.message}")
                        result.success(false)
                    }
                }
                "checkAllFilesAccess" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        result.success(Environment.isExternalStorageManager())
                    } else {
                        result.success(true)
                    }
                }
                "requestAllFilesAccess" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        try {
                            val intent = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION).apply {
                                data = Uri.parse("package:$packageName")
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Throwable) {
                            try {
                                val intent = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
                                startActivity(intent)
                                result.success(true)
                            } catch (e: Throwable) {
                                result.success(false)
                            }
                        }
                    } else {
                        result.success(true)
                    }
                }
                "getKeepAliveStatus" -> {
                    result.success(ShizukuKeepAliveManager.getKeepAliveStatus(this))
                }
                "applyShizukuKeepAlive" -> {
                    val silent = call.argument<Boolean>("silent") ?: false
                    thread(isDaemon = true, name = "ShizukuKeepAliveThread") {
                        val res = ShizukuKeepAliveManager.applyPrivilegedKeepAlive(this, silent = silent)
                        val ip = try {
                            Openlistlib.getOutboundIPString() ?: "127.0.0.1"
                        } catch (_: Throwable) {
                            "127.0.0.1"
                        }
                        Handler(Looper.getMainLooper()).post {
                            if (res["success"] == true) {
                                startKeepAliveService(5244, ip)
                            }
                            result.success(res)
                        }
                    }
                }
                "requestIgnoreBatteryOptimizations" -> {
                    val ok = ShizukuKeepAliveManager.requestIgnoreBatteryOptimizations(this)
                    result.success(ok)
                }
                "openShizukuApp" -> {
                    val ok = ShizukuKeepAliveManager.openShizukuApp(this)
                    result.success(ok)
                }
                "decodeTextBytes" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val charsetArg = call.argument<String>("charset") ?: "auto"
                    if (bytes == null) {
                        result.success(mapOf("text" to "", "charset" to "UTF-8"))
                        return@setMethodCallHandler
                    }
                    try {
                        val decoded = decodeBytesSmart(bytes, charsetArg)
                        result.success(decoded)
                    } catch (e: Throwable) {
                        val fallback = String(bytes, Charsets.UTF_8)
                        result.success(mapOf("text" to fallback, "charset" to "UTF-8"))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    /**
     * 智能识别文本字节流编码（支持 UTF-8 / GB18030(GBK/GB2312) / UTF-16LE / UTF-16BE / Big5）
     */
    private fun decodeBytesSmart(bytes: ByteArray, preferredCharset: String): Map<String, String> {
        if (bytes.isEmpty()) {
            return mapOf("text" to "", "charset" to "UTF-8")
        }

        // 1. 如果用户手动指定了具体编码
        if (preferredCharset.isNotEmpty() && !preferredCharset.equals("auto", ignoreCase = true)) {
            return try {
                var offset = 0
                if (preferredCharset.startsWith("UTF-8", ignoreCase = true) &&
                    bytes.size >= 3 &&
                    bytes[0] == 0xEF.toByte() && bytes[1] == 0xBB.toByte() && bytes[2] == 0xBF.toByte()
                ) {
                    offset = 3
                } else if (preferredCharset.equals("UTF-16LE", ignoreCase = true) &&
                    bytes.size >= 2 &&
                    bytes[0] == 0xFF.toByte() && bytes[1] == 0xFE.toByte()
                ) {
                    offset = 2
                } else if (preferredCharset.equals("UTF-16BE", ignoreCase = true) &&
                    bytes.size >= 2 &&
                    bytes[0] == 0xFE.toByte() && bytes[1] == 0xFF.toByte()
                ) {
                    offset = 2
                }
                val cs = Charset.forName(preferredCharset)
                val text = String(bytes, offset, bytes.size - offset, cs)
                mapOf("text" to text, "charset" to preferredCharset)
            } catch (_: Throwable) {
                mapOf("text" to String(bytes, Charsets.UTF_8), "charset" to "UTF-8")
            }
        }

        // 2. 自动检测 BOM (Byte Order Mark)
        if (bytes.size >= 3 &&
            bytes[0] == 0xEF.toByte() &&
            bytes[1] == 0xBB.toByte() &&
            bytes[2] == 0xBF.toByte()
        ) {
            val validLen = trimIncompleteUtf8Tail(bytes, 3)
            val text = String(bytes, 3, validLen - 3, Charsets.UTF_8)
            return mapOf("text" to text, "charset" to "UTF-8")
        }
        if (bytes.size >= 2 &&
            bytes[0] == 0xFF.toByte() &&
            bytes[1] == 0xFE.toByte()
        ) {
            val len = (bytes.size - 2) and 1.inv()
            val text = String(bytes, 2, len, Charsets.UTF_16LE)
            return mapOf("text" to text, "charset" to "UTF-16LE")
        }
        if (bytes.size >= 2 &&
            bytes[0] == 0xFE.toByte() &&
            bytes[1] == 0xFF.toByte()
        ) {
            val len = (bytes.size - 2) and 1.inv()
            val text = String(bytes, 2, len, Charsets.UTF_16BE)
            return mapOf("text" to text, "charset" to "UTF-16BE")
        }

        // 3. 严格校验是否为合法的 UTF-8（自动剔除末尾可能因 Range 截断的半个多字节字符）
        val validUtf8Len = trimIncompleteUtf8Tail(bytes, 0)
        try {
            val decoder = Charsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
            val charBuf = decoder.decode(ByteBuffer.wrap(bytes, 0, validUtf8Len))
            return mapOf("text" to charBuf.toString(), "charset" to "UTF-8")
        } catch (_: Throwable) {
            // 非合法 UTF-8，继续往下走中文 GB18030 / GBK 解码
        }

        // 4. 使用 GB18030 解码（完美兼容简体中文 GBK / GB2312 / ANSI 编码的 TXT 文件）
        return try {
            val gbCharset = Charset.forName("GB18030")
            val text = String(bytes, 0, bytes.size, gbCharset)
            mapOf("text" to text, "charset" to "GBK")
        } catch (_: Throwable) {
            mapOf("text" to String(bytes, Charsets.UTF_8), "charset" to "UTF-8")
        }
    }

    /**
     * 剔除因 HTTP Range 分片截断在末尾的半个 UTF-8 多字节序列（最多 3 字节）
     */
    private fun trimIncompleteUtf8Tail(bytes: ByteArray, startOffset: Int): Int {
        val size = bytes.size
        if (size <= startOffset) return size

        var i = size - 1
        var continuationCount = 0
        while (i >= startOffset && continuationCount < 3) {
            val b = bytes[i].toInt() and 0xFF
            if ((b and 0xC0) == 0x80) {
                // UTF-8 续字节 10xxxxxx
                continuationCount++
                i--
            } else {
                // 遇到首字节
                val expectedTotal = when {
                    (b and 0x80) == 0x00 -> 1
                    (b and 0xE0) == 0xC0 -> 2
                    (b and 0xF0) == 0xE0 -> 3
                    (b and 0xF8) == 0xF0 -> 4
                    else -> 1
                }
                val actualBytes = continuationCount + 1
                return if (actualBytes < expectedTotal) {
                    // 末尾这个多字节字符被截断了，裁掉它
                    i
                } else {
                    size
                }
            }
        }
        return size
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_FILE_REQUEST_CODE) {
            val callback = pendingPickFileResult
            pendingPickFileResult = null
            if (callback == null) return

            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                callback.success(null)
                return
            }

            val uri = data.data!!
            thread(isDaemon = true, name = "FilePickerCopyThread") {
                try {
                    var displayName = "uploaded_file_${System.currentTimeMillis()}"
                    var fileSize = 0L
                    contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                        if (cursor.moveToFirst()) {
                            val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                            if (nameIdx != -1) {
                                val n = cursor.getString(nameIdx)
                                if (!n.isNullOrBlank()) displayName = n
                            }
                            val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                            if (sizeIdx != -1 && !cursor.isNull(sizeIdx)) {
                                fileSize = cursor.getLong(sizeIdx)
                            }
                        }
                    }

                    val tempDir = File(context.cacheDir, "upload_staging")
                    if (!tempDir.exists()) tempDir.mkdirs()
                    val destFile = File(tempDir, displayName)
                    contentResolver.openInputStream(uri)?.use { input ->
                        FileOutputStream(destFile).use { output ->
                            input.copyTo(output)
                        }
                    }
                    if (fileSize <= 0L && destFile.exists()) {
                        fileSize = destFile.length()
                    }

                    Handler(Looper.getMainLooper()).post {
                        callback.success(
                            mapOf(
                                "path" to destFile.absolutePath,
                                "name" to displayName,
                                "size" to fileSize
                            )
                        )
                    }
                } catch (e: Throwable) {
                    Handler(Looper.getMainLooper()).post {
                        callback.error("READ_FILE_FAILED", e.message, null)
                    }
                }
            }
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        try {
            Openlistlib.forceDBSync()
        } catch (_: Throwable) {}
    }
}

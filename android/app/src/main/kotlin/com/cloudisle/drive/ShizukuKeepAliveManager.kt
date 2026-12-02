package com.cloudisle.drive

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Binder
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Parcel
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import moe.shizuku.api.BinderContainer
import kotlin.concurrent.thread

/**
 * Shizuku + 系统级多维后台保活管理器
 * 严格遵循 Shizuku v12/v13 IShizukuService & IShizukuApplication AIDL 协议
 */
object ShizukuKeepAliveManager {
    private const val TAG = "ShizukuKeepAlive"
    const val SHIZUKU_PACKAGE = "moe.shizuku.privileged.api"
    private const val SHIZUKU_PERMISSION = "moe.shizuku.manager.permission.API_V23"
    private const val SHIZUKU_DESCRIPTOR = "moe.shizuku.server.IShizukuService"
    private const val APPLICATION_DESCRIPTOR = "moe.shizuku.server.IShizukuApplication"
    private const val REMOTE_PROCESS_DESCRIPTOR = "moe.shizuku.server.IRemoteProcess"

    // AIDL 编译规则：方法声明 `= N` 实际事务码为 IBinder.FIRST_CALL_TRANSACTION (1) + N；
    // 未显式指定 ID 的方法按声明顺序从 FIRST_CALL_TRANSACTION + 0 递增。
    private const val FIRST = IBinder.FIRST_CALL_TRANSACTION

    // IShizukuService.aidl 显式 Transaction ID
    private const val TRANSACTION_getVersion = FIRST + 2
    private const val TRANSACTION_getUid = FIRST + 3
    private const val TRANSACTION_checkPermission = FIRST + 4
    private const val TRANSACTION_newProcess = FIRST + 7
    private const val TRANSACTION_attachApplication_v12 = FIRST + 13
    private const val TRANSACTION_requestPermission = FIRST + 14
    private const val TRANSACTION_checkSelfPermission = FIRST + 15
    private const val TRANSACTION_shouldShowRequestPermissionRationale = FIRST + 16
    private const val TRANSACTION_attachApplication_v13 = FIRST + 17

    // IShizukuApplication.aidl 显式 Transaction ID (bindApplication = 1, dispatchRequestPermissionResult = 2)
    private const val TRANSACTION_bindApplication = FIRST + 1
    private const val TRANSACTION_dispatchRequestPermissionResult = FIRST + 2

    // IRemoteProcess.aidl 顺序 Transaction ID (getOutputStream=0, getInputStream=1, getErrorStream=2, waitFor=3, exitValue=4, destroy=5)
    private const val TRANSACTION_waitFor = FIRST + 3
    private const val TRANSACTION_exitValue = FIRST + 4
    private const val TRANSACTION_destroy = FIRST + 5

    // attachApplication Bundle Keys
    private const val ATTACH_API_VERSION = "shizuku:attach-api-version"
    private const val ATTACH_PACKAGE_NAME = "shizuku:attach-package-name"
    private const val BIND_REPLY_UID = "shizuku:attach-reply-uid"
    private const val BIND_REPLY_VERSION = "shizuku:attach-reply-version"
    private const val BIND_REPLY_PERMISSION_GRANTED = "shizuku:attach-reply-permission-granted"
    private const val REQUEST_PERMISSION_REPLY_ALLOWED = "shizuku:request-permission-reply-allowed"

    @Volatile
    private var appContext: Context? = null

    @Volatile
    private var shizukuBinder: IBinder? = null

    @Volatile
    private var isApplicationAttached: Boolean = false

    @Volatile
    private var cachedPermissionGranted: Boolean = false

    @Volatile
    private var isKeepAliveApplied: Boolean = false

    /**
     * 供 Shizuku Server 回调的客户端 IShizukuApplication Stub
     */
    private val shizukuApplicationBinder = object : Binder() {
        override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
            return when (code) {
                TRANSACTION_bindApplication -> {
                    try {
                        data.enforceInterface(APPLICATION_DESCRIPTOR)
                        val bundle = if (data.readInt() != 0) {
                            Bundle.CREATOR.createFromParcel(data)
                        } else null
                        if (bundle != null) {
                            isApplicationAttached = true
                            cachedPermissionGranted = bundle.getBoolean(BIND_REPLY_PERMISSION_GRANTED, false)
                            val serverUid = bundle.getInt(BIND_REPLY_UID, -1)
                            Log.d(TAG, "Shizuku bindApplication success: uid=$serverUid, granted=$cachedPermissionGranted")
                        }
                    } catch (e: Throwable) {
                        Log.w(TAG, "onTransact bindApplication error: ${e.message}")
                    }
                    true
                }
                TRANSACTION_dispatchRequestPermissionResult -> {
                    try {
                        data.enforceInterface(APPLICATION_DESCRIPTOR)
                        val requestCode = data.readInt()
                        val bundle = if (data.readInt() != 0) {
                            Bundle.CREATOR.createFromParcel(data)
                        } else null
                        val allowed = bundle?.getBoolean(REQUEST_PERMISSION_REPLY_ALLOWED, false) == true
                        cachedPermissionGranted = allowed
                        Log.d(TAG, "Shizuku permission result: code=$requestCode, allowed=$allowed")
                        if (allowed) {
                            MainActivity.addLog("[SYSTEM] 已获得 Shizuku 授权，正在自动激活系统级特权保活...")
                            val ctx = appContext
                            if (ctx != null) {
                                thread(isDaemon = true, name = "ShizukuAutoApply") {
                                    val res = applyPrivilegedKeepAlive(ctx, silent = true)
                                    if (res["success"] == true) {
                                        val ip = try {
                                            openlistlib.Openlistlib.getOutboundIPString() ?: "127.0.0.1"
                                        } catch (_: Throwable) {
                                            "127.0.0.1"
                                        }
                                        MainActivity.startKeepAliveService(ctx, 5244, ip)
                                    }
                                }
                            }
                        }
                    } catch (e: Throwable) {
                        Log.w(TAG, "onTransact dispatchRequestPermissionResult error: ${e.message}")
                    }
                    true
                }
                INTERFACE_TRANSACTION -> {
                    reply?.writeString(APPLICATION_DESCRIPTOR)
                    true
                }
                else -> super.onTransact(code, data, reply, flags)
            }
        }
    }

    fun initContext(context: Context) {
        appContext = context.applicationContext ?: context
    }

    fun getBinder(): IBinder? = shizukuBinder

    fun onBinderReceived(binder: IBinder, context: Context?) {
        if (context != null) {
            initContext(context)
        }
        shizukuBinder = binder
        isApplicationAttached = false
        try {
            binder.linkToDeath({
                shizukuBinder = null
                isApplicationAttached = false
                cachedPermissionGranted = false
                isKeepAliveApplied = false
            }, 0)
        } catch (_: Throwable) {}

        attachApplicationToServer(binder)
    }

    /**
     * 向 Shizuku Server 注册当前客户端进程 (必须在调用 checkSelfPermission / requestPermission 前完成)
     */
    private fun attachApplicationToServer(binder: IBinder): Boolean {
        val pkg = appContext?.packageName ?: "com.cloudisle.drive"

        // 优先使用 Shizuku v13 标准协议 (Transaction 17: attachApplication(IShizukuApplication, Bundle))
        val dataV13 = Parcel.obtain()
        val replyV13 = Parcel.obtain()
        try {
            val args = Bundle().apply {
                putString(ATTACH_PACKAGE_NAME, pkg)
                putInt(ATTACH_API_VERSION, 13)
            }
            dataV13.writeInterfaceToken(SHIZUKU_DESCRIPTOR)
            dataV13.writeStrongBinder(shizukuApplicationBinder)
            dataV13.writeInt(1)
            args.writeToParcel(dataV13, 0)
            if (binder.transact(TRANSACTION_attachApplication_v13, dataV13, replyV13, 0)) {
                replyV13.readException()
                isApplicationAttached = true
                return true
            }
        } catch (e: Throwable) {
            Log.d(TAG, "attachApplication v13 fallback: ${e.message}")
        } finally {
            dataV13.recycle()
            replyV13.recycle()
        }

        // 兼容 Shizuku v11/v12 协议 (Transaction 13: attachApplication(IShizukuApplication, String))
        val dataV12 = Parcel.obtain()
        val replyV12 = Parcel.obtain()
        return try {
            dataV12.writeInterfaceToken(SHIZUKU_DESCRIPTOR)
            dataV12.writeStrongBinder(shizukuApplicationBinder)
            dataV12.writeString(pkg)
            val ok = binder.transact(TRANSACTION_attachApplication_v12, dataV12, replyV12, 0)
            if (ok) {
                replyV12.readException()
                isApplicationAttached = true
            }
            ok
        } catch (e: Throwable) {
            Log.w(TAG, "attachApplication v12 failed: ${e.message}")
            false
        } finally {
            dataV12.recycle()
            replyV12.recycle()
        }
    }

    /**
     * 检查手机是否安装了 Shizuku
     */
    fun isShizukuInstalled(context: Context): Boolean {
        initContext(context)
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(
                    SHIZUKU_PACKAGE,
                    PackageManager.PackageInfoFlags.of(0)
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(SHIZUKU_PACKAGE, 0)
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    /**
     * 尝试主动唤醒与 Shizuku Manager / Provider 的 Binder 握手
     */
    fun tryRequestBinderFromManager(context: Context) {
        initContext(context)
        val current = shizukuBinder
        if (current != null && current.pingBinder()) {
            if (!isApplicationAttached) {
                attachApplicationToServer(current)
            }
            return
        }

        // 触发本应用 ShizukuProvider 初始化并读取已缓存的 Binder
        // （Shizuku 服务端会在本应用进程启动时主动调用 ShizukuProvider.call("sendBinder") 下发 Binder）
        try {
            val selfUri = Uri.parse("content://${context.packageName}.shizuku")
            val res = context.contentResolver.call(selfUri, "getBinder", null, Bundle())
            if (res != null) {
                res.classLoader = BinderContainer::class.java.classLoader
                @Suppress("DEPRECATION")
                val container = res.getParcelable<BinderContainer>("moe.shizuku.privileged.api.intent.extra.BINDER")
                val b = container?.binder
                if (b != null && b.pingBinder()) {
                    onBinderReceived(b, context)
                }
            }
        } catch (_: Throwable) {}
    }

    fun isBinderAlive(): Boolean {
        return shizukuBinder?.pingBinder() == true
    }

    /**
     * 检查当前应用是否已获得 Shizuku 授权
     */
    fun hasShizukuPermission(context: Context? = appContext): Boolean {
        val binder = shizukuBinder ?: return false
        if (!binder.pingBinder()) return false
        if (!isApplicationAttached) {
            attachApplicationToServer(binder)
        }

        // 1. 优先使用 bindApplication 回调的授权状态缓存
        if (cachedPermissionGranted) return true

        // 2. 调用 IShizukuService.checkSelfPermission() (Transaction 15)
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        try {
            data.writeInterfaceToken(SHIZUKU_DESCRIPTOR)
            if (binder.transact(TRANSACTION_checkSelfPermission, data, reply, 0)) {
                reply.readException()
                val granted = reply.readInt() != 0
                cachedPermissionGranted = granted
                return granted
            }
        } catch (e: Throwable) {
            Log.d(TAG, "checkSelfPermission fallback: ${e.message}")
        } finally {
            data.recycle()
            reply.recycle()
        }

        // 3. 兜底使用 PackageManager 检查
        if (context != null) {
            return try {
                context.checkSelfPermission(SHIZUKU_PERMISSION) == PackageManager.PERMISSION_GRANTED
            } catch (_: Throwable) {
                false
            }
        }
        return false
    }

    /**
     * 请求 Shizuku 授权；如果 Binder 已就绪则直接弹出 Shizuku 系统的原生授权弹窗
     */
    fun requestShizukuPermissionOrOpenApp(context: Context): Boolean {
        tryRequestBinderFromManager(context)
        var binder = shizukuBinder
        if (binder == null || !binder.pingBinder()) {
            // 仅在用户主动点击授权时发送 REQUEST_BINDER 广播并短暂等待回调
            try {
                val intent = Intent("rikka.shizuku.intent.action.REQUEST_BINDER").apply {
                    setPackage(SHIZUKU_PACKAGE)
                    putExtra("binder", BinderContainer(shizukuApplicationBinder))
                    putExtra("packageName", context.packageName)
                }
                context.sendBroadcast(intent)
                Thread.sleep(250)
            } catch (_: Throwable) {}
            binder = shizukuBinder
        }

        if (binder != null && binder.pingBinder()) {
            if (!isApplicationAttached) {
                attachApplicationToServer(binder)
            }
            val data = Parcel.obtain()
            val reply = Parcel.obtain()
            try {
                data.writeInterfaceToken(SHIZUKU_DESCRIPTOR)
                data.writeInt(5244)
                val ok = binder.transact(TRANSACTION_requestPermission, data, reply, 0)
                if (ok) {
                    reply.readException()
                    return true
                }
            } catch (e: Throwable) {
                Log.w(TAG, "requestPermission error: ${e.message}")
            } finally {
                data.recycle()
                reply.recycle()
            }
        }
        return openShizukuApp(context)
    }

    fun openShizukuApp(context: Context): Boolean {
        return try {
            val launchIntent = context.packageManager.getLaunchIntentForPackage(SHIZUKU_PACKAGE)
            if (launchIntent != null) {
                launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(launchIntent)
                true
            } else {
                false
            }
        } catch (_: Throwable) {
            false
        }
    }

    /**
     * 通过 Shizuku 远程进程接口执行特权 Shell 命令
     */
    private fun execShizukuCommand(cmd: String): Boolean {
        val binder = shizukuBinder ?: return false
        if (!binder.pingBinder()) return false
        if (!isApplicationAttached) {
            attachApplicationToServer(binder)
        }

        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        try {
            data.writeInterfaceToken(SHIZUKU_DESCRIPTOR)
            data.writeStringArray(arrayOf("sh", "-c", cmd))
            data.writeStringArray(null)
            data.writeString(null)
            val ok = binder.transact(TRANSACTION_newProcess, data, reply, 0)
            if (!ok) return false
            reply.readException()
            val remoteProcessBinder = reply.readStrongBinder() ?: return false

            val waitData = Parcel.obtain()
            val waitReply = Parcel.obtain()
            try {
                waitData.writeInterfaceToken(REMOTE_PROCESS_DESCRIPTOR)
                remoteProcessBinder.transact(TRANSACTION_waitFor, waitData, waitReply, 0)
                waitReply.readException()
                val exitCode = waitReply.readInt()
                return exitCode == 0
            } finally {
                waitData.recycle()
                waitReply.recycle()
                val destroyData = Parcel.obtain()
                val destroyReply = Parcel.obtain()
                try {
                    destroyData.writeInterfaceToken(REMOTE_PROCESS_DESCRIPTOR)
                    remoteProcessBinder.transact(TRANSACTION_destroy, destroyData, destroyReply, 0)
                } catch (_: Throwable) {
                } finally {
                    destroyData.recycle()
                    destroyReply.recycle()
                }
            }
        } catch (e: Throwable) {
            Log.w(TAG, "execShizukuCommand failed: ${e.message}")
            return false
        } finally {
            data.recycle()
            reply.recycle()
        }
    }

    /**
     * 如果设备具备 Root (su) 权限，支持作为特权保活的第二通道
     */
    private fun execRootCommand(cmd: String): Boolean {
        return try {
            val proc = Runtime.getRuntime().exec(arrayOf("su", "-c", cmd))
            proc.waitFor() == 0
        } catch (_: Throwable) {
            false
        }
    }

    /**
     * 一键执行特权级后台保活（优先通过 Shizuku ADB/Root 通道，其次尝试 Root su 通道）
     * @param silent 为 true 时仅在已获得 Shizuku 授权前提下静默注入命令，绝不弹出任何授权框或跳转外部应用
     */
    fun applyPrivilegedKeepAlive(context: Context, silent: Boolean = false): Map<String, Any> {
        tryRequestBinderFromManager(context)
        val pkg = context.packageName
        val commands = listOf(
            "dumpsys deviceidle whitelist +$pkg",
            "cmd appops set $pkg RUN_IN_BACKGROUND allow",
            "cmd appops set $pkg RUN_ANY_IN_BACKGROUND allow",
            "cmd appops set $pkg WAKE_LOCK allow",
            "cmd appops set $pkg START_FOREGROUND allow",
            "cmd appops set $pkg MANAGE_EXTERNAL_STORAGE allow",
            "am set-standby-bucket $pkg active",
            "cmd activity set-inactive $pkg false",
            "true"
        )
        val combinedCmd = commands.joinToString(" ; ")

        // 1. 尝试通过 Shizuku 执行
        if (isBinderAlive() && hasShizukuPermission(context)) {
            val ok = execShizukuCommand(combinedCmd)
            if (ok) {
                isKeepAliveApplied = true
                MainActivity.addLog("[SYSTEM] Shizuku 特权保活已激活：已加入 Doze 白名单、解除后台冻结并锁定 ACTIVE 待机桶")
                return mapOf(
                    "success" to true,
                    "channel" to "Shizuku",
                    "message" to "已通过 Shizuku 激活系统级防杀保活与全盘访问特权"
                )
            }
        }

        // 启动时静默自动注入模式：若 Shizuku 未就绪或未授权，直接静默退出，绝不调用 su 或拉起 Shizuku 授权页
        if (silent) {
            return mapOf(
                "success" to false,
                "channel" to "SilentSkipped",
                "message" to "静默保活跳过：尚未满足 Shizuku 静默执行条件"
            )
        }

        // 2. 尝试通过 Root (su) 兜底执行（仅在用户主动点击激活按钮时尝试）
        val rootOk = execRootCommand(combinedCmd)
        if (rootOk) {
            isKeepAliveApplied = true
            MainActivity.addLog("[SYSTEM] Root (su) 特权保活已激活：已加入 Doze 白名单并解除后台限制")
            return mapOf(
                "success" to true,
                "channel" to "Root",
                "message" to "已通过 Root 权限激活系统级防杀保活"
            )
        }

        // 3. 如果安装了 Shizuku 但尚未授权或未绑定（仅在用户主动点击激活按钮时请求授权或打开应用）
        val installed = isShizukuInstalled(context)
        if (installed) {
            val dialogRequested = requestShizukuPermissionOrOpenApp(context)
            return mapOf(
                "success" to false,
                "channel" to "ShizukuPending",
                "message" to if (dialogRequested && isBinderAlive()) {
                    "已唤起 Shizuku 授权弹窗，点击「允许」后将自动激活系统级特权保活"
                } else {
                    "请确保 Shizuku 服务正在运行并在应用列表中勾选授权 CloudIsle，然后再次点击激活"
                }
            )
        }

        return mapOf(
            "success" to false,
            "channel" to "None",
            "message" to "未检测到运行中的 Shizuku 或 Root 权限，请先安装并启动 Shizuku，或使用下方「系统电池优化白名单」"
        )
    }

    /**
     * 检查是否已加入系统原生的忽略电池优化白名单
     */
    fun isIgnoringBatteryOptimizations(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            pm?.isIgnoringBatteryOptimizations(context.packageName) == true
        } else {
            true
        }
    }

    /**
     * 一键弹出系统「忽略电池优化」白名单授权框
     */
    fun requestIgnoreBatteryOptimizations(activity: Activity): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return try {
            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:${activity.packageName}")
            }
            activity.startActivity(intent)
            true
        } catch (_: Throwable) {
            try {
                val fallback = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                activity.startActivity(fallback)
                true
            } catch (_: Throwable) {
                false
            }
        }
    }

    fun getKeepAliveStatus(context: Context): Map<String, Any> {
        tryRequestBinderFromManager(context)
        val installed = isShizukuInstalled(context)
        val binderAlive = isBinderAlive()
        val hasPerm = binderAlive && hasShizukuPermission(context)
        val batteryIgnored = isIgnoringBatteryOptimizations(context)

        return mapOf(
            "shizukuInstalled" to installed,
            "shizukuRunning" to binderAlive,
            "shizukuAuthorized" to hasPerm,
            "keepAliveApplied" to isKeepAliveApplied,
            "batteryOptimizationIgnored" to batteryIgnored
        )
    }
}

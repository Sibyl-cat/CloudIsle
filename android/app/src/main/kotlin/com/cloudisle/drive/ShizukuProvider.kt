package com.cloudisle.drive

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import android.os.Bundle
import android.os.IBinder
import android.util.Log
import moe.shizuku.api.BinderContainer

/**
 * 接收 Shizuku 服务端下发的特权 IBinder (严格遵循 Shizuku V3 ContentProvider 协议)
 */
class ShizukuProvider : ContentProvider() {
    companion object {
        private const val TAG = "ShizukuProvider"
        private const val METHOD_SEND_BINDER = "sendBinder"
        private const val METHOD_GET_BINDER = "getBinder"
        private const val EXTRA_BINDER = "moe.shizuku.privileged.api.intent.extra.BINDER"
    }

    override fun onCreate(): Boolean {
        context?.let { ShizukuKeepAliveManager.initContext(it) }
        return true
    }

    override fun call(method: String, arg: String?, extras: Bundle?): Bundle? {
        if (extras == null) return null
        extras.classLoader = BinderContainer::class.java.classLoader

        return when (method) {
            METHOD_SEND_BINDER -> {
                handleSendBinder(extras)
                Bundle()
            }
            METHOD_GET_BINDER -> {
                val reply = Bundle()
                val binder = ShizukuKeepAliveManager.getBinder()
                if (binder != null && binder.pingBinder()) {
                    reply.putParcelable(EXTRA_BINDER, BinderContainer(binder))
                }
                reply
            }
            else -> null
        }
    }

    private fun handleSendBinder(extras: Bundle) {
        try {
            var binder: IBinder? = null
            @Suppress("DEPRECATION")
            val container = extras.getParcelable<BinderContainer>(EXTRA_BINDER)
            if (container?.binder != null) {
                binder = container.binder
            }
            if (binder == null) {
                binder = extras.getBinder(EXTRA_BINDER)
            }
            if (binder != null && binder.pingBinder()) {
                ShizukuKeepAliveManager.onBinderReceived(binder, context)
                MainActivity.addLog("[SYSTEM] 已成功接收并绑定 Shizuku 特权服务 Binder")
            }
        } catch (e: Throwable) {
            Log.w(TAG, "解析 Shizuku Binder 异常: ${e.message}", e)
        }
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?
    ): Cursor? = null

    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int = 0
}

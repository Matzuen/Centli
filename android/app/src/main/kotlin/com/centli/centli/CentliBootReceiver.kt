package com.centli.centli

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * 开机 / 应用更新 / 一次性补救闹钟触发时，把通知监听的绑定补回来。
 *
 * 注意：这里**不再**拉起前台服务——保活由 [CentliResurrect] 的周期任务负责。
 */
class CentliBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action !in setOf(
                Intent.ACTION_BOOT_COMPLETED,
                Intent.ACTION_MY_PACKAGE_REPLACED,
                "android.intent.action.QUICKBOOT_POWERON",
                "com.htc.intent.action.QUICKBOOT_POWERON",
                ACTION_WATCHDOG,
            )
        ) return
        if (!CentliNotificationListener.isAutoCaptureEnabled(context) ||
            !CentliNotificationListener.isNotificationAccessGranted(context)
        ) return
        try {
            CentliNotificationListener.recoverBinding(context)
            MainActivity.flushCaptureQueueNatively(context)
            CentliResurrect.schedule(context)
        } catch (e: Exception) {
            Log.w(TAG, "boot revive failed", e)
        }
    }

    companion object {
        private const val TAG = "CentliBootReceiver"
        val ACTION_WATCHDOG: String
            get() = "${BuildConfig.APPLICATION_ID}.CAPTURE_WATCHDOG"
    }
}

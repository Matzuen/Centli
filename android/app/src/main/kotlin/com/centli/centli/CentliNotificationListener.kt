package com.centli.centli

import android.app.Notification
import android.content.Context
import android.content.SharedPreferences
import android.database.sqlite.SQLiteDatabase
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.content.ComponentName
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.text.TextUtils
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Captures payment-style notifications and forwards them to Flutter via
 * [MainActivity] MethodChannel. When the Flutter engine is not ready,
 * payloads are queued in SharedPreferences and flushed on next attach.
 */
class CentliNotificationListener : NotificationListenerService() {

    override fun onCreate() {
        super.onCreate()
        // Process may start from NLS bind with no Activity — schedule heartbeat.
        if (isAutoCaptureEnabled(this)) {
            CentliResurrect.ensureAlive(this)
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        instance = this
        connected = true
        recovering = false
        cancelRebindRetries()
        recordStatus(this, reason = "connected", disconnected = false)
        Log.i(TAG, "onListenerConnected")
        publishStatus(this)
        if (isAutoCaptureEnabled(this)) {
            CentliResurrect.ensureAlive(this)
        }
        // 进程被杀后重绑：队列里可能还有 Flutter 未处理的通知，用 native 立刻落库。
        try {
            MainActivity.flushCaptureQueueNatively(this)
        } catch (e: Exception) {
            Log.w(TAG, "flush queue on connect failed", e)
        }
        // 刚退出 App / 断绑窗口内来的支付通知可能已错过 onNotificationPosted；
        // 重连后扫一遍状态栏里最近的监听包通知做补漏（入库侧有 dedupe）。
        try {
            catchUpRecentNotifications()
        } catch (e: Exception) {
            Log.w(TAG, "catch-up failed", e)
        }
    }

    override fun onListenerDisconnected() {
        connected = false
        instance = null
        Log.w(TAG, "onListenerDisconnected")
        recordStatus(this, reason = "system_unbind", disconnected = true)
        // 只走 recoverBinding 一条路径，避免与 requestRebind + scheduleRetry 叠加重试导致偶发绑失败。
        if (isAutoCaptureEnabled(this)) {
            recovering = true
            publishStatus(this)
            recoverBinding(applicationContext)
            CentliResurrect.ensureAlive(this)
        } else {
            recovering = false
            publishStatus(this)
        }
        super.onListenerDisconnected()
    }

    override fun onDestroy() {
        if (instance === this) {
            instance = null
            connected = false
        }
        // 服务被拆时再排一次短补救（划掉后台常见）；状态对 Flutter/磁贴可见。
        if (isAutoCaptureEnabled(applicationContext)) {
            recordStatus(applicationContext, reason = "service_destroy", disconnected = true)
            recovering = true
            publishStatus(applicationContext)
            CentliResurrect.scheduleRetry(applicationContext, delayMs = 2_000L)
            recoverBinding(applicationContext)
        } else {
            recordStatus(applicationContext, reason = "service_destroy", disconnected = true)
            recovering = false
            publishStatus(applicationContext)
        }
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        recordNotificationCallback(this)
        handlePosted(sbn, fromCatchUp = false)
    }

    /**
     * 重连后补漏：状态栏里仍在的、近 [CATCH_UP_WINDOW_MS] 内、属于监听包的通知。
     * 断绑窗口内来的支付通知往往只存在于 active 列表，不会再走 posted 回调。
     */
    private fun catchUpRecentNotifications() {
        if (!isAutoCaptureEnabled(this)) return
        val cutoff = System.currentTimeMillis() - CATCH_UP_WINDOW_MS
        val active = try {
            activeNotifications ?: return
        } catch (e: Exception) {
            Log.w(TAG, "activeNotifications unavailable", e)
            return
        }
        var n = 0
        for (sbn in active) {
            val pkg = sbn.packageName ?: continue
            if (!isWatchedPackage(this, pkg)) continue
            val whenMs = sbn.notification?.`when`?.takeIf { it > 0 }
                ?: sbn.postTime.takeIf { it > 0 }
                ?: 0L
            if (whenMs > 0 && whenMs < cutoff) continue
            handlePosted(sbn, fromCatchUp = true)
            n++
        }
        if (n > 0) Log.i(TAG, "catch-up processed $n active notification(s)")
    }

    private fun handlePosted(sbn: StatusBarNotification, fromCatchUp: Boolean) {
        handlePostedInner(sbn, fromCatchUp = fromCatchUp, seenKeys = HashSet())
    }

    /**
     * 抽全 extras（含 MessagingStyle / 分组子项），避免荣耀折叠通知只剩摘要、
     * 或金额只在 bigText / messages 里时漏抓。
     */
    private fun handlePostedInner(
        sbn: StatusBarNotification,
        fromCatchUp: Boolean,
        seenKeys: MutableSet<String>,
    ) {
        val key = sbn.key
        if (key != null && !seenKeys.add(key)) return

        val pkg = sbn.packageName ?: return
        val notification = sbn.notification
        val extras = notification?.extras
        val title = extractNotificationTitle(notification, extras)

        if (!isAutoCaptureEnabled(this)) {
            if (!fromCatchUp) recordDrop(this, pkg, title, "disabled")
            return
        }
        if (!isWatchedPackage(this, pkg)) {
            if (!fromCatchUp) recordDrop(this, pkg, title, "not_watched")
            return
        }

        val text = extractNotificationText(notification, extras)
        val isGroupSummary = ((notification?.flags ?: 0) and Notification.FLAG_GROUP_SUMMARY) != 0
        val groupKey = sbn.groupKey?.takeIf { it.isNotBlank() }

        if (title.isBlank() && text.isBlank()) {
            // 分组摘要本身常无正文：继续扫同组子通知，不直接记 blank。
            if (!isGroupSummary) {
                if (!fromCatchUp) recordDrop(this, pkg, title, "blank")
            }
        } else if (isRecentContentDuplicate(pkg, title, text)) {
            if (!fromCatchUp) recordDrop(this, pkg, title, "dup_content")
        } else {
            val whenMs = notification?.`when`?.takeIf { it > 0 }
                ?: sbn.postTime.takeIf { it > 0 }
                ?: System.currentTimeMillis()
            val channelId = notification?.channelId
            val payload = hashMapOf<String, Any?>(
                "pkg" to pkg,
                "title" to title,
                "text" to text,
                "when" to whenMs,
                "key" to key,
                "channelId" to channelId,
                "catchUp" to fromCatchUp,
                "groupKey" to groupKey,
                "groupSummary" to isGroupSummary,
            )
            // Do NOT call ensureAlive/ensureRebind here — thrashing requestRebind
            // on every post can make OEMs drop the binding.
            MainActivity.emitNotificationCapture(this, payload)
        }

        // 荣耀/MagicOS 折叠通知：摘要先到或仅摘要有回调；补扫同组子项。
        if (groupKey != null) {
            expandGroupedSiblings(pkg, groupKey, fromCatchUp, seenKeys)
        }
    }

    private fun extractNotificationTitle(
        notification: Notification?,
        extras: android.os.Bundle?,
    ): String {
        if (extras == null) {
            return notification?.tickerText?.toString()?.trim().orEmpty()
        }
        return listOfNotNull(
            extras.getCharSequence(Notification.EXTRA_TITLE)?.toString(),
            extras.getCharSequence(Notification.EXTRA_TITLE_BIG)?.toString(),
            extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)?.toString(),
        ).firstOrNull { it.isNotBlank() }?.trim().orEmpty()
    }

    private fun extractNotificationText(
        notification: Notification?,
        extras: android.os.Bundle?,
    ): String {
        if (extras == null) {
            return notification?.tickerText?.toString()?.trim().orEmpty()
        }
        val parts = ArrayList<String>()
        fun add(raw: String?) {
            val s = raw?.trim().orEmpty()
            if (s.isNotEmpty()) parts.add(s)
        }
        add(extras.getCharSequence(Notification.EXTRA_TEXT)?.toString())
        add(extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString())
        add(extras.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString())
        add(extras.getCharSequence(Notification.EXTRA_SUMMARY_TEXT)?.toString())
        add(extras.getCharSequence(Notification.EXTRA_INFO_TEXT)?.toString())
        add(notification?.tickerText?.toString())
        val textLines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
        if (textLines != null) {
            for (line in textLines) add(line?.toString())
        }
        // MessagingStyle：荣耀/部分银行把动账写在 messages 里。
        val messages = extras.getParcelableArray(Notification.EXTRA_MESSAGES)
        if (messages != null) {
            for (item in messages) {
                val bundle = item as? android.os.Bundle ?: continue
                add(bundle.getCharSequence("text")?.toString())
                add(bundle.getString("text"))
            }
        }
        val hist = extras.getParcelableArray(Notification.EXTRA_HISTORIC_MESSAGES)
        if (hist != null) {
            for (item in hist) {
                val bundle = item as? android.os.Bundle ?: continue
                add(bundle.getCharSequence("text")?.toString())
                add(bundle.getString("text"))
            }
        }
        return parts.distinct().joinToString("\n")
    }

    private fun expandGroupedSiblings(
        pkg: String,
        groupKey: String,
        fromCatchUp: Boolean,
        seenKeys: MutableSet<String>,
    ) {
        val active = try {
            activeNotifications ?: return
        } catch (e: Exception) {
            Log.w(TAG, "activeNotifications unavailable for group expand", e)
            return
        }
        var n = 0
        for (child in active) {
            if (child.packageName != pkg) continue
            if (child.groupKey != groupKey) continue
            val childKey = child.key
            if (childKey != null && childKey in seenKeys) continue
            handlePostedInner(child, fromCatchUp = true, seenKeys = seenKeys)
            n++
        }
        if (n > 0) Log.i(TAG, "group expand processed $n sibling(s) key=$groupKey")
    }    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        // no-op
    }

    companion object {
        private const val TAG = "CentliNotiListener"
        private const val PREFS = "centli_notification_capture"
        private const val KEY_AUTO = "auto_capture_enabled"
        private const val KEY_QUEUE = "pending_queue"
        private const val KEY_TRACE_QUEUE = "trace_queue"
        private const val KEY_OVERLAY_ACTION_QUEUE = "overlay_action_queue"

        @Volatile
        var connected: Boolean = false
            private set

        /** True while soft/hard rebind retries are outstanding after a disconnect. */
        @Volatile
        var recovering: Boolean = false
            private set

        @Volatile
        private var instance: CentliNotificationListener? = null

        private val rebindHandler = Handler(Looper.getMainLooper())
        private val rebindRetryRunnables = mutableListOf<Runnable>()

        private const val KEY_LAST_REASON = "listener_last_reason"
        private const val KEY_LAST_CHANGE_AT = "listener_last_change_at"
        private const val KEY_LAST_DISCONNECTED = "listener_last_disconnected"
        private const val KEY_CAPTURE_CALLBACK_COUNT = "capture_callback_count"
        private const val KEY_CAPTURE_LAST_CALLBACK_AT = "capture_last_callback_at"

        /** Short grace window for duplicate OEM callbacks; longer windows hide repeat purchases. */
        private const val CONTENT_DEDUP_WINDOW_MS = 8 * 1000L
        /** 重连补漏：只扫近 3 分钟内仍挂在状态栏的支付通知。 */
        private const val CATCH_UP_WINDOW_MS = 3 * 60 * 1000L
        private val recentContentDedup = LinkedHashMap<String, Long>()

        /** Builtin packages mirrored from assets/noti_templates.json */
        val WATCHED_PACKAGES = setOf(
            "com.eg.android.AlipayGphone",
            "com.tencent.mm",
            // 中行锁屏动账在荣耀上常见；内置监听避免用户未写规则就漏抓。
            "com.chinamworld.bocmbci",
        )

        private const val KEY_WATCHED = "watched_packages"
        private const val KEY_RULES = "rules_json"

        fun prefs(context: Context): SharedPreferences =
            context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        fun isAutoCaptureEnabled(context: Context): Boolean =
            prefs(context).getBoolean(KEY_AUTO, false)

        fun setAutoCaptureEnabled(context: Context, enabled: Boolean) {
            prefs(context).edit().putBoolean(KEY_AUTO, enabled).apply()
            // Native ingest 读 Drift app_settings；与 prefs 保持一致。
            syncAutoCaptureSettingToDb(context, enabled)
            CentliAutoCaptureTileService.requestRefresh(context)
        }

        /**
         * 开关自动监听：写 prefs+DB、重绑 NLS / 启停复活任务。
         *
         * [hardRebind] 仅磁贴等「用户刚打开开关、进程可能冷着」时用；
         * App 内日常同步请保持 false，避免每次进前台硬掐监听。
         */
        fun applyAutoCaptureEnabled(
            context: Context,
            enabled: Boolean,
            hardRebind: Boolean = false,
        ) {
            val app = context.applicationContext
            setAutoCaptureEnabled(app, enabled)
            if (enabled && isNotificationAccessGranted(app)) {
                if (hardRebind) {
                    forceRebind(app)
                    MainActivity.flushCaptureQueueNatively(app)
                } else {
                    ensureRebind(app)
                }
                CentliResurrect.ensureAlive(app)
                publishStatus(app)
            } else if (!enabled) {
                recovering = false
                CentliResurrect.cancel(app)
                cancelRebindRetries()
                recordStatus(app, reason = "user_disable", disconnected = true)
                publishStatus(app)
            }
        }

        private fun syncAutoCaptureSettingToDb(context: Context, enabled: Boolean) {
            val dbFile = File(
                context.applicationContext.getDir("flutter", Context.MODE_PRIVATE),
                "centli.sqlite",
            )
            if (!dbFile.exists()) return
            var db: SQLiteDatabase? = null
            try {
                db = SQLiteDatabase.openDatabase(
                    dbFile.absolutePath,
                    null,
                    SQLiteDatabase.OPEN_READWRITE,
                )
                val value = if (enabled) "true" else "false"
                db.execSQL(
                    """
                    INSERT INTO app_settings(key, value) VALUES(?, ?)
                    ON CONFLICT(key) DO UPDATE SET value=excluded.value
                    """.trimIndent(),
                    arrayOf(KEY_AUTO, value),
                )
            } catch (e: Exception) {
                Log.w(TAG, "sync auto_capture_enabled to DB failed", e)
            } finally {
                try {
                    db?.close()
                } catch (_: Exception) {
                }
            }
        }

        /** Union of builtin + Flutter-synced extra packages (JSON string array). */
        fun watchedPackages(context: Context): Set<String> {
            val extras = try {
                val raw = prefs(context).getString(KEY_WATCHED, null) ?: return WATCHED_PACKAGES
                val arr = JSONArray(raw)
                buildSet {
                    addAll(WATCHED_PACKAGES)
                    for (i in 0 until arr.length()) {
                        val p = arr.optString(i)
                        if (p.isNotBlank()) add(p)
                    }
                }
            } catch (_: Exception) {
                WATCHED_PACKAGES
            }
            return extras
        }

        fun isWatchedPackage(context: Context, pkg: String): Boolean =
            pkg in watchedPackages(context)

        fun setWatchedPackages(context: Context, packages: List<String>) {
            val arr = JSONArray()
            for (p in packages) {
                if (p.isNotBlank()) arr.put(p)
            }
            prefs(context).edit().putString(KEY_WATCHED, arr.toString()).apply()
        }

        fun setRulesJson(context: Context, raw: String) {
            prefs(context).edit().putString(KEY_RULES, raw).apply()
        }

        fun rulesJson(context: Context): String? =
            prefs(context).getString(KEY_RULES, null)

        fun enqueue(context: Context, payload: Map<String, Any?>) {
            val p = prefs(context)
            val arr = try {
                JSONArray(p.getString(KEY_QUEUE, "[]"))
            } catch (_: Exception) {
                JSONArray()
            }
            arr.put(JSONObject(payload.filterValues { it != null }))
            // Cap queue to avoid unbounded growth if Flutter never attaches
            while (arr.length() > 50) {
                arr.remove(0)
            }
            p.edit().putString(KEY_QUEUE, arr.toString()).apply()
        }

        /**
         * Trace-only queue for Dart 「最近处理」.
         * Used when native already inserted/dropped but Flutter bridge was not ready,
         * so [flushCaptureQueueNatively] must not re-ingest these.
         */
        fun enqueueTrace(context: Context, payload: Map<String, Any?>) {
            val p = prefs(context)
            val arr = try {
                JSONArray(p.getString(KEY_TRACE_QUEUE, "[]"))
            } catch (_: Exception) {
                JSONArray()
            }
            arr.put(JSONObject(payload.filterValues { it != null }))
            while (arr.length() > 50) {
                arr.remove(0)
            }
            p.edit().putString(KEY_TRACE_QUEUE, arr.toString()).apply()
        }

        fun peekTraceQueue(context: Context): List<Map<String, Any?>> {
            val p = prefs(context)
            val raw = p.getString(KEY_TRACE_QUEUE, "[]") ?: "[]"
            return try {
                val arr = JSONArray(raw)
                buildList {
                    for (i in 0 until arr.length()) {
                        val obj = arr.getJSONObject(i)
                        val map = HashMap<String, Any?>()
                        val keys = obj.keys()
                        while (keys.hasNext()) {
                            val k = keys.next()
                            map[k] = obj.opt(k)
                        }
                        add(map)
                    }
                }
            } catch (_: Exception) {
                emptyList()
            }
        }

        fun clearTraceQueue(context: Context) {
            prefs(context).edit().remove(KEY_TRACE_QUEUE).apply()
        }

        fun replaceTraceQueue(context: Context, items: List<Map<String, Any?>>) {
            if (items.isEmpty()) {
                clearTraceQueue(context)
                return
            }
            val arr = JSONArray()
            for (payload in items) {
                arr.put(JSONObject(payload.filterValues { it != null }))
            }
            prefs(context).edit().putString(KEY_TRACE_QUEUE, arr.toString()).apply()
        }

        fun enqueueOverlayAction(context: Context, payload: Map<String, Any?>) {
            val p = prefs(context)
            val arr = try {
                JSONArray(p.getString(KEY_OVERLAY_ACTION_QUEUE, "[]"))
            } catch (_: Exception) {
                JSONArray()
            }
            arr.put(JSONObject(payload.filterValues { it != null }))
            while (arr.length() > 50) {
                arr.remove(0)
            }
            p.edit().putString(KEY_OVERLAY_ACTION_QUEUE, arr.toString()).apply()
        }

        fun peekOverlayActionQueue(context: Context): List<Map<String, Any?>> {
            val p = prefs(context)
            val raw = p.getString(KEY_OVERLAY_ACTION_QUEUE, "[]") ?: "[]"
            return try {
                val arr = JSONArray(raw)
                buildList {
                    for (i in 0 until arr.length()) {
                        val obj = arr.getJSONObject(i)
                        val map = HashMap<String, Any?>()
                        val keys = obj.keys()
                        while (keys.hasNext()) {
                            val k = keys.next()
                            map[k] = obj.opt(k)
                        }
                        add(map)
                    }
                }
            } catch (_: Exception) {
                emptyList()
            }
        }

        fun clearOverlayActionQueue(context: Context) {
            prefs(context).edit().remove(KEY_OVERLAY_ACTION_QUEUE).apply()
        }

        fun peekQueue(context: Context): List<Map<String, Any?>> {
            val p = prefs(context)
            val raw = p.getString(KEY_QUEUE, "[]") ?: "[]"
            return try {
                val arr = JSONArray(raw)
                buildList {
                    for (i in 0 until arr.length()) {
                        val obj = arr.getJSONObject(i)
                        val map = HashMap<String, Any?>()
                        val keys = obj.keys()
                        while (keys.hasNext()) {
                            val k = keys.next()
                            map[k] = obj.opt(k)
                        }
                        add(map)
                    }
                }
            } catch (_: Exception) {
                emptyList()
            }
        }

        fun clearQueue(context: Context) {
            prefs(context).edit().remove(KEY_QUEUE).apply()
        }

        /** 覆盖整队列（flush 时逐条成功后再缩短，避免中途崩溃丢未处理项）。 */
        fun replaceQueue(context: Context, items: List<Map<String, Any?>>) {
            if (items.isEmpty()) {
                clearQueue(context)
                return
            }
            val arr = JSONArray()
            for (payload in items) {
                arr.put(JSONObject(payload.filterValues { it != null }))
            }
            prefs(context).edit().putString(KEY_QUEUE, arr.toString()).apply()
        }

        /** Peek then clear. Prefer [peekQueue]+[clearQueue] after successful deliver. */
        fun drainQueue(context: Context): List<Map<String, Any?>> {
            val items = peekQueue(context)
            if (items.isNotEmpty()) clearQueue(context)
            return items
        }

        private const val KEY_DROPS = "drops"
        private const val MAX_DROPS = 20

        /** Ring buffer of recently dropped notifications (no body text). */
        fun recordDrop(context: Context, pkg: String, title: String, reason: String) {
            try {
                val p = prefs(context)
                val arr = try {
                    JSONArray(p.getString(KEY_DROPS, "[]"))
                } catch (_: Exception) {
                    JSONArray()
                }
                val truncated = title.take(80)
                // Dedupe by pkg+title: remove older same key, keep newest.
                val kept = JSONArray()
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    if (o.optString("pkg") == pkg && o.optString("title") == truncated) {
                        continue
                    }
                    kept.put(o)
                }
                val entry = JSONObject()
                entry.put("pkg", pkg)
                entry.put("title", truncated)
                entry.put("when", System.currentTimeMillis())
                entry.put("reason", reason)
                kept.put(entry)
                while (kept.length() > MAX_DROPS) {
                    kept.remove(0)
                }
                p.edit().putString(KEY_DROPS, kept.toString()).apply()
            } catch (e: Exception) {
                Log.w(TAG, "recordDrop failed", e)
            }
        }

        fun getDroppedNotifications(context: Context): List<Map<String, Any?>> {
            val raw = prefs(context).getString(KEY_DROPS, "[]") ?: "[]"
            return try {
                val arr = JSONArray(raw)
                buildList {
                    for (i in arr.length() - 1 downTo 0) { // newest first
                        val o = arr.optJSONObject(i) ?: continue
                        add(
                            hashMapOf(
                                "pkg" to o.optString("pkg"),
                                "title" to o.optString("title").take(80),
                                "when" to o.optLong("when"),
                                "reason" to o.optString("reason"),
                            ),
                        )
                    }
                }
            } catch (_: Exception) {
                emptyList()
            }
        }

        fun clearDroppedNotifications(context: Context) {
            prefs(context).edit().remove(KEY_DROPS).apply()
        }

        private fun recordNotificationCallback(context: Context) {
            val p = prefs(context)
            p.edit()
                .putInt(KEY_CAPTURE_CALLBACK_COUNT, p.getInt(KEY_CAPTURE_CALLBACK_COUNT, 0) + 1)
                .putLong(KEY_CAPTURE_LAST_CALLBACK_AT, System.currentTimeMillis())
                .apply()
        }

        fun getCaptureDiagnostics(context: Context): Map<String, Any> {
            val p = prefs(context)
            return mapOf(
                "callbackCount" to p.getInt(KEY_CAPTURE_CALLBACK_COUNT, 0),
                "lastCallbackAtMs" to p.getLong(KEY_CAPTURE_LAST_CALLBACK_AT, 0L),
            )
        }

        @Synchronized
        private fun isRecentContentDuplicate(pkg: String, title: String, text: String): Boolean {
            val amountHint = Regex(
                """(?:¥|￥|\$|€)?\s*([0-9]+(?:,[0-9]{3})*(?:\.[0-9]{1,2})?)\s*元?""",
            ).find("$title\n$text")?.groupValues?.getOrNull(1) ?: ""
            val key = ("$pkg|$title|$text|$amountHint").replace(Regex("\\s+"), "")
            val now = System.currentTimeMillis()
            val it = recentContentDedup.entries.iterator()
            while (it.hasNext()) {
                if (now - it.next().value >= CONTENT_DEDUP_WINDOW_MS) it.remove()
            }
            val last = recentContentDedup[key]
            if (last != null && now - last < CONTENT_DEDUP_WINDOW_MS) return true
            recentContentDedup[key] = now
            // Bound memory.
            while (recentContentDedup.size > 80) {
                val first = recentContentDedup.keys.firstOrNull() ?: break
                recentContentDedup.remove(first)
            }
            return false
        }

        /**
         * True only when the service is bound and can read the notification shade.
         * Static [connected] alone is a false negative right after process start.
         */
        fun isConnectedNow(): Boolean {
            val svc = instance
            if (svc == null) {
                connected = false
                return false
            }
            return try {
                // Throws if the listener is not currently bound to the system.
                @Suppress("UNUSED_VARIABLE")
                val probe = svc.activeNotifications
                connected = true
                true
            } catch (_: Exception) {
                connected = false
                false
            }
        }

        /**
         * 给 Flutter / 磁贴用的实时状态快照。
         * phase: connected | disconnected | connecting | disabled | no_permission
         */
        fun statusSnapshot(context: Context): Map<String, Any?> {
            val app = context.applicationContext
            val granted = isNotificationAccessGranted(app)
            val enabled = isAutoCaptureEnabled(app)
            val live = isConnectedNow()
            val p = prefs(app)
            val reason = p.getString(KEY_LAST_REASON, null)
            val changedAt = p.getLong(KEY_LAST_CHANGE_AT, 0L)
            val phase = when {
                !granted -> "no_permission"
                !enabled -> "disabled"
                live -> "connected"
                recovering -> "connecting"
                else -> "disconnected"
            }
            val message = when (phase) {
                "connected" -> "已连接"
                "connecting" -> when (reason) {
                    "system_unbind" -> "已断开，正在重连…"
                    "service_destroy" -> "监听服务已结束，正在重连…"
                    "user_rebind" -> "正在重新连接…"
                    else -> "正在连接…"
                }
                "disconnected" -> when (reason) {
                    "system_unbind" -> "已断开（系统解绑）"
                    "service_destroy" -> "已断开（服务被系统回收）"
                    "rebind_exhausted" -> "已断开（自动重连未成功，可点重连）"
                    "user_disable" -> "已关闭自动记账"
                    "user_rebind" -> "已断开（正在按你的操作重连）"
                    else -> "已断开"
                }
                "disabled" -> "已关闭自动记账"
                "no_permission" -> "未授予通知使用权"
                else -> phase
            }
            return hashMapOf(
                "permission" to granted,
                "enabled" to enabled,
                "connected" to live,
                "recovering" to recovering,
                "phase" to phase,
                "reason" to (reason ?: ""),
                "message" to message,
                "changedAt" to changedAt,
            )
        }

        private fun recordStatus(context: Context, reason: String, disconnected: Boolean) {
            try {
                prefs(context.applicationContext).edit()
                    .putString(KEY_LAST_REASON, reason)
                    .putLong(KEY_LAST_CHANGE_AT, System.currentTimeMillis())
                    .putBoolean(KEY_LAST_DISCONNECTED, disconnected)
                    .apply()
            } catch (e: Exception) {
                Log.w(TAG, "recordStatus failed", e)
            }
        }

        private fun publishStatus(context: Context) {
            try {
                MainActivity.emitListenerStatus(context.applicationContext, statusSnapshot(context))
            } catch (e: Exception) {
                Log.w(TAG, "publishStatus failed", e)
            }
            CentliAutoCaptureTileService.requestRefresh(context)
        }

        fun isNotificationAccessGranted(context: Context): Boolean {
            val flat = Settings.Secure.getString(
                context.contentResolver,
                "enabled_notification_listeners",
            ) ?: return false
            if (TextUtils.isEmpty(flat)) return false
            val cn = ComponentName(context, CentliNotificationListener::class.java)
            val full = cn.flattenToString()
            val shortName = ComponentName(cn.packageName, cn.shortClassName).flattenToString()
            return flat.split(':').any {
                it.equals(full, ignoreCase = true) ||
                    it.equals(shortName, ignoreCase = true) ||
                    it.contains(cn.className, ignoreCase = true)
            }
        }

        /** 硬重绑节流：划掉后台后 OEM 常卡在僵尸绑定，但频繁 disable/enable 会丢通知。 */
        private const val FORCE_REBIND_MIN_INTERVAL_MS = 12_000L
        /** 前台用户主动等待连接时略放宽，避免「回 App 要连很多次」。 */
        private const val FORCE_REBIND_MIN_INTERVAL_FG_MS = 6_000L

        @Volatile
        private var lastForceRebindAtMs: Long = 0L

        /** 当前重试队列是否会升级到 forceRebind。 */
        @Volatile
        private var currentEscalate: Boolean = false

        /**
         * Soft rebind: if already connected, do nothing (toggling the component
         * would drop live notifications). Otherwise ask the system to bind again,
         * and retry a few times — cold start often needs 0.5–3s before connected.
         */
        fun ensureRebind(context: Context) {
            if (isConnectedNow()) return
            val app = context.applicationContext
            if (!isNotificationAccessGranted(app)) return
            // 已有重试在飞：勿 cancel 重排，否则前台反复 onResume 永远到不了 force。
            if (recovering && rebindRetryRunnables.isNotEmpty()) {
                Log.i(TAG, "ensureRebind coalesced (retry in flight)")
                return
            }
            requestSoftRebind(app)
            scheduleRebindRetries(app)
        }

        /**
         * 进程被划掉后：prefs/磁贴仍显示「开着」，但系统 NLS 绑定已死。
         * 软 [requestRebind] 常常无效，需在短暂重试后升级为 [forceRebind]
         *（与磁贴关开一次等价）。
         */
        fun recoverBinding(context: Context) {
            val app = context.applicationContext
            if (!isAutoCaptureEnabled(app)) return
            if (!isNotificationAccessGranted(app)) return
            if (isConnectedNow()) return
            // onResume + ensureAlive + Application 常连打：合并重试，避免反复 cancel 导致要连很多次。
            if (recovering && rebindRetryRunnables.isNotEmpty()) {
                if (!currentEscalate) {
                    Log.i(TAG, "recoverBinding upgrade soft→force schedule")
                    requestSoftRebind(app)
                    scheduleRebindRetries(app, escalateToForce = true)
                } else {
                    Log.i(TAG, "recoverBinding coalesced (force schedule in flight)")
                }
                CentliResurrect.scheduleRetry(app, delayMs = 2_000L)
                return
            }
            requestSoftRebind(app)
            scheduleRebindRetries(app, escalateToForce = true)
            CentliResurrect.scheduleRetry(app, delayMs = 2_000L)
        }

        private fun requestSoftRebind(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
            if (isConnectedNow()) return
            val cn = ComponentName(context, CentliNotificationListener::class.java)
            try {
                // Ensure component is enabled (may have been left disabled by an
                // older force-rebind path).
                val pm = context.packageManager
                val state = pm.getComponentEnabledSetting(cn)
                if (state == PackageManager.COMPONENT_ENABLED_STATE_DISABLED) {
                    pm.setComponentEnabledSetting(
                        cn,
                        PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                        PackageManager.DONT_KILL_APP,
                    )
                }
                requestRebind(cn)
                Log.i(TAG, "ensureRebind (soft) for $cn")
            } catch (e: Exception) {
                Log.e(TAG, "ensureRebind failed", e)
            }
        }

        private fun scheduleRebindRetries(
            context: Context,
            escalateToForce: Boolean = false,
        ) {
            cancelRebindRetries()
            val app = context.applicationContext
            recovering = true
            currentEscalate = escalateToForce
            // 冷启动 / 刚退出 App：尽快软绑；前台用户等待时更早升级硬重绑。
            // 退避略拉长，减少与 OEM 绑定窗口打架导致的偶发失败。
            val foreground = MainActivity.isAppInForeground()
            val delays = if (foreground) {
                longArrayOf(300L, 900L, 1_800L, 3_500L, 7_000L)
            } else {
                longArrayOf(400L, 1_200L, 2_500L, 5_000L, 10_000L)
            }
            val forceAfter = if (foreground) 900L else 2_500L
            val lastDelay = delays.last()
            for (delay in delays) {
                val useForce = escalateToForce && delay >= forceAfter
                val isLast = delay == lastDelay
                val r = Runnable {
                    if (isConnectedNow()) {
                        recovering = false
                        publishStatus(app)
                        return@Runnable
                    }
                    if (!isNotificationAccessGranted(app) || !isAutoCaptureEnabled(app)) {
                        recovering = false
                        publishStatus(app)
                        return@Runnable
                    }
                    if (useForce) {
                        forceRebindThrottled(app)
                    } else {
                        requestSoftRebind(app)
                    }
                    if (isLast && !isConnectedNow()) {
                        // 重试耗尽：保持「已断开」，不再假装连接中。
                        recovering = false
                        recordStatus(app, reason = "rebind_exhausted", disconnected = true)
                        publishStatus(app)
                    }
                }
                rebindRetryRunnables.add(r)
                rebindHandler.postDelayed(r, delay)
            }
            publishStatus(app)
        }

        private fun forceRebindThrottled(context: Context) {
            if (isConnectedNow()) return
            val now = System.currentTimeMillis()
            val minInterval = if (MainActivity.isAppInForeground()) {
                FORCE_REBIND_MIN_INTERVAL_FG_MS
            } else {
                FORCE_REBIND_MIN_INTERVAL_MS
            }
            if (now - lastForceRebindAtMs < minInterval) {
                Log.i(TAG, "forceRebind throttled (min=${minInterval}ms)")
                requestSoftRebind(context)
                return
            }
            lastForceRebindAtMs = now
            forceRebind(context)
        }

        private fun cancelRebindRetries() {
            for (r in rebindRetryRunnables) {
                rebindHandler.removeCallbacks(r)
            }
            rebindRetryRunnables.clear()
            // scheduleRebindRetries 会立刻重设 currentEscalate；此处清空避免陈旧 true。
            currentEscalate = false
        }


        /**
         * Hard rebind for the settings UI "重新连接" button — disable/enable the
         * component. Do **not** call this on a timer.
         */
        fun forceRebind(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
            val app = context.applicationContext
            val cn = ComponentName(app, CentliNotificationListener::class.java)
            try {
                connected = false
                instance = null
                recovering = true
                recordStatus(app, reason = "user_rebind", disconnected = true)
                publishStatus(app)
                lastForceRebindAtMs = System.currentTimeMillis()
                val pm = app.packageManager
                pm.setComponentEnabledSetting(
                    cn,
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP,
                )
                pm.setComponentEnabledSetting(
                    cn,
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                    PackageManager.DONT_KILL_APP,
                )
                requestRebind(cn)
                // 硬重绑后只做软重试，避免 disable/enable 连环触发。
                scheduleRebindRetries(app, escalateToForce = false)
                Log.i(TAG, "forceRebind for $cn")
            } catch (e: Exception) {
                Log.e(TAG, "forceRebind failed", e)
            }
        }

    }
}

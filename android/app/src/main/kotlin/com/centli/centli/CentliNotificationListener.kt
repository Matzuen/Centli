package com.centli.centli

import android.app.Notification
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.database.sqlite.SQLiteDatabase
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

/**
 * Captures payment-style notifications and forwards them to Flutter via
 * [MainActivity] MethodChannel. When the Flutter engine is not ready,
 * payloads are queued in SharedPreferences and flushed on next attach.
 */
class CentliNotificationListener : NotificationListenerService() {

    private var generation = 0L
    private var destroyed = false
    private var lastProbeAt = Long.MIN_VALUE
    private var lastProbeSucceeded = false

    override fun onCreate() {
        super.onCreate()
        generation = binding.register()
        // Process may start from NLS bind with no Activity — schedule heartbeat.
        if (isAutoCaptureEnabled(this)) {
            CentliResurrect.schedule(this)
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        if (destroyed || !binding.connect(generation, this)) return
        // The system callback is authoritative. Check for a stale bind on later reads.
        lastProbeAt = SystemClock.elapsedRealtime()
        lastProbeSucceeded = true
        recovering = false
        cancelRebindRetries()
        recordStatus(this, reason = "connected", disconnected = false)
        Log.i(TAG, "onListenerConnected")
        publishStatus(this)
        CentliResurrect.cancelRetry(this)
        if (isAutoCaptureEnabled(this) && isNotificationAccessGranted(this)) {
            CentliResurrect.schedule(this)
            MainActivity.flushCaptureQueueNatively(this)
            try {
                catchUpRecentNotifications()
            } catch (e: RuntimeException) {
                Log.w(TAG, "notification catch-up failed", e)
            }
        }
    }

    override fun onListenerDisconnected() {
        if (binding.disconnect(this)) {
            val reason = if (manualRebind) "user_rebind" else "system_unbind"
            Log.i(TAG, "onListenerDisconnected")
            handleDisconnect(applicationContext, reason)
        }
        super.onListenerDisconnected()
    }

    override fun onDestroy() {
        destroyed = true
        if (binding.destroy(this)) {
            handleDisconnect(applicationContext, "service_destroy")
        }
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null || binding.instance !== this || !binding.bound) return
        lastProbeAt = SystemClock.elapsedRealtime()
        lastProbeSucceeded = true
        if (!isAutoCaptureEnabled(this)) return
        try {
            recordNotificationCallback(this)
            val pkg = sbn.packageName ?: return
            if (!isWatchedPackage(this, pkg)) {
                // Diagnostics can explain a missing source without reading unwatched content.
                recordDrop(this, pkg, "", "not_watched")
                return
            }
            if (sbn.isSummary) {
                submitGroupSummary(sbn, recentGroupChildren(sbn), fromCatchUp = false)
            } else {
                submitPost(sbn, fromCatchUp = false)
            }
        } catch (e: RuntimeException) {
            // A malformed parcel or OEM-specific extension must not kill this service.
            Log.w(TAG, "notification callback rejected", e)
        }
    }

    /**
     * 重连后补漏：状态栏里仍在的、近三分钟内、属于监听包的通知。
     * 断绑窗口内来的支付通知往往只存在于 active 列表，不会再走 posted 回调。
     */
    private fun catchUpRecentNotifications() {
        val now = System.currentTimeMillis()
        val watch = watchedPackages(this)
        val recent = readActive().orEmpty().filter {
            it.packageName in watch && NotificationCapturePolicy.isRecentPost(it.postTime, now)
        }.sortedBy { it.postTime }
        val children = recent.filterNot { it.isSummary }
        val childrenByGroup = children.mapNotNull { child ->
            readPost(child)?.also { submitPost(child, it, fromCatchUp = true) }
                ?.let { (child.packageName to child.groupKey) to it }
        }.groupBy({ it.first }, { it.second })
        for (summary in recent.filter { it.isSummary }) {
            submitGroupSummary(
                summary,
                childrenByGroup[summary.packageName to summary.groupKey].orEmpty(),
                fromCatchUp = true,
            )
        }
    }

    private fun readActive(): Array<StatusBarNotification>? = try {
        activeNotifications
    } catch (e: RuntimeException) {
        Log.w(TAG, "active notifications unavailable", e)
        null
    }

    /**
     * Only a summary callback asks the system for group children; never traverse siblings
     * recursively. A summary is still usable on devices that do not expose its children.
     */
    private fun recentGroupChildren(summary: StatusBarNotification): List<PostContent> {
        val group = summary.groupKey ?: return emptyList()
        val now = System.currentTimeMillis()
        val children = readActive().orEmpty().filter {
            it.packageName == summary.packageName && it.user == summary.user &&
                it.groupKey == group && !it.isSummary &&
                NotificationCapturePolicy.isRecentPost(it.postTime, now)
        }.sortedBy { it.postTime }
        return children.mapNotNull { child ->
            readPost(child)?.also { submitPost(child, it, fromCatchUp = true) }
        }
    }

    private fun submitGroupSummary(
        sbn: StatusBarNotification,
        children: List<PostContent>,
        fromCatchUp: Boolean,
    ) {
        val summary = readPost(sbn) ?: return
        if (children.any { NotificationCapturePolicy.summaryRepeatsChild(summary.text, it.text) }) return
        // An empty summary heading such as "微信支付" is a grouping label when
        // children are available, not a transaction. Preserve title-only amounts.
        if (children.isNotEmpty() && summary.text.isBlank() &&
            NotificationAmountParser.rank(summary.title, "").isEmpty()
        ) return
        submitPost(sbn, summary, fromCatchUp)
    }

    private val StatusBarNotification.isSummary: Boolean
        get() = ((notification?.flags ?: 0) and Notification.FLAG_GROUP_SUMMARY) != 0

    private data class PostContent(val title: String, val text: String)

    private fun readPost(sbn: StatusBarNotification): PostContent? = try {
        sbn.notification?.let { notification ->
            val extras = notification.extras
            PostContent(
                extractNotificationTitle(notification, extras),
                extractNotificationText(notification, extras),
            )
        }
    } catch (e: RuntimeException) {
        Log.w(TAG, "notification content rejected", e)
        null
    }

    private fun submitPost(sbn: StatusBarNotification, fromCatchUp: Boolean) {
        readPost(sbn)?.let { submitPost(sbn, it, fromCatchUp) }
    }

    private fun submitPost(sbn: StatusBarNotification, content: PostContent, fromCatchUp: Boolean) {
        val pkg = sbn.packageName ?: return
        val notification = sbn.notification ?: return
        val (title, text) = content
        if (title.isBlank() && text.isBlank()) {
            if (!fromCatchUp && !sbn.isSummary) recordDrop(this, pkg, title, "blank")
            return
        }
        val key = sbn.key
        val postTime = sbn.postTime.takeIf { it > 0 }
        if (isRecentPostDuplicate(pkg, key, postTime, title, text)) {
            if (!fromCatchUp) recordDrop(this, pkg, title, "dup_content")
            return
        }
        val whenMs = notification.`when`.takeIf { it > 0 } ?: postTime ?: System.currentTimeMillis()
        val channelId = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) notification.channelId else null
        MainActivity.emitNotificationCapture(
            this,
            hashMapOf(
                "pkg" to pkg,
                "title" to title,
                "text" to text,
                "when" to whenMs,
                "postTime" to postTime,
                "key" to key,
                "channelId" to channelId,
                "catchUp" to fromCatchUp,
                "groupKey" to sbn.groupKey,
                "groupSummary" to sbn.isSummary,
            ),
        )
    }

    private fun extractNotificationTitle(notification: Notification, extras: Bundle?): String {
        return listOfNotNull(
            extras.readText(Notification.EXTRA_TITLE),
            extras.readText(Notification.EXTRA_TITLE_BIG),
            extras.readText(Notification.EXTRA_CONVERSATION_TITLE),
        ).firstOrNull() ?: notification.tickerText?.toString()?.trim().orEmpty()
    }

    private fun extractNotificationText(notification: Notification, extras: Bundle?): String {
        // MessagingStyle retains older messages. Parsing that whole list can recapture an
        // old receipt or turn a new transaction into "multiple candidate amounts".
        val messages = extras.readExtra {
            @Suppress("DEPRECATION")
            getParcelableArray(Notification.EXTRA_MESSAGES)
        }
        val latestMessage = (messages?.lastOrNull() as? Bundle).readText("text")
        if (latestMessage != null) return latestMessage

        val big = extras.readText(Notification.EXTRA_BIG_TEXT)
        val compact = extras.readText(Notification.EXTRA_TEXT)
        if (big != null && compact != null && !big.contains(compact) && !compact.contains(big)) {
            return "$big\n$compact"
        }
        if (big != null || compact != null) return if (compact?.contains(big.orEmpty()) == true) {
            compact
        } else {
            big.orEmpty()
        }
        return extras.readExtra { getCharSequenceArray(Notification.EXTRA_TEXT_LINES) }
            ?.lastOrNull()?.toString()?.trim()?.takeIf(String::isNotBlank)
            ?: extras.readText(Notification.EXTRA_SUB_TEXT)
            ?: extras.readText(Notification.EXTRA_SUMMARY_TEXT)
            ?: extras.readText(Notification.EXTRA_INFO_TEXT)
            ?: notification.tickerText?.toString()?.trim().orEmpty()
    }

    private fun Bundle?.readText(key: String): String? =
        readExtra { getCharSequence(key)?.toString()?.trim()?.takeIf(String::isNotBlank) }

    private inline fun <T> Bundle?.readExtra(read: Bundle.() -> T?): T? = try {
        this?.read()
    } catch (_: RuntimeException) {
        null
    }

    private fun probeBinding(): Boolean {
        val now = SystemClock.elapsedRealtime()
        if (now - lastProbeAt in 0 until BINDING_PROBE_INTERVAL_MS) return lastProbeSucceeded
        lastProbeAt = now
        lastProbeSucceeded = readActive() != null
        return lastProbeSucceeded
    }

    companion object {
        private const val TAG = "CentliNotiListener"
        private const val PREFS = "centli_notification_capture"
        private const val KEY_AUTO = "auto_capture_enabled"
        private const val KEY_QUEUE = "pending_queue"
        private const val KEY_TRACE_QUEUE = "trace_queue"
        private const val KEY_OVERLAY_ACTION_QUEUE = "overlay_action_queue"

        private val binding = NotificationBindingOwner<CentliNotificationListener>()
        private var recovering = false
        private var manualRebind = false
        private val rebindHandler = Handler(Looper.getMainLooper())
        private val rebindRetryRunnables = mutableListOf<Runnable>()

        private const val KEY_LAST_REASON = "listener_last_reason"
        private const val KEY_LAST_CHANGE_AT = "listener_last_change_at"
        private const val KEY_LAST_DISCONNECTED = "listener_last_disconnected"
        private const val KEY_CAPTURE_CALLBACK_COUNT = "capture_callback_count"
        private const val KEY_CAPTURE_LAST_CALLBACK_AT = "capture_last_callback_at"

        private const val BINDING_PROBE_INTERVAL_MS = 2_000L
        private const val CONTENT_DEDUP_WINDOW_MS = 8_000L
        private val recentPosts = LinkedHashMap<String, Long>()
        private val captureQueueLock = Any()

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
         * 开关自动监听：写 prefs+DB、补绑 NLS / 启停复活任务。
         */
        fun applyAutoCaptureEnabled(
            context: Context,
            enabled: Boolean,
        ) {
            val app = context.applicationContext
            setAutoCaptureEnabled(app, enabled)
            if (enabled && isNotificationAccessGranted(app)) {
                CentliResurrect.ensureAlive(app)
                MainActivity.flushCaptureQueueNatively(app)
            } else {
                CentliResurrect.cancel(app)
                cancelRebindRetries()
                if (!enabled) recordStatus(app, reason = "user_disable", disconnected = true)
            }
            publishStatus(app)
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
                    "INSERT OR REPLACE INTO app_settings(key, value) VALUES(?, ?)",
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

        fun enqueue(context: Context, payload: Map<String, Any?>) = synchronized(captureQueueLock) {
            val p = prefs(context)
            val arr = readCaptureQueue(p)
            val item = JSONObject(payload.filterValues { it != null })
            item.put(NotificationCapturePolicy.QUEUE_ID, UUID.randomUUID().toString())
            arr.put(item)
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

        private fun readCaptureQueue(p: SharedPreferences): JSONArray = try {
            JSONArray(p.getString(KEY_QUEUE, "[]"))
        } catch (_: Exception) {
            JSONArray()
        }

        fun peekQueue(context: Context): List<Map<String, Any?>> = synchronized(captureQueueLock) {
            val p = prefs(context)
            val arr = readCaptureQueue(p)
            var migrated = false
            val items = buildList {
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    if (obj.optString(NotificationCapturePolicy.QUEUE_ID).isBlank()) {
                        obj.put(NotificationCapturePolicy.QUEUE_ID, UUID.randomUUID().toString())
                        migrated = true
                    }
                    val map = HashMap<String, Any?>()
                    val keys = obj.keys()
                    while (keys.hasNext()) {
                        val k = keys.next()
                        map[k] = obj.opt(k).takeUnless { it === JSONObject.NULL }
                    }
                    add(map)
                }
            }
            if (migrated) p.edit().putString(KEY_QUEUE, arr.toString()).apply()
            items
        }

        /** Remove only acknowledged IDs; notifications may have arrived after the snapshot. */
        fun acknowledgeQueue(context: Context, ids: Set<String>) = synchronized(captureQueueLock) {
            if (ids.isEmpty()) return@synchronized
            val p = prefs(context)
            val arr = readCaptureQueue(p)
            for (i in arr.length() - 1 downTo 0) {
                if (arr.optJSONObject(i)?.optString(NotificationCapturePolicy.QUEUE_ID) in ids) arr.remove(i)
            }
            if (arr.length() == 0) p.edit().remove(KEY_QUEUE).apply()
            else p.edit().putString(KEY_QUEUE, arr.toString()).apply()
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

        private fun isRecentPostDuplicate(
            pkg: String,
            notificationKey: String?,
            postTime: Long?,
            title: String,
            text: String,
        ): Boolean {
            val content = NotificationCapturePolicy.postContentHash(title, text)
            val key = NotificationCapturePolicy.systemEventKey(pkg, notificationKey, postTime, content)
                ?: "$pkg|$notificationKey|$content"
            val now = SystemClock.elapsedRealtime()
            val it = recentPosts.entries.iterator()
            while (it.hasNext()) {
                if (now - it.next().value >= CONTENT_DEDUP_WINDOW_MS) it.remove()
            }
            if (key in recentPosts) return true
            recentPosts[key] = now
            while (recentPosts.size > 80) {
                recentPosts.remove(recentPosts.keys.first())
            }
            return false
        }

        fun isConnectedNow(): Boolean = binding.bound && binding.instance?.probeBinding() == true

        /**
         * 给 Flutter / 磁贴用的实时状态快照。
         * phase: connected | disconnected | connecting | disabled | no_permission
         */
        fun statusSnapshot(context: Context): Map<String, Any?> {
            val app = context.applicationContext
            val granted = isNotificationAccessGranted(app)
            val enabled = isAutoCaptureEnabled(app)
            val live = granted && isConnectedNow()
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
            val cn = ComponentName(context, CentliNotificationListener::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                try {
                    context.getSystemService(NotificationManager::class.java)?.let {
                        return it.isNotificationListenerAccessGranted(cn)
                    }
                } catch (_: RuntimeException) {
                    // Some system forks only expose the legacy secure setting.
                }
            }
            return try {
                Settings.Secure.getString(context.contentResolver, "enabled_notification_listeners")
                    ?.split(':')
                    ?.any { ComponentName.unflattenFromString(it.trim()) == cn } == true
            } catch (_: RuntimeException) {
                false
            }
        }

        /** Coalesce requests from lifecycle, settings and the watchdog into one retry wave. */
        fun ensureRebind(context: Context) {
            val app = context.applicationContext
            if (recovering || !isNotificationAccessGranted(app) || isConnectedNow()) return
            requestSoftRebind(app)
            scheduleRebindRetries(app)
        }

        fun recoverBinding(context: Context) {
            if (isAutoCaptureEnabled(context)) ensureRebind(context)
        }

        private fun handleDisconnect(context: Context, reason: String) {
            recordStatus(context, reason = reason, disconnected = true)
            if (isAutoCaptureEnabled(context) && isNotificationAccessGranted(context)) {
                recoverBinding(context)
                CentliResurrect.scheduleRetry(context, delayMs = 12_000L)
            } else {
                cancelRebindRetries()
            }
            publishStatus(context)
        }

        private fun requestSoftRebind(context: Context) {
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
            } catch (e: RuntimeException) {
                Log.w(TAG, "requestRebind failed", e)
            }
        }

        private fun scheduleRebindRetries(app: Context) {
            recovering = true
            val delays = longArrayOf(800L, 2_000L, 4_000L, 7_500L, 11_000L)
            for ((step, delay) in delays.withIndex()) {
                val r = Runnable {
                    when {
                        !isNotificationAccessGranted(app) || isConnectedNow() -> {
                            cancelRebindRetries()
                            publishStatus(app)
                        }
                        step == delays.lastIndex -> {
                            cancelRebindRetries()
                            recordStatus(app, reason = "rebind_exhausted", disconnected = true)
                            publishStatus(app)
                        }
                        else -> requestSoftRebind(app)
                    }
                }
                rebindRetryRunnables.add(r)
                rebindHandler.postDelayed(r, delay)
            }
            publishStatus(app)
        }

        private fun cancelRebindRetries() {
            for (r in rebindRetryRunnables) rebindHandler.removeCallbacks(r)
            rebindRetryRunnables.clear()
            recovering = false
            manualRebind = false
        }

        /**
         * Explicit "重新连接": recycle a live session through the listener API. Do not
         * disable/re-enable the package component, which can race OEM permission handling.
         */
        fun forceRebind(context: Context) {
            val app = context.applicationContext
            if (manualRebind || !isNotificationAccessGranted(app)) return
            cancelRebindRetries()
            manualRebind = true
            recordStatus(app, reason = "user_rebind", disconnected = true)
            val active = binding.instance?.takeIf { binding.bound }
            if (active == null) {
                requestSoftRebind(app)
            } else {
                try {
                    active.requestUnbind()
                    binding.disconnect(active)
                    // Give the system time to release the old session before asking again.
                } catch (e: RuntimeException) {
                    Log.w(TAG, "requestUnbind failed", e)
                    requestSoftRebind(app)
                }
            }
            scheduleRebindRetries(app)
        }

    }
}

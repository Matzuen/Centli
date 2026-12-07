package com.centli.centli

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterFragmentActivity() {

    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingPostNotifResult: MethodChannel.Result? = null
    private var activityChannel: MethodChannel? = null
    private var updateChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        updateChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.centli.centli/app_update",
        ).also { it.setMethodCallHandler(CentliAppUpdate(this)) }
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL_NAME,
        )
        activityChannel = channel
        methodChannel = channel
        dartBridgeReadyGlobal = false
        dartCaptureReady = false
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isPermissionGranted" -> {
                    result.success(isNotificationAccessGranted())
                }
                "isPostNotificationsGranted" -> {
                    result.success(isPostNotificationsGranted())
                }
                "requestPostNotificationsPermission" -> {
                    requestPostNotificationsPermission(result)
                }
                "isListenerConnected" -> {
                    // Probe the live bind — static flag alone is false on cold start.
                    result.success(CentliNotificationListener.isConnectedNow())
                }
                "getListenerStatus" -> {
                    result.success(CentliNotificationListener.statusSnapshot(this))
                }
                "ensureListenerRebind" -> {
                    try {
                        // Soft: no-op when already connected. Safe for page reload /
                        // app resume — hard toggle would drop live notifications.
                        CentliNotificationListener.ensureRebind(this)
                        CentliResurrect.ensureAlive(this)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("rebind_failed", e.message, null)
                    }
                }
                "forceListenerRebind" -> {
                    try {
                        // Only the explicit「重新连接」may interrupt a live session.
                        CentliNotificationListener.forceRebind(this)
                        CentliResurrect.ensureAlive(this)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("rebind_failed", e.message, null)
                    }
                }
                "openPermissionSettings" -> {
                    try {
                        startActivity(
                            Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("open_failed", e.message, null)
                    }
                }
                "setAutoCaptureEnabled" -> {
                    val enabled = call.arguments as? Boolean
                    if (enabled == null) {
                        result.error("bad_args", "expected auto capture state", null)
                        return@setMethodCallHandler
                    }
                    CentliNotificationListener.applyAutoCaptureEnabled(this, enabled)
                    result.success(null)
                }
                "setWatchedPackages" -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = call.arguments as? List<*> ?: emptyList<Any?>()
                    val packages = args.mapNotNull { it as? String }.filter { it.isNotBlank() }
                    CentliNotificationListener.setWatchedPackages(this, packages)
                    result.success(null)
                }
                "setRulesJson" -> {
                    val raw = call.arguments as? String ?: "[]"
                    CentliNotificationListener.setRulesJson(this, raw)
                    result.success(null)
                }
                "isAutoCaptureEnabled" -> {
                    result.success(CentliNotificationListener.isAutoCaptureEnabled(this))
                }
                "showPendingConfirm" -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = call.arguments as? Map<String, Any?> ?: emptyMap()
                    val pendingId = args["pendingId"] as? String
                    val title = args["title"] as? String
                    if (pendingId.isNullOrBlank() || title.isNullOrBlank()) {
                        result.error("bad_args", "pendingId and title required", null)
                        return@setMethodCallHandler
                    }
                    val body = args["body"] as? String
                    ensurePostNotificationsPermission()
                    PendingConfirmNotifier.show(this, pendingId, title, body)
                    PaymentOverlayManager.showFromPendingId(this, pendingId)
                    result.success(null)
                }
                "showBudgetWarn" -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = call.arguments as? Map<String, Any?> ?: emptyMap()
                    val title = args["title"] as? String
                    val body = args["body"] as? String
                    val notifId = when (val raw = args["notifId"]) {
                        is Int -> raw
                        is Long -> raw.toInt()
                        is Number -> raw.toInt()
                        else -> null
                    }
                    if (title.isNullOrBlank() || body.isNullOrBlank() || notifId == null) {
                        result.error("bad_args", "notifId, title and body required", null)
                        return@setMethodCallHandler
                    }
                    ensurePostNotificationsPermission()
                    BudgetWarnNotifier.show(this, notifId, title, body)
                    result.success(null)
                }
                "isOverlayPermissionGranted" -> {
                    result.success(PaymentOverlayManager.hasPermission(this))
                }
                "isOverlayEnabled" -> {
                    result.success(PaymentOverlayManager.isEnabled(this))
                }
                "setOverlayEnabled" -> {
                    val enabled = call.arguments as? Boolean ?: true
                    PaymentOverlayManager.setEnabled(this, enabled)
                    result.success(null)
                }
                "openOverlayPermissionSettings" -> {
                    try {
                        PaymentOverlayManager.openPermissionSettings(this)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("open_failed", e.message, null)
                    }
                }
                "previewPaymentOverlay" -> {
                    // Debug APK only — release / non-debuggable builds are rejected.
                    if (!PaymentOverlayManager.isDebuggable(this)) {
                        result.error("not_debug", "仅 debug 包可用", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val id = PaymentOverlayManager.previewDebugOverlay(this)
                        if (id == null) {
                            // Common cause: no ledger row for fake pending insert.
                            result.error("no_ledger", "缺少账本，请先创建账本", null)
                        } else {
                            result.success(id)
                        }
                    } catch (e: Exception) {
                        result.error("preview_failed", e.message, null)
                    }
                }
                "cancelPendingConfirm" -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = call.arguments as? Map<String, Any?> ?: emptyMap()
                    val pendingId = args["pendingId"] as? String
                    if (pendingId.isNullOrBlank()) {
                        result.error("bad_args", "pendingId required", null)
                        return@setMethodCallHandler
                    }
                    PendingConfirmNotifier.cancel(this, pendingId)
                    result.success(null)
                }
                "cancelAllPendingConfirm" -> {
                    PendingConfirmNotifier.cancelAll(this)
                    result.success(null)
                }
                "nativeIngestCapture" -> {
                    // Dart 处理失败（异常/DB 不可用）时的兜底：由 native 自己写库 + 推送。
                    @Suppress("UNCHECKED_CAST")
                    val payload = (call.arguments as? Map<*, *>)?.entries
                        ?.associate { it.key.toString() to it.value } as? Map<String, Any?>
                    if (payload == null || payload["nativeIngested"] == true || payload["nativeDropped"] == true) {
                        result.success(null)
                    } else {
                        val app = applicationContext
                        captureWorker.execute {
                            val id = try {
                                NativeCaptureIngest.ingestAndNotify(app, payload)
                            } catch (e: Exception) {
                                Log.w("CentliMain", "fallback ingest failed", e)
                                CentliNotificationListener.enqueue(app, payload)
                                null
                            }
                            mainHandler.post { result.success(id) }
                        }
                    }
                }
                "isResurrectScheduled" -> {
                    result.success(CentliResurrect.isScheduled(this))
                }
                "isBatteryOptimizationIgnored" -> {
                    result.success(isBatteryOptimizationIgnored())
                }
                "openBatteryOptimizationSettings" -> {
                    try {
                        openBatteryOptimizationSettings()
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("open_failed", e.message, null)
                    }
                }
                "bridgeReady" -> {
                    dartBridgeReadyGlobal = true
                    dartCaptureReady = call.arguments as? Boolean ?: true
                    flushQueuedCaptures()
                    flushQueuedTraceCaptures()
                    flushQueuedOverlayActions()
                    flushQueuedPendingIntake()
                    flushQueuedOpenRoute()
                    // Dart 刚绑上 handler：立刻同步一次监听连接状态。
                    emitListenerStatus(this)
                    result.success(null)
                }
                "getDroppedNotifications" -> {
                    result.success(CentliNotificationListener.getDroppedNotifications(this))
                }
                "getCaptureDiagnostics" -> {
                    result.success(CentliNotificationListener.getCaptureDiagnostics(this))
                }
                "clearDroppedNotifications" -> {
                    CentliNotificationListener.clearDroppedNotifications(this)
                    result.success(null)
                }
                "recordDroppedNotification" -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = call.arguments as? Map<String, Any?> ?: emptyMap()
                    val pkg = args["pkg"] as? String ?: ""
                    val title = args["title"] as? String ?: ""
                    val reason = args["reason"] as? String ?: "weak"
                    if (pkg.isNotBlank()) {
                        CentliNotificationListener.recordDrop(this, pkg, title, reason)
                    }
                    result.success(null)
                }
                "listLaunchableApps" -> {
                    result.success(listLaunchableApps())
                }
                else -> result.notImplemented()
            }
        }

        // Do not flush capture queues here — Dart calls bridgeReady after handler bind (#10).
        mainHandler.post {
            deliverOpenRoute(intent)
            deliverPendingIntake(intent)
            maybePreviewPaymentOverlay(intent)
            if (isNotificationAccessGranted() &&
                CentliNotificationListener.isAutoCaptureEnabled(this)
            ) {
                // 回前台补绑：ensureAlive 内已 recoverBinding，勿再连打重置重试队列。
                CentliResurrect.ensureAlive(this)
            } else if (isNotificationAccessGranted() &&
                !CentliNotificationListener.isConnectedNow()
            ) {
                CentliNotificationListener.ensureRebind(this)
            } else if (!CentliNotificationListener.isAutoCaptureEnabled(this)) {
                CentliResurrect.cancel(this)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        appInForeground = true
        // 每次回前台都尽量把监听补上（已连接则 no-op；断开则 soft→force）。
        // 只走一条 recover 路径；ensureAlive 会再调 recoverBinding，合并后仍只排一次重试。
        if (isNotificationAccessGranted()) {
            if (CentliNotificationListener.isAutoCaptureEnabled(this)) {
                CentliResurrect.ensureAlive(this)
            } else {
                CentliNotificationListener.ensureRebind(this)
            }
        }
        flushQueuedCaptures()
        flushQueuedTraceCaptures()
        emitListenerStatus(this)
    }

    override fun onPause() {
        // 退到后台后 Flutter isolate 可能被挂起，通知改走 native 写库。
        appInForeground = false
        super.onPause()
    }

    override fun onStop() {
        super.onStop()
        // A live system binding does not need a watchdog alarm just for leaving the UI.
        CentliResurrect.ensureAlive(this)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        deliverOpenRoute(intent)
        deliverPendingIntake(intent)
        maybePreviewPaymentOverlay(intent)
    }

    override fun onDestroy() {
        updateChannel?.setMethodCallHandler(null)
        updateChannel = null
        if (methodChannel === activityChannel) {
            appInForeground = false
            dartBridgeReadyGlobal = false
            dartCaptureReady = false
            methodChannel = null
        }
        pendingDartBatch?.takeIf { it.channel === activityChannel }?.let {
            endDartBatch(it)
            flushCaptureQueueNatively(applicationContext)
        }
        activityChannel = null
        super.onDestroy()
    }

    private fun isPostNotificationsGranted(): Boolean {
        if (!hasPostNotificationRuntimePermission()) return false
        return getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() == true
    }

    private fun hasPostNotificationRuntimePermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED

    private fun ensurePostNotificationsPermission() {
        if (hasPostNotificationRuntimePermission()) return
        requestPermissions(
            arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
            REQ_POST_NOTIFICATIONS,
        )
    }

    /** Installed launchable apps for 「其它」规则包名选择（无需 QUERY_ALL_PACKAGES）。 */
    private fun listLaunchableApps(): List<Map<String, String>> {
        return try {
            val pm = packageManager
            val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
            val resolves = pm.queryIntentActivities(intent, 0)
            val out = ArrayList<Map<String, String>>(resolves.size)
            val seen = HashSet<String>()
            for (ri in resolves) {
                val pkg = ri.activityInfo?.packageName?.trim().orEmpty()
                if (pkg.isEmpty() || !seen.add(pkg)) continue
                val label = try {
                    ri.loadLabel(pm)?.toString()?.trim().orEmpty()
                } catch (_: Exception) {
                    ""
                }
                out.add(
                    mapOf(
                        "packageName" to pkg,
                        "label" to label.ifEmpty { pkg },
                    ),
                )
            }
            out.sortBy { it["label"]?.lowercase() ?: it["packageName"] ?: "" }
            out
        } catch (e: Exception) {
            Log.w("CentliMain", "listLaunchableApps failed", e)
            emptyList()
        }
    }

    /** System dialog for POST_NOTIFICATIONS (Android 13+). Completes [result]. */
    private fun requestPostNotificationsPermission(result: MethodChannel.Result) {
        if (isPostNotificationsGranted()) {
            result.success(true)
            return
        }
        if (hasPostNotificationRuntimePermission()) {
            // Older phones and OEMs can block app notifications in settings without a prompt.
            try {
                startActivity(
                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, packageName),
                )
            } catch (_: RuntimeException) {
                try {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                } catch (_: RuntimeException) {
                    // This OEM does not expose a compatible settings activity.
                }
            }
            result.success(false)
            return
        }
        // Drop previous waiter if any (should be rare).
        pendingPostNotifResult?.success(false)
        pendingPostNotifResult = result
        requestPermissions(
            arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
            REQ_POST_NOTIFICATIONS,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQ_POST_NOTIFICATIONS) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        val pending = pendingPostNotifResult
        pendingPostNotifResult = null
        pending?.success(granted)
    }

    private fun isNotificationAccessGranted(): Boolean =
        CentliNotificationListener.isNotificationAccessGranted(this)

    private fun flushQueuedCaptures() = flushCaptureQueueToDart(applicationContext)

    private fun flushQueuedTraceCaptures() {
        flushTraceQueueToDart(applicationContext)
    }

    private fun flushQueuedOverlayActions() {
        if (!dartBridgeReadyGlobal) return
        val queued = CentliNotificationListener.peekOverlayActionQueue(this)
        if (queued.isEmpty()) return
        val ch = methodChannel ?: return
        val keep = ArrayList<Map<String, Any?>>()
        for (payload in queued) {
            try {
                ch.invokeMethod("overlay_action", payload)
            } catch (e: Exception) {
                Log.w("CentliMain", "flush overlay_action item failed", e)
                keep.add(payload)
            }
        }
        if (keep.isEmpty()) {
            CentliNotificationListener.clearOverlayActionQueue(this)
        } else {
            // rewrite keep only
            CentliNotificationListener.clearOverlayActionQueue(this)
            for (item in keep) {
                CentliNotificationListener.enqueueOverlayAction(this, item)
            }
        }
        Log.i(
            "CentliMain",
            "flush overlay_action: sent=${queued.size - keep.size} keep=${keep.size}",
        )
    }

    private fun deliverOpenRoute(intent: Intent?) {
        if (intent == null) return
        val route = intent.getStringExtra(PendingConfirmNotifier.EXTRA_OPEN) ?: return
        val pendingId = intent.getStringExtra(PendingConfirmNotifier.EXTRA_PENDING_ID)
        val review = intent.getBooleanExtra(PendingConfirmNotifier.EXTRA_REVIEW, false)
        // Consume so rotation / recreate does not re-navigate.
        intent.removeExtra(PendingConfirmNotifier.EXTRA_OPEN)
        intent.removeExtra(PendingConfirmNotifier.EXTRA_PENDING_ID)
        intent.removeExtra(PendingConfirmNotifier.EXTRA_REVIEW)
        val payload = hashMapOf<String, Any?>(
            "route" to route,
            "pendingId" to pendingId,
            "review" to review,
        )
        // Cold start often delivers the intent before Dart binds the channel.
        if (!dartBridgeReadyGlobal || methodChannel == null) {
            queuedOpenRoute = payload
            return
        }
        invokeOpenRoute(payload)
    }

    private fun flushQueuedOpenRoute() {
        val payload = queuedOpenRoute ?: return
        queuedOpenRoute = null
        invokeOpenRoute(payload)
    }

    private fun invokeOpenRoute(payload: Map<String, Any?>) {
        val ch = methodChannel ?: run {
            queuedOpenRoute = payload
            return
        }
        mainHandler.post {
            try {
                ch.invokeMethod("open_route", payload)
            } catch (_: Exception) {
                queuedOpenRoute = payload
            }
        }
    }



    private fun deliverPendingIntake(intent: Intent?) {
        val payload = PendingIntakeIntents.fromIntent(this, intent) ?: return
        intent?.action = Intent.ACTION_MAIN
        intent?.data = null
        intent?.removeExtra(Intent.EXTRA_TEXT)
        intent?.removeExtra(Intent.EXTRA_STREAM)
        intent?.removeExtra(Intent.EXTRA_SUBJECT)
        val ch = methodChannel
        if (ch == null) {
            PendingIntakeIntents.enqueue(this, payload)
            return
        }
        mainHandler.post {
            try {
                ch.invokeMethod("pending_intake", payload.toMap())
            } catch (_: Exception) {
                PendingIntakeIntents.enqueue(this, payload)
            }
        }
    }

    private fun flushQueuedPendingIntake() {
        if (!dartBridgeReadyGlobal) return
        val payload = PendingIntakeIntents.drain(this) ?: return
        val ch = methodChannel ?: run {
            PendingIntakeIntents.enqueue(this, payload)
            return
        }
        mainHandler.post {
            try {
                ch.invokeMethod("pending_intake", payload.toMap())
            } catch (_: Exception) {
                PendingIntakeIntents.enqueue(this, payload)
            }
        }
    }

    private fun isBatteryOptimizationIgnored(): Boolean {
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    private fun openBatteryOptimizationSettings() {
        // Prefer app-specific request; fall back to list.
        try {
            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:$packageName")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            return
        } catch (_: Exception) {
            // Fall through.
        }
        try {
            startActivity(
                Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        } catch (_: Exception) {
            startActivity(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.parse("package:$packageName")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                },
            )
        }
    }


    /** Debug intent: ${applicationId}.ACTION_PREVIEW_PAYMENT_OVERLAY (debug manifest). */
    private fun maybePreviewPaymentOverlay(intent: Intent?) {
        if (intent?.action != ACTION_PREVIEW_PAYMENT_OVERLAY) return
        if (!PaymentOverlayManager.isDebuggable(this)) {
            Log.w("CentliMain", "preview overlay intent ignored: not debuggable")
            return
        }
        mainHandler.post {
            val id = PaymentOverlayManager.previewDebugOverlay(this)
            Log.i("CentliMain", "previewPaymentOverlay via intent id=$id")
        }
    }

    companion object {
        const val CHANNEL_NAME = "centli/notification_capture"
        val ACTION_PREVIEW_PAYMENT_OVERLAY: String
            get() = "${BuildConfig.APPLICATION_ID}.ACTION_PREVIEW_PAYMENT_OVERLAY"
        private const val REQ_POST_NOTIFICATIONS = 4201

        @Volatile
        private var methodChannel: MethodChannel? = null

        @Volatile
        private var dartBridgeReadyGlobal = false

        @Volatile
        private var dartCaptureReady = false

        private val captureMainHandler = Handler(Looper.getMainLooper())
        private val captureWorker = Executors.newSingleThreadExecutor { task ->
            Thread(task, "centli-notification-ingest")
        }

        // The dispatcher runs on the main thread; never send a batch to both ingesters.
        private class DartCaptureBatch(val channel: MethodChannel) {
            var timeout: Runnable? = null
        }
        private var pendingDartBatch: DartCaptureBatch? = null
        private var nativeFlushRunning = false
        private var retryCaptureQueue: Runnable? = null
        private var queueRetryIndex = 0
        private val queueRetryDelays = longArrayOf(3_000L, 9_000L, 24_000L)

        /** True only while [MainActivity] is resumed (UI visible). */
        @Volatile
        private var appInForeground = false

        @Volatile
        private var queuedOpenRoute: Map<String, Any?>? = null

        @JvmStatic
        fun isDartBridgeReady(): Boolean = dartBridgeReadyGlobal

        /** Push NLS connection phase to Flutter (and no-op if engine gone). */
        @JvmStatic
        fun emitListenerStatus(context: android.content.Context, snapshot: Map<String, Any?>? = null) {
            val payload = snapshot ?: CentliNotificationListener.statusSnapshot(context)
            val ch = methodChannel
            if (ch == null || !dartBridgeReadyGlobal) {
                Log.d("CentliMain", "listener_status deferred (bridge not ready) phase=${payload["phase"]}")
                return
            }
            captureMainHandler.post {
                if (methodChannel !== ch || !dartBridgeReadyGlobal) return@post
                try {
                    ch.invokeMethod("listener_status", payload)
                } catch (e: Exception) {
                    Log.w("CentliMain", "listener_status failed", e)
                }
            }
        }

        /** Native SQLite wrote pending/txn — refresh Drift watchers when Flutter is up. */
        /** True while [MainActivity] is resumed (UI visible). */
        @JvmStatic
        fun isAppInForeground(): Boolean = appInForeground

        /**
         * App 前台时由 [PaymentOverlayManager] 调用：走 Flutter open_route 应用内确认，
         * 不盖系统浮层。
         */
        @JvmStatic
        fun requestInAppPendingReview(pendingId: String) {
            if (pendingId.isBlank()) return
            val payload = hashMapOf<String, Any?>(
                "route" to "/home/pending",
                "pendingId" to pendingId,
                "review" to true,
            )
            val ch = methodChannel
            if (ch == null || !dartBridgeReadyGlobal) {
                queuedOpenRoute = payload
                Log.d("CentliMain", "in-app review queued (bridge not ready) id=$pendingId")
                return
            }
            Handler(Looper.getMainLooper()).post {
                try {
                    ch.invokeMethod("open_route", payload)
                } catch (e: Exception) {
                    queuedOpenRoute = payload
                    Log.w("CentliMain", "in-app review failed; queued", e)
                }
            }
        }

        @JvmStatic
        fun notifyPendingDbChanged() {
            val ch = methodChannel
            if (ch == null || !dartBridgeReadyGlobal) {
                Log.d("CentliMain", "pending_db_changed deferred (bridge not ready)")
                return
            }
            Handler(Looper.getMainLooper()).post {
                try {
                    ch.invokeMethod("pending_db_changed", null)
                } catch (e: Exception) {
                    Log.w("CentliMain", "pending_db_changed failed", e)
                }
            }
        }

        /** Keep SQLite and notification recognition off the service/main callback thread. */
        @JvmStatic
        fun emitNotificationCapture(context: Context, payload: Map<String, Any?>) {
            val app = context.applicationContext
            captureWorker.execute {
                if (!CentliNotificationListener.isAutoCaptureEnabled(app)) return@execute
                val outcome = try {
                    NativeCaptureIngest.ingestAndNotify(app, payload)
                    NativeCaptureIngest.takeLastOutcome()
                } catch (e: Exception) {
                    Log.w("CentliMain", "native ingest failed; queued", e)
                    CentliNotificationListener.enqueue(app, payload)
                    NativeCaptureIngest.OUTCOME_QUEUED
                }
                when (outcome) {
                    NativeCaptureIngest.OUTCOME_SOFT_ALLOW ->
                        captureMainHandler.post { flushCaptureQueueToDart(app) }
                    NativeCaptureIngest.OUTCOME_QUEUED -> captureMainHandler.post {
                        flushCaptureQueueToDart(app)
                        if (!dartCaptureReady || !appInForeground) scheduleCaptureQueueRetry(app)
                    }
                    else -> deliverTrace(app, payload, outcome)
                }
            }
        }

        private fun deliverTrace(context: Context, payload: Map<String, Any?>, outcome: String) {
            val enriched = HashMap(payload)
            enriched["nativeIngested"] = outcome == NativeCaptureIngest.OUTCOME_INSERTED
            if (outcome != NativeCaptureIngest.OUTCOME_INSERTED) {
                enriched["nativeDropped"] = true
                enriched["dropReason"] = outcome
            }
            captureMainHandler.post {
                val ch = methodChannel
                if (ch != null && dartCaptureReady && appInForeground) {
                    try {
                        ch.invokeMethod("notification_capture", enriched)
                        return@post
                    } catch (e: RuntimeException) {
                        Log.w("CentliMain", "trace delivery failed; queued", e)
                    }
                }
                CentliNotificationListener.enqueueTrace(context, enriched)
            }
        }

        private fun flushTraceQueueToDart(app: Context) {
            if (!dartCaptureReady || !appInForeground) return
            val ch = methodChannel ?: return
            val queued = CentliNotificationListener.peekTraceQueue(app)
            if (queued.isEmpty()) return
            val keep = ArrayList<Map<String, Any?>>()
            for (payload in queued) {
                try {
                    ch.invokeMethod("notification_capture", payload)
                } catch (e: RuntimeException) {
                    Log.w("CentliMain", "flush trace item failed", e)
                    keep.add(payload)
                }
            }
            CentliNotificationListener.replaceTraceQueue(app, keep)
        }

        private fun flushCaptureQueueToDart(app: Context, attempted: Set<String> = emptySet()) {
            val ch = methodChannel ?: return
            if (!dartCaptureReady || !appInForeground || pendingDartBatch != null || nativeFlushRunning ||
                !CentliNotificationListener.isAutoCaptureEnabled(app) ||
                !CentliNotificationListener.isNotificationAccessGranted(app)
            ) return
            val queueId = NotificationCapturePolicy.QUEUE_ID
            val queued = CentliNotificationListener.peekQueue(app)
            if (queued.isEmpty()) {
                resetCaptureQueueRetry()
                return
            }
            val batch = queued
                .filter { (it[queueId] as? String) !in attempted }
                .take(6)
            if (batch.isEmpty()) return
            val ids = batch.mapNotNull { it[queueId] as? String }.toSet()
            val token = DartCaptureBatch(ch)
            pendingDartBatch = token
            // Dart bounds each item at 20s, but a detached/stalled engine may never
            // reply at all. Give that batch its whole budget before releasing it.
            val timeout = Runnable {
                if (endDartBatch(token)) {
                    Log.w("CentliMain", "capture acknowledgement timed out; keeping queue")
                    scheduleCaptureQueueRetry(app)
                }
            }
            token.timeout = timeout
            captureMainHandler.postDelayed(timeout, 5_000L + batch.size * 21_000L)
            try {
                ch.invokeMethod("notification_capture_flush", batch, object : MethodChannel.Result {
                    override fun success(result: Any?) {
                        if (!endDartBatch(token)) return
                        val acknowledged = NotificationCapturePolicy.acknowledgedIds(ids, result)
                        if (acknowledged == null) {
                            Log.w("CentliMain", "invalid capture acknowledgement; keeping queue")
                            scheduleCaptureQueueRetry(app)
                            return
                        }
                        CentliNotificationListener.acknowledgeQueue(app, acknowledged)
                        if (acknowledged.size < ids.size) scheduleCaptureQueueRetry(app)
                        // Drain new arrivals too, but do not spin on failed items.
                        flushCaptureQueueToDart(app, attempted + ids)
                    }

                    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
                        if (!endDartBatch(token)) return
                        Log.w("CentliMain", "capture acknowledgement failed ($errorCode); keeping queue")
                        scheduleCaptureQueueRetry(app)
                    }

                    override fun notImplemented() {
                        if (!endDartBatch(token)) return
                        Log.w("CentliMain", "capture acknowledgement unavailable; keeping queue")
                    }
                })
            } catch (e: RuntimeException) {
                if (endDartBatch(token)) scheduleCaptureQueueRetry(app)
                Log.w("CentliMain", "capture flush failed; keeping queue", e)
            }
        }

        private fun endDartBatch(token: DartCaptureBatch): Boolean {
            if (pendingDartBatch !== token) return false
            token.timeout?.let(captureMainHandler::removeCallbacks)
            pendingDartBatch = null
            return true
        }

        private fun scheduleCaptureQueueRetry(app: Context) {
            if (retryCaptureQueue != null || queueRetryIndex >= queueRetryDelays.size) return
            val retry = Runnable {
                retryCaptureQueue = null
                flushCaptureQueueNatively(app)
            }
            retryCaptureQueue = retry
            captureMainHandler.postDelayed(retry, queueRetryDelays[queueRetryIndex++])
        }

        private fun resetCaptureQueueRetry() {
            retryCaptureQueue?.let(captureMainHandler::removeCallbacks)
            retryCaptureQueue = null
            queueRetryIndex = 0
        }

        @JvmStatic
        fun emitOverlayAction(context: android.content.Context, payload: Map<String, Any?>) {
            val ch = methodChannel
            if (ch != null && dartBridgeReadyGlobal) {
                Handler(Looper.getMainLooper()).post {
                    try {
                        ch.invokeMethod("overlay_action", payload)
                    } catch (e: Exception) {
                        Log.w("CentliMain", "overlay_action emit failed; queue", e)
                        CentliNotificationListener.enqueueOverlayAction(context, payload)
                    }
                }
            } else {
                CentliNotificationListener.enqueueOverlayAction(context, payload)
                Log.d(
                    "CentliMain",
                    "overlay_action queued action=${payload["action"]} bridge=$dartBridgeReadyGlobal",
                )
            }
        }

        /**
         * Drain SharedPreferences queue through native ingest (no Flutter needed).
         * softAllow / 需重试项留在队列给 Dart；已入库或确定丢弃的从队列移除。
         */
        @JvmStatic
        fun flushCaptureQueueNatively(context: Context) {
            val app = context.applicationContext
            if (nativeFlushRunning || pendingDartBatch != null ||
                !CentliNotificationListener.isAutoCaptureEnabled(app) ||
                !CentliNotificationListener.isNotificationAccessGranted(app)
            ) return
            if (dartCaptureReady && appInForeground) {
                flushCaptureQueueToDart(app)
                return
            }
            val batch = CentliNotificationListener.peekQueue(app)
            if (batch.isEmpty()) {
                resetCaptureQueueRetry()
                return
            }
            nativeFlushRunning = true
            captureWorker.execute {
                var retry = false
                try {
                    val acknowledged = HashSet<String>()
                    for (head in batch) {
                        if (!CentliNotificationListener.isAutoCaptureEnabled(app)) break
                        try {
                            val tagged = HashMap(head)
                            tagged["__centliFlush"] = true
                            NativeCaptureIngest.ingestAndNotify(app, tagged)
                            val outcome = NativeCaptureIngest.takeLastOutcome()
                            if (outcome == NativeCaptureIngest.OUTCOME_QUEUED) retry = true
                            if (outcome != NativeCaptureIngest.OUTCOME_SOFT_ALLOW &&
                                outcome != NativeCaptureIngest.OUTCOME_QUEUED
                            ) {
                                (head[NotificationCapturePolicy.QUEUE_ID] as? String)?.let(acknowledged::add)
                                deliverTrace(app, head, outcome)
                            }
                        } catch (e: Exception) {
                            retry = true
                            Log.w("CentliMain", "native flush item failed; keeping queue entry", e)
                        }
                    }
                    CentliNotificationListener.acknowledgeQueue(app, acknowledged)
                } finally {
                    captureMainHandler.post {
                        nativeFlushRunning = false
                        if (retry) scheduleCaptureQueueRetry(app)
                        flushCaptureQueueToDart(app)
                    }
                }
            }
        }
    }
}

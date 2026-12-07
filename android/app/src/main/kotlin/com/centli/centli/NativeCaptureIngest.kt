package com.centli.centli

import android.content.Context
import android.database.sqlite.SQLiteConstraintException
import android.database.sqlite.SQLiteDatabase
import android.os.Handler
import android.os.Looper
import android.util.Log
import java.io.File
import java.util.UUID
import java.util.regex.Pattern

/**
 * Writes payment captures into Flutter/Drift centli.sqlite when Flutter is not alive.
 * Path: context.getDir("flutter") / centli.sqlite (path_provider getApplicationDocumentsDirectory).
 */
object NativeCaptureIngest {
    private const val TAG = "CentliNativeIngest"
    private const val DB_NAME = "centli.sqlite"

    const val OUTCOME_INSERTED = "inserted"
    const val OUTCOME_SOFT_ALLOW = "softAllow"
    const val OUTCOME_DROPPED = "dropped"
    const val OUTCOME_QUEUED = "queued"

    // ThreadLocal.withInitial is API 26; notification capture supports API 24+.
    private val lastOutcome = ThreadLocal<String>()

    /** 最近一次 [ingestAndNotify] 结果（供 native flush 区分 softAllow / 丢弃）。 */
    fun takeLastOutcome(): String {
        val v = lastOutcome.get() ?: OUTCOME_DROPPED
        lastOutcome.remove()
        return v
    }

    /** 是否已有可写入的当前记账本（至少打开过一次 App 完成初始化）。 */
    fun isLedgerReady(context: Context): Boolean {
        val dbFile = File(
            context.applicationContext.getDir("flutter", Context.MODE_PRIVATE),
            DB_NAME,
        )
        if (!dbFile.exists()) return false
        var db: SQLiteDatabase? = null
        return try {
            db = SQLiteDatabase.openDatabase(
                dbFile.absolutePath,
                null,
                SQLiteDatabase.OPEN_READONLY,
            )
            val id = querySetting(db, "current_ledger_id")
            !id.isNullOrBlank()
        } catch (_: Exception) {
            false
        } finally {
            try {
                db?.close()
            } catch (_: Exception) {
            }
        }
    }

    fun ingestAndNotify(context: Context, payload: Map<String, Any?>): String? {
        lastOutcome.set(OUTCOME_DROPPED)
        if (!CentliNotificationListener.isAutoCaptureEnabled(context)) return null
        val pkg = payload["pkg"] as? String ?: return null
        val title = (payload["title"] as? String).orEmpty()
        val text = (payload["text"] as? String).orEmpty()
        if (title.isBlank() && text.isBlank()) return null
        if (UNSETTLED_STATUS.containsMatchIn("$title $text")) {
            Log.i(TAG, "drop unsettled notification pkg=$pkg")
            return null
        }

        // Strict: only payment-success style notices (aligned with Dart noti_templates).
        val match = matchPaymentRule(context, pkg, title, text)
        if (match == null) {
            Log.i(TAG, "drop non-payment pkg=$pkg")
            return null
        }
        // Soft-allow and hardcode paths may have null direction → default out.
        val direction = match.direction ?: "out"
        Log.d(TAG, "rule match direction=$direction soft=${match.softAllow}")
        // T2-4: carry direction on payload for queue / Flutter flush.
        val enriched = HashMap(payload)
        enriched["direction"] = direction
        @Suppress("UNCHECKED_CAST")
        (payload as? MutableMap<String, Any?>)?.put("direction", direction)

        val whenMs = when (val w = payload["when"]) {
            is Long -> w
            is Int -> w.toLong()
            is Number -> w.toLong()
            else -> System.currentTimeMillis()
        }

        // 仅加入监听、尚无规则：只入队等 Flutter 精炼，不直接落待确认（避免滥入）。
        if (match.softAllow) {
            lastOutcome.set(OUTCOME_SOFT_ALLOW)
            // Native flush 传 __centliFlush：不再二次入队（由 flush 把条目留给 Dart）。
            if (payload["__centliFlush"] == true) {
                Log.i(TAG, "softAllow during flush — keep for Dart pkg=$pkg")
                return null
            }
            Log.i(TAG, "softAllow enqueue-only pkg=$pkg")
            CentliNotificationListener.enqueue(context, enriched)
            return null
        }

        val dbFile = File(context.applicationContext.getDir("flutter", Context.MODE_PRIVATE), DB_NAME)
        if (!dbFile.exists()) {
            Log.w(TAG, "DB missing at ${dbFile.absolutePath}; queueing")
            lastOutcome.set(OUTCOME_QUEUED)
            if (payload["__centliFlush"] != true) {
                CentliNotificationListener.enqueue(context, enriched)
            }
            return null
        }

        var db: SQLiteDatabase? = null
        try {
            db = SQLiteDatabase.openDatabase(
                dbFile.absolutePath, null, SQLiteDatabase.OPEN_READWRITE,
            )
            db.rawQuery("PRAGMA busy_timeout=3000", null).close()

            // 与监听开关同源：以 SharedPreferences 为准（磁贴/Flutter 都写这里）。
            // 勿只读 app_settings：磁贴开了但 Drift 缓存未刷时会误判为关闭。
            if (!CentliNotificationListener.isAutoCaptureEnabled(context)) {
                Log.i(TAG, "auto_capture_enabled=false (prefs); skip")
                return null
            }

            val ledgerId = querySetting(db, "current_ledger_id")
            if (ledgerId.isNullOrBlank()) {
                Log.w(TAG, "no current_ledger_id; queueing")
                lastOutcome.set(OUTCOME_QUEUED)
                if (payload["__centliFlush"] != true) {
                    CentliNotificationListener.enqueue(context, enriched)
                }
                return null
            }

            val parsed = match.parsed ?: parseAmount(title, text)
            val merchant = parsed.merchant
            val amountMinor = parsed.amountMinor
            val currency = parsed.currency
            val parseOk = amountMinor != null && parsed.certain && match.direction != null
            val notifKey = (payload["key"] as? String)?.takeIf { it.isNotBlank() }
            val postTime = (payload["postTime"] as? Number)?.toLong()
            val dedupe = NotificationCapturePolicy.systemEventKey(
                pkg, notifKey, postTime, NotificationCapturePolicy.postContentHash(title, text),
            ) ?: buildLegacyDedupeKey(
                pkg, title, text, amountMinor, whenMs, parseOk, notifKey,
            )

            if (existsDedupe(db, dedupe)) return null

            val suggestedAccount = resolveSuggestedAccount(
                db, ledgerId, pkg, match.accountHint,
            )
            val id = UUID.randomUUID().toString()
            val now = System.currentTimeMillis()
            try {
                db.execSQL(
                    """
                    INSERT INTO pending_captures(
                      id, ledger_id, source_pkg, raw_title, raw_text,
                      amount_minor, currency, note, happen_at,
                      suggested_category_id, suggested_account_id,
                      status, dedupe_key, parse_ok, direction,
                      created_at, updated_at
                    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
                    """.trimIndent(),
                    arrayOf<Any?>(
                        id, ledgerId, pkg, title.ifBlank { null }, text,
                        amountMinor, currency, merchant, whenMs,
                        null, suggestedAccount, "pending", dedupe,
                        if (parseOk) 1 else 0, direction, now, now,
                    ),
                )
            } catch (e: SQLiteConstraintException) {
                // Dart can persist the same event between our existence check and INSERT.
                if (existsDedupe(db, dedupe)) return null
                throw e
            }
            lastOutcome.set(OUTCOME_INSERTED)
            presentPending(context, id, pkg, title, text, amountMinor, currency, merchant, direction)
            return id
        } catch (e: Exception) {
            Log.e(TAG, "native ingest failed", e)
            lastOutcome.set(OUTCOME_QUEUED)
            if (payload["__centliFlush"] != true) {
                CentliNotificationListener.enqueue(context, enriched)
            }
            return null
        } finally {
            try { db?.close() } catch (_: Exception) {}
        }
    }

    /**
     * A blocked push/overlay must not mark an already committed capture as a failed write.
     * Overlay state and Flutter navigation are main-thread only.
     */
    private fun presentPending(
        context: Context,
        id: String,
        pkg: String,
        title: String,
        text: String,
        amountMinor: Int?,
        currency: String,
        merchant: String?,
        direction: String,
    ) {
        val app = context.applicationContext
        Handler(Looper.getMainLooper()).post {
            MainActivity.notifyPendingDbChanged()
            if (!CentliNotificationListener.isAutoCaptureEnabled(app)) return@post
            try {
                showPending(app, id, pkg, title, text, amountMinor, currency, merchant, direction)
            } catch (e: RuntimeException) {
                Log.w(TAG, "pending capture saved; presentation failed", e)
            }
        }
    }

    private fun showPending(
        context: Context,
        id: String,
        pkg: String,
        title: String,
        text: String,
        amountMinor: Int?,
        currency: String,
        merchant: String?,
        direction: String,
    ) {
        // 资产锁开启：通知栏不暴露金额/商户（悬浮窗/FSI 已在别处拦截）。
        val lockOn = PaymentOverlayManager.isAppLockEnabled(context)
        val keyguardLocked = context.getSystemService(android.app.KeyguardManager::class.java)
            ?.isKeyguardLocked == true
        val pushTitle = when {
            lockOn -> "待确认记账"
            amountMinor != null -> "待确认 ${formatYuan(currency, amountMinor)}"
            amountCandidates(title, text).size >= 2 -> "待确认 · 多个金额待选"
            else -> "待确认"
        }
        val pushBody = if (lockOn) null else merchant
        // 锁屏禁止 FSI 抢跑；无悬浮窗权限时才挂 FSI 兜底。
        val overlayLaunch = when {
            lockOn || keyguardLocked -> null
            !PaymentOverlayManager.hasPermission(context) ->
                PaymentOverlayActivity.launchIntent(
                    context,
                    pendingId = id,
                    amountMinor = amountMinor,
                    currency = currency,
                    sourcePkg = pkg,
                    merchant = merchant,
                    direction = direction,
                )
            else -> null
        }
        try {
            PendingConfirmNotifier.show(
                context,
                id,
                pushTitle,
                pushBody,
                overlayLaunch = overlayLaunch,
                secretLockscreen = lockOn,
            )
        } catch (e: RuntimeException) {
            Log.w(TAG, "system denied pending confirmation notification", e)
        }
        PaymentOverlayManager.showPending(
            context,
            pendingId = id,
            amountMinor = amountMinor,
            currency = currency,
            sourcePkg = pkg,
            merchant = merchant,
            direction = direction,
            rawTitle = title,
            rawText = text,
        )
    }


    private fun querySetting(db: SQLiteDatabase, key: String): String? {
        db.rawQuery(
            "SELECT value FROM app_settings WHERE key=? LIMIT 1",
            arrayOf(key),
        ).use { c ->
            return if (c.moveToFirst()) c.getString(0) else null
        }
    }

    /** Align Dart [defaultAccountIdForPkg]: map[hint]/map[pkg] → 名匹配 → 首个账户. */
    fun resolveSuggestedAccount(
        db: SQLiteDatabase,
        ledgerId: String,
        pkg: String,
        hint: String?,
    ): String? {
        val mapRaw = querySetting(db, "capture_account_map")
        if (!mapRaw.isNullOrBlank()) {
            try {
                val o = org.json.JSONObject(mapRaw)
                val keys = buildList {
                    val h = hint?.trim().orEmpty()
                    if (h.isNotEmpty()) add(h)
                    if (pkg.isNotBlank()) add(pkg)
                }
                for (k in keys) {
                    val id = o.optString(k).trim()
                    if (id.isNotEmpty() && accountActive(db, ledgerId, id)) return id
                }
            } catch (e: Exception) {
                Log.w(TAG, "capture_account_map parse failed", e)
            }
        }
        val preferName = when {
            hint == "alipay" || pkg.contains("Alipay", ignoreCase = true) -> "支付宝"
            hint == "wechat" || pkg.contains("tencent.mm") -> "微信"
            else -> null
        }
        if (preferName != null) {
            db.rawQuery(
                "SELECT id FROM accounts WHERE ledger_id=? AND name=? AND archived=0 LIMIT 1",
                arrayOf(ledgerId, preferName),
            ).use { c ->
                if (c.moveToFirst()) return c.getString(0)
            }
        }
        db.rawQuery(
            "SELECT id FROM accounts WHERE ledger_id=? AND archived=0 ORDER BY sort_order ASC LIMIT 1",
            arrayOf(ledgerId),
        ).use { c ->
            if (c.moveToFirst()) return c.getString(0)
        }
        return null
    }

    private fun accountActive(db: SQLiteDatabase, ledgerId: String, id: String): Boolean {
        db.rawQuery(
            "SELECT 1 FROM accounts WHERE id=? AND ledger_id=? AND archived=0 LIMIT 1",
            arrayOf(id, ledgerId),
        ).use { c ->
            return c.moveToFirst()
        }
    }

    private fun existsDedupe(db: SQLiteDatabase, key: String): Boolean {
        // A system post is immutable identity for its original row, even after review.
        // Legacy keys lacked post time and only live pending rows may block reuse.
        val stable = NotificationCapturePolicy.isSystemEventKey(key)
        db.rawQuery(
            "SELECT 1 FROM pending_captures WHERE dedupe_key=?${if (stable) "" else " AND status='pending'"} LIMIT 1",
            arrayOf(key),
        ).use { c ->
            if (c.moveToFirst()) return true
        }
        if (stable) return false
        // Retire leftover unique keys on confirmed/ignored (legacy rows).
        db.rawQuery(
            "SELECT id, dedupe_key FROM pending_captures WHERE dedupe_key=? AND status!='pending'",
            arrayOf(key),
        ).use { c ->
            while (c.moveToNext()) {
                val id = c.getString(0)
                val old = c.getString(1) ?: continue
                val retired =
                    if (old.startsWith("done|")) old
                    else if (old.length <= 120) "done|$id|$old" else "done|$id"
                if (retired != old) {
                    db.execSQL(
                        "UPDATE pending_captures SET dedupe_key=?, updated_at=? WHERE id=?",
                        arrayOf(retired, System.currentTimeMillis(), id),
                    )
                }
            }
        }
        return false
    }

    private fun buildLegacyDedupeKey(
        pkg: String,
        title: String,
        text: String,
        amountMinor: Int?,
        whenMs: Long,
        parseOk: Boolean,
        notifKey: String?,
    ): String {
        // Content fingerprint: WeChat/Alipay often reuse StatusBarNotification.key
        // for successive payments — key alone would collapse them into one pending.
        val tip = "$title\n$text".trim().replace(Regex("\\s+"), "")
        val tipKey = if (tip.isEmpty()) "empty" else Integer.toHexString(tip.hashCode())
        val amt = amountMinor?.toString() ?: "na"
        val bucket = whenMs / 120000L
        if (!notifKey.isNullOrBlank()) {
            return "$pkg|nk|$notifKey|$amt|$tipKey"
        }
        if (!parseOk || amountMinor == null) {
            return "$pkg|raw|$tipKey|$bucket"
        }
        // Same amount within 2 minutes still distinct when body differs.
        return "$pkg|$amountMinor|$bucket|$tipKey"
    }

    private data class Parsed(
        val amountMinor: Int?,
        val currency: String,
        val merchant: String?,
        val certain: Boolean = true,
    )

    // G29.1 + AutoBookKeeping：未成交/失败类一律丢弃。
    private val IGNORE_NON_BILL: Pattern = Pattern.compile(
        "待支付|未支付|还未支付|支付失败|付款失败|扣款失败|交易关闭|自动取消|" +
            "验证码|登录提醒|配置更新",
    )
    // Fallback 与 Dart v11 标题门控对齐（不含「余额」，避免余额变动误抓）。
    private val MUST_TITLE: Pattern = Pattern.compile(
        "交易|支付|付款|收款|退款|退回|已退|红包|转账|扣款|消费|入账|到账|支出|" +
            "还款|还清|代扣|缴费|充值|买单|付款码|汇款|转出|转入|收到|转账成功|已转账|" +
            "动账|借记卡动账|交易提醒",
    )
    private val EXCLUDE_COMMON: Pattern = Pattern.compile(
        "验证码|登录|朋友圈|微信消息|发来一条|会话|拍了拍|互动消息|新的朋友|群聊|" +
            "语音通话|视频通话|收到一条|发来一个红包|领取了你的红包|服务通知|余额宝收益|生活号|" +
            "待还|应还|请于|即将到期|还款提醒|账单提醒|账单日|还款日|" +
            "会员积分|积分待领取|兑换权益|出行进阶卡|出行券|开通出行|退款规则|退款路径|" +
            "城乡居民医保|医保缴费开始",
    )
    private val EXPENSE_HINT: Pattern = Pattern.compile(
        "支出|付款|支付|消费|扣款|转出|提现|买单|代扣|还款|还清|汇款|缴费|充值",
    )
    private val INCOME_HINT: Pattern = Pattern.compile(
        "退款|退回|已退|收入|收款|到账|入账|转入|收到|对方已转账|对方已收款|" +
            "向你转账|转账给你|你领取了.+红包|收到.+转账",
    )
    private val OUTGOING_TRANSFER_HINT: Pattern = Pattern.compile(
        "你(?:已)?(?:向.{0,12})?转账(?:给|至|到)|已向.{0,12}转账|" +
            "你发起了.{0,12}转账|发起.{0,4}转账|转出",
    )

    /** Align Dart [inferCaptureDirection]: body first, then title; income beats expense. */
    private fun inferCaptureDirection(title: String, text: String): String? {
        fun hint(s: String): String? {
            if (s.isBlank()) return null
            val income = INCOME_HINT.matcher(s).find()
            val outgoingTransfer = OUTGOING_TRANSFER_HINT.matcher(s).find()
            if (income && outgoingTransfer) return null
            if (income) return "in"
            if (outgoingTransfer || EXPENSE_HINT.matcher(s).find()) return "out"
            return null
        }
        return hint(text) ?: hint(title)
    }

    private data class RuleMatch(
        val direction: String?,
        val softAllow: Boolean = false,
        val accountHint: String? = null,
        val parsed: Parsed? = null,
    )

    /**
     * Match against Dart-synced rules_json (Scheme A).
     * - Valid rules for pkg → must/exclude from rule; first hit wins
     * - No rule for pkg → soft allow (enqueue; Dart refines when alive)
     * - Empty/bad JSON → fallback to alipay/wechat hardcode only
     * Returns null to drop.
     */
    /** 通用壳标题：OEM 折叠/锁屏常不带支付词。 */
    private fun isGenericNotificationTitle(title: String): Boolean {
        val t = title.trim()
        if (t.isEmpty()) return true
        if (t == "支付宝" || t == "微信" || t == "微信支付" || t == "中国银行" || t == "中行") {
            return true
        }
        if (t == "消息" || t == "通知" || t == "服务通知") return true
        if (t.contains("条消息") || t.contains("条新通知") || t.contains("条通知")) return true
        return false
    }

    private fun matchPaymentRule(
        context: Context,
        pkg: String,
        title: String,
        text: String,
    ): RuleMatch? {
        val body = "$title\n$text"
        val compact = body.replace(Regex("\\s+"), "")
        if (IGNORE_NON_BILL.matcher(compact).find()) {
            Log.i(TAG, "drop ignore-non-bill pkg=$pkg")
            return null
        }
        val rules = loadRules(context)
        if (rules == null) {
            // Fallback：只看标题门控（对齐 v11），收支看正文。
            if (EXCLUDE_COMMON.matcher(title).find()) return null
            if (!MUST_TITLE.matcher(title).find()) {
                val titleHit = (pkg.contains("tencent.mm") && title.contains("微信支付")) ||
                    (pkg.contains("Alipay") && (title.contains("交易提醒") || title.contains("交易通知")))
                val bodyHit = isGenericNotificationTitle(title) &&
                    MUST_TITLE.matcher(body).find() &&
                    hasPaymentAmount(title, text)
                if (!titleHit && !bodyHit) return null
            }
            val hint = when {
                pkg.contains("Alipay", ignoreCase = true) -> "alipay"
                pkg.contains("tencent.mm") -> "wechat"
                else -> null
            }
            return RuleMatch(
                direction = inferCaptureDirection(title, text),
                accountHint = hint,
            )
        }
        val forPkg = rules.filter { it.pkg == pkg }
        if (forPkg.isEmpty()) {
            // Soft allow: watched custom package with no rule body yet
            return RuleMatch(direction = "out", softAllow = true)
        }
        for (rule in forPkg) {
            try {
                if (rule.title != null && !Pattern.compile(rule.title).matcher(title).find()) {
                    continue
                }
                val keyword = if (rule.matchOn == "body") body else title
                val must = rule.must
                // AI-distilled exclude: must hit → drop (never soft-allow / capture).
                if (rule.drop) {
                    if (!must.isNullOrBlank() &&
                        Pattern.compile(must).matcher(keyword).find()
                    ) {
                        Log.i(TAG, "drop by exclude rule id=${rule.id} pkg=$pkg")
                        return null
                    }
                    continue
                }
                val exclude = rule.exclude
                if (!exclude.isNullOrBlank() && Pattern.compile(exclude).matcher(keyword).find()) {
                    continue
                }
                if (!must.isNullOrBlank() && !Pattern.compile(must).matcher(keyword).find()) {
                    // 荣耀等 OEM 常把标题写成「支付宝/您有1条消息」，支付词只在正文。
                    // 仅当标题像通用壳、正文命中 must、且能解析出金额时才放行，降低营销误触。
                    if (rule.matchOn != "title" ||
                        !isGenericNotificationTitle(title) ||
                        !Pattern.compile(must).matcher(body).find()
                    ) {
                        continue
                    }
                    if (!hasPaymentAmount(title, text, rule)) continue
                    if (!exclude.isNullOrBlank() &&
                        Pattern.compile(exclude).matcher(body).find()
                    ) {
                        continue
                    }
                }
                val templateDirection = when (rule.direction) {
                    "in", "refund" -> "in"
                    "out", "repay" -> "out"
                    else -> "out"
                }
                // Title-gated and BOC built-ins infer direction; custom body
                // rules keep the direction that the user configured in Dart.
                val dir = if (rule.matchOn == "title" || rule.id == "boc_zh") {
                    inferCaptureDirection(title, text)
                } else {
                    templateDirection
                }
                return RuleMatch(
                    dir,
                    accountHint = rule.accountHint,
                    parsed = parseAmount(title, text, rule),
                )
            } catch (e: Exception) {
                Log.w(TAG, "bad rule regex id=${rule.id}", e)
                continue
            }
        }
        return null
    }

    private data class NativeRule(
        val id: String?,
        val pkg: String,
        val direction: String?,
        val title: String?,
        val must: String?,
        val exclude: String?,
        val amount: String?,
        val merchant: String?,
        val merchantFromTitle: Boolean,
        val matchOn: String,
        val drop: Boolean = false,
        val accountHint: String? = null,
        val defaultCurrency: String = "CNY",
    )

    /** null = empty/corrupt → use hardcode fallback */
    private fun loadRules(context: Context): List<NativeRule>? {
        val raw = try {
            CentliNotificationListener.rulesJson(context)
        } catch (_: Exception) {
            null
        }
        val fromPrefs = parseRulesArray(raw)
        if (fromPrefs != null) return fromPrefs
        // Flutter has not synced yet (process started by the system). Read the
        // bundled templates so capture does not wait for the UI.
        val asset = try {
            context.assets.open("flutter_assets/assets/noti_templates.json")
                .bufferedReader().use { it.readText() }
        } catch (_: Exception) {
            null
        }
        return parseTemplateDocument(asset)
    }

    private fun org.json.JSONObject.optionalString(key: String): String? =
        if (isNull(key)) null else optString(key).ifBlank { null }

    private fun parseRulesArray(raw: String?): List<NativeRule>? {
        if (raw.isNullOrBlank()) return null
        return try {
            val arr = org.json.JSONArray(raw)
            if (arr.length() == 0) return null
            buildList {
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val pkg = o.optString("pkg")
                    if (pkg.isBlank()) continue
                    val id = o.optionalString("id")
                    add(
                        NativeRule(
                            id = id,
                            pkg = pkg,
                            direction = o.optString("direction").ifBlank { "out" },
                            title = o.optionalString("titleRegex"),
                            must = o.optionalString("must"),
                            exclude = o.optionalString("exclude"),
                            amount = o.optionalString("amount"),
                            merchant = o.optionalString("merchant"),
                            merchantFromTitle = o.optBoolean("merchantFromTitle", false),
                            matchOn = o.optString("matchOn").ifBlank { "title" },
                            drop = o.optBoolean("drop", false) ||
                                (id?.startsWith("distill_excl_") == true),
                            accountHint = o.optionalString("accountHint")
                                ?: o.optionalString("defaultAccountHint"),
                            defaultCurrency = o.optString("defaultCurrency").ifBlank { "CNY" },
                        ),
                    )
                }
            }.ifEmpty { null }
        } catch (e: Exception) {
            Log.w(TAG, "rules_json parse failed; fallback hardcode", e)
            null
        }
    }

    /** assets/noti_templates.json: `{ "templates": [ NotiTemplate, ... ] }`. */
    private fun parseTemplateDocument(raw: String?): List<NativeRule>? {
        if (raw.isNullOrBlank()) return null
        return try {
            val root = org.json.JSONObject(raw)
            val arr = root.optJSONArray("templates") ?: return null
            buildList {
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val packages = o.optJSONArray("packages") ?: continue
                    val matchOn = o.optString("matchOn").ifBlank { "title" }
                    for (p in 0 until packages.length()) {
                        val pkg = packages.optString(p)
                        if (pkg.isBlank()) continue
                        add(
                            NativeRule(
                                id = o.optionalString("id"),
                                pkg = pkg,
                                direction = o.optString("direction").ifBlank { "out" },
                                title = o.optionalString("titleRegex"),
                                must = o.optionalString("mustContainRegex"),
                                exclude = o.optionalString("excludeTextRegex"),
                                amount = o.optionalString("amountRegex"),
                                merchant = o.optionalString("merchantRegex"),
                                merchantFromTitle = o.optBoolean("merchantFromTitle", false),
                                matchOn = matchOn,
                                accountHint = o.optionalString("defaultAccountHint"),
                                defaultCurrency = o.optString("defaultCurrency").ifBlank { "CNY" },
                            ),
                        )
                    }
                }
            }.ifEmpty { null }
        } catch (e: Exception) {
            Log.w(TAG, "bundled templates unreadable", e)
            null
        }
    }

    private val UNSETTLED_STATUS = Regex(
        "待支付|未支付|还未支付|支付失败|付款失败|扣款失败|交易失败|转账失败|退款失败|交易关闭|自动取消|" +
            "(?:退款|转账|付款|交易).{0,4}(?:处理中|申请中|等待处理|尚未到账|未到账)",
    )

    fun currencyDecimals(ccy: String): Int = when (ccy.uppercase()) {
        "JPY" -> 0
        else -> 2
    }

    fun toMinor(ccy: String, major: Double): Int {
        val factor = Math.pow(10.0, currencyDecimals(ccy).toDouble())
        return Math.round(major * factor).toInt()
    }

    fun fromMinor(ccy: String, minor: Int): Double {
        val factor = Math.pow(10.0, currencyDecimals(ccy).toDouble())
        return minor / factor
    }

    private fun rankAmounts(title: String, text: String, rule: NativeRule? = null) =
        NotificationAmountParser.rank(title, text, rule?.amount, rule?.defaultCurrency ?: "CNY")

    private fun hasPaymentAmount(title: String, text: String, rule: NativeRule? = null) =
        rankAmounts(title, text, rule).isNotEmpty()

    private fun parseAmount(title: String, text: String, rule: NativeRule? = null): Parsed {
        val ranked = rankAmounts(title, text, rule)
        val first = ranked.firstOrNull()
        val merchant = if (rule == null) {
            guessMerchant(title, text)
        } else if (rule.merchantFromTitle && title.isNotBlank()) {
            rule.merchant?.let { Regex(it).find(title)?.groups?.get(1)?.value }?.trim()
                ?: title.trim()
        } else {
            rule.merchant?.let { Regex(it).find("$title\n$text")?.groups?.get(1)?.value }?.trim()
        }?.ifEmpty { null }
        if (first == null) return Parsed(null, rule?.defaultCurrency ?: "CNY", merchant)
        val ambiguous = ranked.any {
            it.score == first.score && (it.minor != first.minor || it.currency != first.currency)
        }
        return Parsed(
            if (ambiguous) null else first.minor,
            first.currency,
            merchant,
            certain = !ambiguous,
        )
    }

    /**
     * 通知里可能是交易金额的数字（去重；可信度高、出现早的在前）。
     * 用于「识别到多个金额」时让用户点选；被余额 / 优惠等排除的数字不返回。
     */
    fun amountCandidates(title: String, text: String, max: Int = 5): List<Pair<Int, String>> {
        if (max <= 0) return emptyList()
        return rankAmounts(title, text).map { it.minor to it.currency }.distinct().take(max)
    }

    private fun guessMerchant(title: String, text: String): String? {
        val t = title.trim()
        // Generic Alipay/WeChat pay titles are not merchants.
        val genericTitle = t.contains("支付成功") || t.contains("付款成功") ||
            t.contains("交易提醒") || t.contains("交易通知") || t.contains("交易成功") ||
            t.contains("消费成功") || t.contains("扣款成功") || t.contains("扣款提醒") ||
            t == "支付宝" || t == "微信支付"
        if (t.isNotEmpty() && !genericTitle) {
            val cut = t.replace(Regex("-?微信支付$"), "").trim()
            if (cut.isNotEmpty()) return cut
            // Align Dart merchantFromTitle: title "微信支付" stays as merchant.
            return t
        }
        val body = "$title\n$text"
        val m = Regex("(?:向|给|商户)\\s*(.+?)(?:\\s|$)").find(body)
        return m?.groupValues?.getOrNull(1)?.trim()?.ifEmpty { null }
    }

    private fun formatYuan(currency: String, minor: Int): String {
        val decimals = currencyDecimals(currency)
        val major = minor / Math.pow(10.0, decimals.toDouble())
        val symbol = when (currency) {
            "USD" -> "$"
            "EUR" -> "€"
            "JPY" -> "¥"
            "HKD" -> "HK$"
            "TWD" -> "NT$"
            else -> "¥"
        }
        return if (decimals == 0) {
            "$symbol${major.toInt()}"
        } else {
            "$symbol${"%.2f".format(major)}"
        }
    }
}

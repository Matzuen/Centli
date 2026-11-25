package com.centli.centli

import android.content.Context
import android.database.sqlite.SQLiteDatabase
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

    private val lastOutcome = ThreadLocal.withInitial { OUTCOME_DROPPED }

    /** 最近一次 [ingestAndNotify] 结果（供 native flush 区分 softAllow / 丢弃）。 */
    fun takeLastOutcome(): String {
        val v = lastOutcome.get() ?: OUTCOME_DROPPED
        lastOutcome.set(OUTCOME_DROPPED)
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

            val parsed = parseAmount(title, text)
            val merchant = parsed.merchant
            val amountMinor = parsed.amountMinor
            val currency = parsed.currency
            val parseOk = amountMinor != null && parsed.certain
            val notifKey = (payload["key"] as? String)?.takeIf { it.isNotBlank() }
            val dedupe = buildDedupeKey(
                pkg, title, text, merchant, amountMinor, whenMs, parseOk, notifKey,
            )

            if (existsDedupe(db, dedupe)) {
                Log.i(TAG, "dedupe hit $dedupe")
                lastOutcome.set(OUTCOME_DROPPED)
                return null
            }

            val suggestedAccount = resolveSuggestedAccount(
                db, ledgerId, pkg, match.accountHint,
            )
            val id = UUID.randomUUID().toString()
            val now = System.currentTimeMillis()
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

            // 资产锁开启：通知栏不暴露金额/商户（悬浮窗/FSI 已在别处拦截）。
            val lockOn = PaymentOverlayManager.isAppLockEnabled(context)
            val keyguardLocked = run {
                val km = context.getSystemService(Context.KEYGUARD_SERVICE)
                    as? android.app.KeyguardManager
                km?.isKeyguardLocked == true
            }
            val pushTitle = when {
                lockOn -> "待确认记账"
                amountMinor != null -> "待确认 ${formatYuan(currency, amountMinor)}"
                amountCandidates(title, text).size >= 2 -> "待确认 · 多个金额待选"
                else -> "待确认"
            }
            val pushBody = if (lockOn) null else merchant
            // 自动展示统一走 showPending；锁屏禁止 FSI 抢跑；无悬浮窗权限时才挂 FSI 兜底。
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
            PendingConfirmNotifier.show(
                context,
                id,
                pushTitle,
                pushBody,
                overlayLaunch = overlayLaunch,
                secretLockscreen = lockOn,
            )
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
            MainActivity.notifyPendingDbChanged()
            Log.i(TAG, "inserted pending $id dedupe=$dedupe")
            lastOutcome.set(OUTCOME_INSERTED)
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
        // Only live pending rows block. Confirmed/ignored retire their key in
        // Dart; for native path also ignore non-pending so WeChat reusing the
        // same StatusBarNotification key can create a new capture.
        db.rawQuery(
            "SELECT 1 FROM pending_captures WHERE dedupe_key=? AND status='pending' LIMIT 1",
            arrayOf(key),
        ).use { c ->
            if (c.moveToFirst()) return true
        }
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

    private fun buildDedupeKey(
        pkg: String,
        title: String,
        text: String,
        @Suppress("UNUSED_PARAMETER") merchant: String?,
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
                    parseAmount(title, text).amountMinor != null
                if (!titleHit && !bodyHit) return null
            }
            val hint = when {
                pkg.contains("Alipay", ignoreCase = true) -> "alipay"
                pkg.contains("tencent.mm") -> "wechat"
                else -> null
            }
            return RuleMatch(
                direction = inferCaptureDirection(title, text) ?: "out",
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
                    val amt = parseAmount(title, text).amountMinor
                    if (amt == null) continue
                    if (!exclude.isNullOrBlank() &&
                        Pattern.compile(exclude).matcher(body).find()
                    ) {
                        continue
                    }
                }
                // 标题门控命中后：用正文判收支（对齐 Dart inferCaptureDirection）。
                val inferred = inferCaptureDirection(title, text)
                val dir = inferred ?: when (rule.direction) {
                    "in", "refund" -> "in"
                    "out", "repay" -> "out"
                    else -> "out"
                }
                return RuleMatch(dir, accountHint = rule.accountHint)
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
        val must: String?,
        val exclude: String?,
        val amount: String?,
        val merchant: String?,
        val merchantFromTitle: Boolean,
        val matchOn: String,
        val drop: Boolean = false,
        val accountHint: String? = null,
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
                    val id = o.optString("id").ifBlank { null }
                    add(
                        NativeRule(
                            id = id,
                            pkg = pkg,
                            direction = o.optString("direction").ifBlank { "out" },
                            must = o.optString("must").ifBlank { null },
                            exclude = o.optString("exclude").ifBlank { null },
                            amount = o.optString("amount").ifBlank { null },
                            merchant = o.optString("merchant").ifBlank { null },
                            merchantFromTitle = o.optBoolean("merchantFromTitle", false),
                            matchOn = o.optString("matchOn").ifBlank { "title" },
                            drop = o.optBoolean("drop", false) ||
                                (id?.startsWith("distill_excl_") == true),
                            accountHint = o.optString("accountHint").ifBlank {
                                o.optString("defaultAccountHint")
                            }.ifBlank { null },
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
                                id = o.optString("id").ifBlank { null },
                                pkg = pkg,
                                direction = o.optString("direction").ifBlank { "out" },
                                must = o.optString("mustContainRegex").ifBlank { null },
                                exclude = o.optString("excludeTextRegex").ifBlank { null },
                                amount = o.optString("amountRegex").ifBlank { null },
                                merchant = o.optString("merchantRegex").ifBlank { null },
                                merchantFromTitle = o.optBoolean("merchantFromTitle", false),
                                matchOn = matchOn,
                                accountHint = o.optString("defaultAccountHint").ifBlank { null },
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

    /** Currency symbol / code prefix (align Dart [kAmountRegex]). */
    private val AMOUNT: Pattern = Pattern.compile(
        "(?:(?:USD|EUR|CNY|HKD|TWD|JPY)\\s*|(?:[¥￥]|\\$|€|人民币|RMB))\\s*([0-9]+(?:,[0-9]{3})*(?:\\.[0-9]{1,2})?)",
    )

    /** Number + 元/块/圆 suffix (align Dart + AutoBookKeeping). */
    private val AMOUNT_YUAN: Pattern = Pattern.compile(
        "([0-9]+(?:,[0-9]{3})*(?:\\.[0-9]{1,2})?)\\s*(?:元|块|圆)",
    )

    /** 语义金额：支付/支出/收款… 后紧跟数字（对齐 AutoBookKeeping SEMANTIC_AMOUNT）。 */
    private val AMOUNT_SEMANTIC: Pattern = Pattern.compile(
        "(?:金额|消费|支付|支出|收入|转入|转出|扣款|付款|收款|入账|提现|退款|已支付)" +
            "[^0-9¥￥]{0,8}(?:¥|￥)?\\s*([0-9]+(?:,[0-9]{3})*(?:\\.[0-9]{1,2})?)",
    )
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

    private fun parseAmount(title: String, text: String): Parsed {
        val body = "$title\n$text"
        parseAmountWith(body, AMOUNT, title, text, symbolPrefix = true)?.let { return it }
        parseAmountWith(body, AMOUNT_YUAN, title, text, symbolPrefix = false)?.let { return it }
        parseAmountWith(body, AMOUNT_SEMANTIC, title, text, symbolPrefix = false)?.let { return it }
        return Parsed(null, "CNY", guessMerchant(title, text))
    }

    /**
     * 通知里可能是交易金额的数字（去重；可信度高、出现早的在前）。
     * 用于「识别到多个金额」时让用户点选；被余额 / 优惠等排除的数字不返回。
     */
    fun amountCandidates(title: String, text: String, max: Int = 5): List<Pair<Int, String>> {
        val body = "$title\n$text"
        val scored = mutableListOf<ScoredAmount>()
        scored += scoreAmounts(body, AMOUNT, symbolPrefix = true)
        scored += scoreAmounts(body, AMOUNT_YUAN, symbolPrefix = false)
        scored += scoreAmounts(body, AMOUNT_SEMANTIC, symbolPrefix = false)
        val out = mutableListOf<Pair<Int, String>>()
        for (s in scored.filter { it.score >= 0 && !it.nearExcluded && it.minor > 0 }
            .sortedWith(compareByDescending<ScoredAmount> { it.score }.thenBy { it.start })) {
            if (out.any { it.first == s.minor && it.second == s.currency }) continue
            out += s.minor to s.currency
            if (out.size >= max) break
        }
        return out
    }

    private data class ScoredAmount(
        val start: Int,
        val minor: Int,
        val currency: String,
        val score: Int,
        val nearExcluded: Boolean,
    )

    private fun scoreAmounts(
        body: String,
        pattern: Pattern,
        symbolPrefix: Boolean,
    ): List<ScoredAmount> {
        val m = pattern.matcher(body)
        val out = mutableListOf<ScoredAmount>()
        var previousEnd = 0
        while (m.find()) {
            val end = m.end()
            if (end < body.length) {
                val ch = body[end]
                if (ch == '月' || ch == '日' || ch == '号' ||
                    ch == '时' || ch == '分' || ch == '秒'
                ) {
                    continue
                }
            }
            val raw = (m.group(1) ?: "").replace(",", "")
            val major = raw.toDoubleOrNull() ?: continue
            val currency = if (symbolPrefix) {
                detectCurrency(body, m.start(), m.end(), m.group(0) ?: "")
            } else {
                "CNY"
            }
            val context = body.substring(previousEnd, m.start())
            val labelMatch = Regex(
                "本次支付|本次付款|实际支付|实际付款|实付金额|实付款|实付|支付金额|付款金额|" +
                    "扣款金额|消费金额|转账金额|收款金额|退款金额|到账金额|收入金额|支出金额|" +
                    "已付款|已支付|已扣款|付款成功|支付成功",
            ).findAll(context).lastOrNull()
            val label = labelMatch?.value
            val excludeRe = Regex("余额|原价|优惠|立减|省下|应付|商品总价|商品金额|积分|返现")
            val excluded = excludeRe.containsMatchIn(context)
            val nearExcluded = excludeRe.containsMatchIn(
                if (labelMatch == null) context else context.substring(labelMatch.range.last + 1),
            )
            val score = when {
                excluded && label == null -> -4
                label in setOf(
                    "本次支付", "本次付款", "实际支付", "实际付款", "实付金额", "实付款", "实付",
                    "支付金额", "付款金额", "扣款金额", "消费金额", "转账金额", "收款金额",
                    "退款金额", "到账金额", "收入金额", "支出金额",
                ) -> 8
                label in setOf("已付款", "已支付", "已扣款", "付款成功", "支付成功") -> 4
                else -> 0
            }
            out += ScoredAmount(m.start(), toMinor(currency, major), currency, score, nearExcluded)
            previousEnd = m.end()
        }
        return out
    }

    private fun parseAmountWith(
        body: String,
        pattern: Pattern,
        title: String,
        text: String,
        symbolPrefix: Boolean,
    ): Parsed? {
        val scored = scoreAmounts(body, pattern, symbolPrefix)
        if (scored.isEmpty()) return null
        val bestScore = scored.maxOf { it.score }
        if (bestScore < 0) return null
        val top = scored.filter { it.score == bestScore }
        val first = top.first()
        val merchant = guessMerchant(title, text)
        if (top.any { it.minor != first.minor || it.currency != first.currency }) {
            return Parsed(null, first.currency, merchant, certain = false)
        }
        return Parsed(first.minor, first.currency, merchant)
    }

    private fun detectCurrency(body: String, start: Int, end: Int, matched: String): String {
        val windowStart = if (start > 12) start - 12 else 0
        val window = body.substring(windowStart, end)
        if (window.contains('\u20ac') || matched.contains('\u20ac') ||
            Regex("\\bEUR\\b", RegexOption.IGNORE_CASE).containsMatchIn(window)
        ) return "EUR"
        if (Regex("\\bUSD\\b", RegexOption.IGNORE_CASE).containsMatchIn(window) ||
            matched.uppercase().contains("USD")
        ) return "USD"
        if (Regex("\\bHKD\\b", RegexOption.IGNORE_CASE).containsMatchIn(window) ||
            window.contains("HK$") || matched.contains("HK$")
        ) return "HKD"
        if (Regex("\\bTWD\\b", RegexOption.IGNORE_CASE).containsMatchIn(window) ||
            window.contains("NT$") || matched.contains("NT$")
        ) return "TWD"
        if (Regex("\\bJPY\\b", RegexOption.IGNORE_CASE).containsMatchIn(window)) return "JPY"
        if (window.contains('$') || matched.contains('$')) return "USD"
        return "CNY"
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
            else -> "¥"
        }
        return if (decimals == 0) {
            "$symbol${major.toInt()}"
        } else {
            "$symbol${"%.2f".format(major)}"
        }
    }
}

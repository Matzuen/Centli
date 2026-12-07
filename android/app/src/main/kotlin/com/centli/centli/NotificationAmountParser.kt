package com.centli.centli

import java.util.Locale

/** Amount-only counterpart of the Dart parser. No Android receipt state or I/O. */
internal object NotificationAmountParser {
    private const val TEMPLATE_AMOUNT =
        "(?:(?:USD|EUR|CNY|HKD|TWD|JPY)\\s*|(?:¥|￥|\\$|€))\\s*([0-9]+(?:,[0-9]{3})*(?:\\.[0-9]{1,2})?)"
    private const val NUMBER = "[0-9]+(?:,[0-9]{3})*(?:\\.[0-9]{1,2})?"
    private const val CODES = "USD|EUR|CNY|HKD|TWD|JPY|RMB"
    private const val SYMBOLS = "人民币|HK\\$|NT\\$|US\\$|[¥￥$€]"
    private const val PREFIX = "(?:$CODES)(?:\\s*(?:$SYMBOLS))?|$SYMBOLS"
    private const val STRONG_LABELS =
        "本次支付|本次付款|实际支付|实际付款|实际扣款|实付金额|实付款|实付|" +
            "支付金额|付款金额|扣款金额|消费金额|转账金额|收款金额|退款金额|到账金额|收入金额|支出金额"

    private val prefixAmount = Regex("(?:$PREFIX)\\s*($NUMBER)", RegexOption.IGNORE_CASE)
    private val suffixAmount = Regex("($NUMBER)\\s*(?:元|圆|块)")
    private val labeledAmount = Regex("(?:$STRONG_LABELS)[ \\t]*[:：]?[ \\t]*($NUMBER)")
    private val label = Regex(
        "($STRONG_LABELS)|(已付款|已支付|已扣款|付款成功|支付成功)|" +
            "(余额|原价|优惠|立减|省下|应付|商品总价|商品金额|积分|返现)",
    )
    private val currencyAtEnd = Regex("($PREFIX)\\s*$", RegexOption.IGNORE_CASE)
    private val codeAtStart = Regex("^(?:$CODES)")
    private val thousandsComma = Regex("([0-9])，(?=[0-9]{3}(?![0-9]))")
    private val invalidStart = Regex("[0-9.]$|[0-9][,:/-]$")
    private val invalidEnd = Regex("^[0-9月日号时分秒年]|^[.,:/-][0-9]")

    private data class Candidate(
        val start: Int,
        val end: Int,
        val numberStart: Int,
        val minor: Int,
        val currency: String,
        val priority: Int,
    )

    data class Ranked(val start: Int, val minor: Int, val currency: String, val score: Int)

    fun rank(
        title: String,
        text: String,
        amountRegex: String? = null,
        defaultCurrency: String = "CNY",
    ): List<Ranked> {
        val original = "$title\n$text"
        val body = normalize(original)
        val candidates = mutableListOf<Candidate>()
        fun collect(regex: Regex, input: String, priority: Int) {
            for (match in regex.findAll(input)) {
                if (match.groups.size == 1) throw IllegalArgumentException("Amount capture missing")
                val value = match.groups[1] ?: continue
                val numberStart = value.range.first
                val numberEnd = value.range.last + 1
                if (invalidStart.containsMatchIn(
                        body.substring((numberStart - 2).coerceAtLeast(0), numberStart),
                    ) || invalidEnd.containsMatchIn(
                        body.substring(numberEnd, (numberEnd + 2).coerceAtMost(body.length)),
                    )
                ) continue
                val major = body.substring(numberStart, numberEnd).replace(",", "").toDoubleOrNull()
                    ?: continue
                if (!major.isFinite() || major <= 0) continue
                val start = match.range.first
                val end = match.range.last + 1
                val currency = currency(body, start, numberStart, numberEnd, end, defaultCurrency)
                val minor = Math.round(if (currency == "JPY") major else major * 100)
                if (minor !in 1..Int.MAX_VALUE.toLong()) continue
                candidates += Candidate(start, end, numberStart, minor.toInt(), currency, priority)
            }
        }

        val useDefault = amountRegex.isNullOrBlank() || amountRegex == TEMPLATE_AMOUNT
        collect(if (useDefault) prefixAmount else Regex(amountRegex!!), if (useDefault) body else original, 0)
        collect(suffixAmount, body, 1)
        if (useDefault) collect(labeledAmount, body, 2)

        val coalesced = mutableListOf<Candidate>()
        for (candidate in candidates.sortedWith(compareBy<Candidate> { it.start }.thenBy { it.priority })) {
            val previous = coalesced.lastOrNull()
            if (previous == null || previous.end <= candidate.start) {
                coalesced += candidate
                continue
            }
            val preferred = if (previous.priority <= candidate.priority) previous else candidate
            coalesced[coalesced.lastIndex] = preferred.copy(
                start = previous.start,
                end = maxOf(previous.end, candidate.end),
            )
        }

        var previousEnd = 0
        val ranked = coalesced.mapNotNull { candidate ->
            val nearest = label.findAll(body.substring(previousEnd, candidate.numberStart)).lastOrNull()
            previousEnd = candidate.end
            if (nearest?.groups?.get(3) != null) return@mapNotNull null
            val score = when {
                nearest?.groups?.get(1) != null -> 8
                nearest?.groups?.get(2) != null -> 4
                else -> 0
            }
            Ranked(candidate.start, candidate.minor, candidate.currency, score)
        }
        return ranked.sortedWith(compareByDescending<Ranked> { it.score }.thenBy { it.start })
    }

    private fun normalize(text: String): String {
        val narrow = buildString(text.length) {
            for (character in text) {
                append(
                    when (character) {
                        in '０'..'９', '．', '＄' -> (character.code - 0xFEE0).toChar()
                        '　', '\u00a0', '\u202f' -> ' '
                        else -> character
                    },
                )
            }
        }
        return thousandsComma.replace(narrow) { "${it.groupValues[1]}," }
    }

    private fun currency(
        body: String,
        start: Int,
        numberStart: Int,
        numberEnd: Int,
        end: Int,
        fallback: String,
    ): String {
        val before = body.substring((start - 8).coerceAtLeast(0), numberStart)
        val marker = currencyAtEnd.find(before)?.groups?.get(1)?.value?.uppercase(Locale.ROOT)
        val code = marker?.let { codeAtStart.find(it)?.value }
        if (code != null) return if (code == "RMB") "CNY" else code
        return when (marker) {
            "€" -> "EUR"
            "HK$" -> "HKD"
            "NT$" -> "TWD"
            "US$", "$" -> "USD"
            "人民币" -> "CNY"
            "¥", "￥" -> if (fallback == "JPY") "JPY" else "CNY"
            else -> when (body.substring(numberEnd, end).trim()) {
                "元", "块", "圆" -> "CNY"
                else -> fallback
            }
        }
    }
}

package com.centli.centli

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class NotificationAmountParserTest {
    @Test
    fun `rank charged amount ahead of original price discount and balance`() {
        assertEquals(
            listOf(1250 to "CNY"),
            amounts("支付成功", "原价 ¥15.00元，实付 ¥12.50元，余额 ¥300.00元"),
        )
        assertTrue(amounts("支付成功", "支付金额：优惠 ¥3.00").isEmpty())
    }

    @Test
    fun `two equal candidate amounts in different currencies are distinct`() {
        val result = NotificationAmountParser.rank("", "消费金额 €12.00，支付金额 US\$12.00")
        assertEquals(listOf(1200 to "EUR", 1200 to "USD"), result.map { it.minor to it.currency })
        assertEquals(result.first().score, result.last().score)
    }

    @Test
    fun `normalize full width payment data and reject truncated decimals and dates`() {
        assertEquals(
            listOf(123456 to "CNY"),
            amounts("您有１条新通知", "本次支付：￥\u202f１，２３４．５６ 元"),
        )
        assertTrue(amounts("", "支付金额 ¥12.345元，交易日期 2026-10-17").isEmpty())
    }

    @Test
    fun `prefer explicit JPY over the adjacent symbol and old euro price`() {
        assertEquals(listOf(800 to "JPY"), amounts("", "原价 €99，实付 JPY ¥800"))
    }

    private fun amounts(title: String, text: String): List<Pair<Int, String>> =
        NotificationAmountParser.rank(title, text).map { it.minor to it.currency }
}

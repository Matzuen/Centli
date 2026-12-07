package com.centli.centli

import org.junit.Assert.*
import org.junit.Test

class NotificationCapturePolicyTest {
    @Test
    fun `old disconnect and destroy cannot clear a newer owner`() {
        val owner = NotificationBindingOwner<Any>()
        val old = Any()
        val current = Any()
        val oldGeneration = owner.register()
        val newGeneration = owner.register()

        assertTrue(owner.connect(oldGeneration, old))
        assertTrue(owner.connect(newGeneration, current))
        assertFalse(owner.disconnect(old))
        assertFalse(owner.destroy(old))
        assertFalse(owner.connect(oldGeneration, old))
        assertTrue(owner.bound)
        assertSame(current, owner.instance)
    }

    @Test
    fun `the same service may reconnect after a real disconnect`() {
        val owner = NotificationBindingOwner<Any>()
        val listener = Any()
        val generation = owner.register()

        assertTrue(owner.connect(generation, listener))
        assertTrue(owner.disconnect(listener))
        assertFalse(owner.disconnect(listener))
        assertTrue(owner.connect(generation, listener))
        assertTrue(owner.destroy(listener))
        assertFalse(owner.bound)
        assertNull(owner.instance)
    }

    @Test
    fun `freshness uses system posting time and rejects unknown times`() {
        val now = 1_000_000L
        assertTrue(NotificationCapturePolicy.isRecentPost(now, now))
        assertTrue(NotificationCapturePolicy.isRecentPost(now - 180_000L, now))
        assertFalse(NotificationCapturePolicy.isRecentPost(now - 180_001L, now))
        assertFalse(NotificationCapturePolicy.isRecentPost(now + 1, now))
        assertFalse(NotificationCapturePolicy.isRecentPost(0, now))
    }

    @Test
    fun `equivalent content replays have one identity but repeat purchases stay distinct`() {
        val policy = NotificationCapturePolicy
        val tip = policy.postContentHash("付款", "¥10")
        val reformatted = policy.postContentHash("付\u00A0款", "\uFEFF¥\u300010")
        assertEquals(tip, reformatted)
        val first = policy.systemEventKey("pkg", "0|pkg|1", 1_000L, tip)!!
        assertTrue(policy.isSystemEventKey(first))
        assertFalse(policy.isSystemEventKey("pkg|nk|0|pkg|1|1000"))
        assertEquals(first, policy.systemEventKey("pkg", "0|pkg|1", 1_000L, reformatted))
        assertNotEquals(first, policy.systemEventKey("pkg", "0|pkg|1", 1_001L, tip))
        assertNotEquals(first, policy.systemEventKey("pkg", "0|pkg|2", 1_000L, tip))
        assertNull(policy.systemEventKey("pkg", "", 1_000L, tip))
        assertNull(policy.systemEventKey("pkg", "0|pkg|1", null, tip))
    }

    @Test
    fun `only acknowledged entries from the sent snapshot can be removed`() {
        val policy = NotificationCapturePolicy
        val sent = setOf("sent-A", "sent-B")
        val stored = sent + "new-C"
        val keep = listOf(mapOf(policy.QUEUE_ID to "sent-B"))
        val remove = policy.acknowledgedIds(sent, keep)!!
        assertEquals(setOf("sent-A"), remove)
        assertEquals(setOf("sent-B", "new-C"), stored - remove)
    }

    @Test
    fun `invalid acknowledgements retain the old and new arrivals`() {
        val policy = NotificationCapturePolicy
        val sent = setOf("sent-A")
        assertNull(policy.acknowledgedIds(sent, null))
        assertNull(policy.acknowledgedIds(sent, true))
        assertNull(policy.acknowledgedIds(sent, listOf(emptyMap<String, Any>())))
        assertNull(policy.acknowledgedIds(sent, listOf(mapOf(policy.QUEUE_ID to "new-B"))))
        assertEquals(sent, policy.acknowledgedIds(sent, emptyList<Any>()))
    }

    @Test
    fun `a mixed group child does not hide a distinct payment summary`() {
        val policy = NotificationCapturePolicy
        val summary = "借记卡消费成功，金额 ¥38.10 元"
        assertFalse(policy.summaryRepeatsChild(summary, "今晚一起吃饭吗"))
        assertFalse(policy.summaryRepeatsChild("¥38.10", "另一笔支付 ¥38.10"))
        assertTrue(policy.summaryRepeatsChild(summary, "借记卡消费成功，金额¥38.10元"))
        assertTrue(policy.summaryRepeatsChild("$summary…", "$summary。可用余额 100.00 元"))
    }
}

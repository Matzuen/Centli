package com.centli.centli

/** Ownership of the current listener. All lifecycle operations run on the main thread. */
internal class NotificationBindingOwner<T : Any> {
    private var nextGeneration = 0L
    private var lastConnectedGeneration = 0L
    var instance: T? = null
        private set
    var bound = false
        private set

    fun register(): Long = ++nextGeneration

    fun connect(generation: Long, listener: T): Boolean {
        if (generation < lastConnectedGeneration) return false
        lastConnectedGeneration = generation
        instance = listener
        bound = true
        return true
    }

    fun disconnect(listener: T): Boolean {
        if (instance !== listener || !bound) return false
        bound = false
        return true
    }

    fun destroy(listener: T): Boolean {
        if (instance !== listener) return false
        val wasBound = bound
        instance = null
        bound = false
        return wasBound
    }
}

internal object NotificationCapturePolicy {
    const val QUEUE_ID = "__centliQueueId"
    const val CATCH_UP_WINDOW_MS = 3 * 60 * 1000L
    // Keep this explicit character range in sync with Dart's system-post token.
    private val postWhitespace = Regex(
        "[\\u0009-\\u000D\\u0020\\u00A0\\u1680\\u2000-\\u200A\\u2028\\u2029\\u202F\\u205F\\u3000\\uFEFF]+",
    )

    fun isRecentPost(postTime: Long, now: Long): Boolean =
        postTime > 0 && postTime in (now - CATCH_UP_WINDOW_MS)..now

    fun postContentHash(title: String, text: String): String {
        val content = "$title\n$text".replace(postWhitespace, "")
        return if (content.isEmpty()) "empty" else Integer.toHexString(content.hashCode())
    }

    /**
     * A group can have mixed content (for example WeChat chat alongside a bank receipt).
     * A child's presence alone is not proof that the summary has nothing new.
     */
    fun summaryRepeatsChild(summaryBody: String, childBody: String): Boolean {
        val summary = summaryBody.replace(postWhitespace, "")
        val child = childBody.replace(postWhitespace, "")
        if (summary.isEmpty() || child.isEmpty()) return false
        if (summary == child) return true
        // OEM summary previews may truncate the child, but even a short standalone
        // summary such as an amount can be independent. Require a substantive prefix.
        val prefix = summary.trimEnd('.', '…')
        return prefix.length >= 12 && child.startsWith(prefix)
    }

    /**
     * The app-supplied `when` is for the ledger, not the identity of the system post.
     * Use the same key on Kotlin and Dart, regardless of which parser found an amount.
     */
    fun systemEventKey(pkg: String, key: String?, postTime: Long?, contentHash: String): String? =
        if (key.isNullOrBlank() || postTime == null || postTime <= 0) null
        else "$pkg|post|$key|$postTime|$contentHash"

    fun isSystemEventKey(key: String): Boolean =
        key.substringAfter('|', missingDelimiterValue = "").startsWith("post|")

    /**
     * The bridge returns the entries it could not handle. Unknown/malformed acknowledgements
     * must leave the queue untouched. Only IDs from this specific snapshot can be removed.
     */
    fun acknowledgedIds(batchIds: Set<String>, response: Any?): Set<String>? {
        val remaining = response as? List<*> ?: return null
        val keep = HashSet<String>()
        for (item in remaining) {
            val id = (item as? Map<*, *>)?.get(QUEUE_ID) as? String ?: return null
            if (id !in batchIds || !keep.add(id)) return null
        }
        return batchIds - keep
    }
}

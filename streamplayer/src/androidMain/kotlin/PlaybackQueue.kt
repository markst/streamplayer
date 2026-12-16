package dev.markturnip.streamplayer

/** Index arithmetic for the queue; free of Media3 so it can be unit-tested. Mirrors the Swift `PlaybackQueue`. */
internal class PlaybackQueue(items: List<QueueItem>, startIndex: Int) {
    init {
        require(items.isNotEmpty()) { "PlaybackQueue needs at least one item" }
    }

    var items: List<QueueItem> = items
        private set

    /** Adds items after the last one. */
    fun append(newItems: List<QueueItem>) {
        items = items + newItems
    }

    /** `startIndex` is clamped into the list. */
    var currentIndex: Int = startIndex.coerceIn(0, items.lastIndex)

    /** The following index; null at the end. */
    val nextIndex: Int? get() = (currentIndex + 1).takeIf { it < items.size }

    /** Restarts the current item if more than [RESTART_THRESHOLD] seconds in or at index 0, else steps back one. */
    fun previousIndex(elapsed: Double): Int =
        if (currentIndex == 0 || elapsed > RESTART_THRESHOLD) currentIndex else currentIndex - 1

    companion object {
        const val PRELOAD_LEAD_TIME = 30.0
        const val RESTART_THRESHOLD = 3.0

        /** Preload the next item once at most [PRELOAD_LEAD_TIME] seconds remain of a known duration. */
        fun shouldPreload(elapsed: Double, duration: Double): Boolean =
            duration > 0 && duration - elapsed <= PRELOAD_LEAD_TIME
    }
}

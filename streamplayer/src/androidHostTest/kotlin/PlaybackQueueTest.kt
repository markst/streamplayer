package dev.markturnip.streamplayer

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class PlaybackQueueTest {
    private val items = (0 until 3).map { QueueItem("$it", "Item $it", null, null, null) }

    private fun queue(at: Int) = PlaybackQueue(items, at)

    @Test
    fun nextAdvancesInTheMiddle() {
        assertEquals(2, queue(1).nextIndex)
    }

    @Test
    fun nextStopsAtTheEnd() {
        assertNull(queue(2).nextIndex)
    }

    @Test
    fun previousStepsBackEarlyInAnItem() {
        assertEquals(0, queue(1).previousIndex(elapsed = 1.0))
    }

    @Test
    fun previousRestartsTheItemAfterTheThreshold() {
        assertEquals(1, queue(1).previousIndex(elapsed = PlaybackQueue.RESTART_THRESHOLD + 1))
    }

    @Test
    fun previousStaysAtTheFirstItem() {
        assertEquals(0, queue(0).previousIndex(elapsed = 0.0))
    }

    @Test
    fun preloadNeedsAKnownDuration() {
        assertFalse(PlaybackQueue.shouldPreload(elapsed = 100.0, duration = 0.0))
    }

    @Test
    fun preloadStartsAtTheLeadTime() {
        assertFalse(PlaybackQueue.shouldPreload(elapsed = 60.0, duration = 100.0))
        assertTrue(PlaybackQueue.shouldPreload(elapsed = 70.0, duration = 100.0))
    }

    @Test
    fun theStartIndexIsClamped() {
        assertEquals(0, queue(-1).currentIndex)
        assertEquals(2, queue(items.size).currentIndex)
    }

    @Test
    fun anEmptyQueueIsRejected() {
        assertFailsWith<IllegalArgumentException> { PlaybackQueue(emptyList(), 0) }
    }

    @Test
    fun appendedItemsExtendTheQueueAndAddANextItemAtTheEnd() {
        val queue = queue(2)
        assertNull(queue.nextIndex)

        queue.append(listOf(QueueItem("3", "Item 3", null, null, null)))

        assertEquals(4, queue.items.size)
        assertEquals(3, queue.nextIndex)
        assertEquals(2, queue.currentIndex)
    }
}

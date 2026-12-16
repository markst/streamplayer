package dev.markturnip.streamplayer

import android.os.Handler
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import kotlinx.coroutines.flow.MutableStateFlow

/**
 * Plays a list of lazily resolved items on an ExoPlayer playlist: resolves each item when it is reached, preloads the
 * next one shortly before the current one ends, advances, and keeps the list when a resolution fails. Mirrors the
 * Swift `QueueController`. Use from the main thread; resolver completions are re-posted to [handler].
 */
internal class QueueController(private val player: ExoPlayer, private val handler: Handler) {
    /** The queue and position; null when no queue is playing. */
    val state = MutableStateFlow<QueueState?>(null)

    private var queue: PlaybackQueue? = null
    private var resolver: QueueItemResolver? = null
    /** Bumped on every load and clear; a completion that carries an older value is dropped. */
    private var generation = 0
    private var preloadRequested = false

    fun play(items: List<QueueItem>, startIndex: Int, resolver: QueueItemResolver) {
        if (items.isEmpty()) {
            clear()
            player.stop()
            player.clearMediaItems()
            return
        }
        val queue = PlaybackQueue(items, startIndex)
        this.queue = queue
        this.resolver = resolver
        load(queue.currentIndex)
    }

    /** Adds items after the last one, resolved with the playing queue's resolver. Does nothing when no queue is playing. */
    fun append(items: List<QueueItem>) {
        val queue = queue ?: return
        if (items.isEmpty()) return
        queue.append(items)
        publish()
    }

    fun next() {
        queue?.nextIndex?.let(::load)
    }

    fun previous() {
        val queue = queue ?: return
        val target = queue.previousIndex(player.currentPosition / 1000.0)
        if (target == queue.currentIndex && player.currentMediaItem != null) {
            player.seekTo(0)
        } else {
            load(target)
        }
    }

    fun jump(index: Int) {
        val queue = queue ?: return
        if (index in queue.items.indices) load(index)
    }

    /** Doesn't touch the player; `playItem` and `stop` already replace its items. */
    fun clear() {
        queue = null
        resolver = null
        generation++
        preloadRequested = false
        publish()
    }

    private fun load(index: Int) {
        val queue = queue ?: return
        val resolver = resolver ?: return
        queue.currentIndex = index
        val token = ++generation
        preloadRequested = false
        player.stop()
        player.clearMediaItems()
        publish()

        val item = queue.items[index]
        resolver.resolve(item) { resolved, _ ->
            handler.post {
                // A failure leaves the queue at this index: the app's resolver reported it itself.
                if (token != generation || resolved == null) return@post
                player.setMediaItem(mediaItem(index, item, resolved))
                player.prepare()
                player.play()
            }
        }
    }

    /** Called with every progress tick; resolves the next item shortly before the current one ends. */
    fun onProgress(elapsed: Double, duration: Double) {
        val queue = queue ?: return
        val resolver = resolver ?: return
        val next = queue.nextIndex ?: return
        if (preloadRequested ||
            player.currentMediaItem?.mediaId != mediaId(queue.currentIndex) ||
            !PlaybackQueue.shouldPreload(elapsed, duration)
        ) return

        preloadRequested = true
        val token = generation
        val item = queue.items[next]
        resolver.resolve(item) { resolved, _ ->
            handler.post {
                // A failure is ignored: the item is resolved again when it is reached.
                if (token != generation || resolved == null) return@post
                player.addMediaItem(mediaItem(next, item, resolved))
            }
        }
    }

    fun onMediaItemTransition(item: MediaItem?, reason: Int) {
        val queue = queue ?: return
        if (reason != Player.MEDIA_ITEM_TRANSITION_REASON_AUTO) return
        val index = item?.mediaId?.removePrefix(ID_PREFIX)?.toIntOrNull() ?: return
        queue.currentIndex = index
        preloadRequested = false
        publish()
        // Drop the finished item. Posted because the playlist must not change inside this callback.
        handler.post {
            val current = player.currentMediaItemIndex
            if (current > 0) player.removeMediaItems(0, current)
        }
    }

    /** Playback ended: only happens when no next item was preloaded. */
    fun onEnded() {
        val queue = queue ?: return
        val next = queue.nextIndex
        if (next != null) load(next) else clear()
    }

    private fun mediaId(index: Int) = "$ID_PREFIX$index"

    private fun mediaItem(index: Int, item: QueueItem, resolved: ResolvedQueueItem): MediaItem =
        MediaItem.Builder()
            .setMediaId(mediaId(index))
            .setUri(resolved.url)
            .setMediaMetadata(
                mediaMetadata(
                    title = resolved.title ?: item.title,
                    artist = resolved.artist ?: item.artist,
                    artworkUrl = resolved.artworkUrl ?: item.artworkUrl
                )
            )
            .build()

    private fun publish() {
        state.value = queue?.let { QueueState(it.items, it.currentIndex) }
    }

    private companion object {
        const val ID_PREFIX = "queue:"
    }
}

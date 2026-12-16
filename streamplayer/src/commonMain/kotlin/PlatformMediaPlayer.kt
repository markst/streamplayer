package dev.markturnip.streamplayer

data class Progress(val elapsed : Double, val duration : Double)

/**
 * Live in-stream metadata (HLS ID3 `TIT2` title / `TPE1` artist). Both fields null means
 * metadata was cleared because a new item started or playback stopped.
 */
data class StreamMetadata(val title: String?, val artist: String?) {
    companion object {
        val EMPTY = StreamMetadata(null, null)
    }
}

/** Cancels one `subscribe…` callback. */
fun interface Subscription { fun cancel() }

/** A playback failure: the platform error code (Media3 `PlaybackException.errorCode`, iOS `NSError.code`) and message. */
data class PlaybackError(val code: Int, val message: String)

enum class PlaybackState {
    PLAYING, PAUSED, STOPPED, BUFFERING, ERROR
}

interface MediaPlayerItem {
    val id: String
    val title: String
    val artist: String?
    val url: String // Use String to be platform-agnostic
    val isLive: Boolean
    val artworkUrl: String?
}

/** One entry in a playback queue. `id` is app-defined and handed back to the resolver (e.g. a track permalink). */
data class QueueItem(val id: String, val title: String, val artist: String?, val artworkUrl: String?, val duration: Double?)

/** A playable URL for a queue item; non-null fields override the item's own Now Playing text and artwork. */
data class ResolvedQueueItem(val url: String, val title: String?, val artist: String?, val artworkUrl: String?)

data class QueueState(val items: List<QueueItem>, val currentIndex: Int)

/** Supplies an item's stream when it is about to play. Call `completion` once: a result, or null and an error message. */
fun interface QueueItemResolver { fun resolve(item: QueueItem, completion: (ResolvedQueueItem?, String?) -> Unit) }

/** Callbacks passed to the `subscribe…` functions are delivered on the main thread. */
expect final class PlatformMediaPlayer constructor() {
    fun playItem(mediaPlayerItem: MediaPlayerItem)
    fun play()
    fun pause()
    fun stop()

    fun skip(delta: Double) // skip
    fun seekWithPosition(position: Double)

    /**
     * Replaces the title, artist and artwork shown for the item that is playing (media
     * notification, lock screen) without interrupting audio. [mediaPlayerItem]'s url is ignored.
     * Does nothing when nothing is loaded.
     */
    fun updateMetadata(mediaPlayerItem: MediaPlayerItem)

    fun subscribeState(callback: (PlaybackState) -> Unit): Subscription
    fun subscribeProgress(callback: (Progress) -> Unit): Subscription
    fun subscribeMetadata(callback: (StreamMetadata) -> Unit): Subscription
    fun subscribeError(callback: (PlaybackError) -> Unit): Subscription

    fun playQueue(items: List<QueueItem>, startIndex: Int, resolver: QueueItemResolver)
    /**
     * Appends items to the playing queue without interrupting the current item; they are resolved with the
     * queue's resolver. Does nothing when no queue is playing.
     */
    fun addToQueue(items: List<QueueItem>)

    fun nextItem()
    fun previousItem()
    fun jumpToItem(index: Int)
    /** Called with null when no queue is playing. */
    fun subscribeQueue(callback: (QueueState?) -> Unit): Subscription

    /** Stops playback and releases the player; the instance must not be used afterwards. */
    fun release()
}

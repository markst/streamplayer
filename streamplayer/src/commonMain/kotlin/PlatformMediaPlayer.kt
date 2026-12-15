package dev.markturnip.streamplayer

data class Progress(val elapsed : Double, val duration : Double)

/**
 * Live in-stream metadata (HLS ID3 `TIT2` title / `TPE1` artist). Both fields null means
 * metadata was cleared because a new item started or playback stopped.
 */
data class StreamMetadata(val title: String?, val artist: String?)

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

interface PlatformMediaPlayerInterface {
    fun play()
}

/** One entry in a playback queue. `id` is app-defined and handed back to the resolver (e.g. a track permalink). */
data class QueueItem(val id: String, val title: String, val artist: String?, val artworkUrl: String?, val duration: Double?)

/** A playable URL for a queue item; non-null fields override the item's own Now Playing text and artwork. */
data class ResolvedQueueItem(val url: String, val title: String?, val artist: String?, val artworkUrl: String?)

data class QueueState(val items: List<QueueItem>, val currentIndex: Int)

/** Supplies an item's stream when it is about to play. Call `completion` once: a result, or null and an error message. */
fun interface QueueItemResolver { fun resolve(item: QueueItem, completion: (ResolvedQueueItem?, String?) -> Unit) }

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

    fun subscribeState(callback: (PlaybackState) -> Unit)
    fun subscribeProgress(callback: (Progress) -> Unit)
    fun subscribeMetadata(callback: (StreamMetadata) -> Unit)

    fun playQueue(items: List<QueueItem>, startIndex: Int, resolver: QueueItemResolver)
    fun nextItem()
    fun previousItem()
    fun jumpToItem(index: Int)
    /** Called with null when no queue is playing. */
    fun subscribeQueue(callback: (QueueState?) -> Unit)
}

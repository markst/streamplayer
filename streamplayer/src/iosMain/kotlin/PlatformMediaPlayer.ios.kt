package dev.markturnip.streamplayer
import swiftPMImport.dev.markturnip.streamplayer.MediaPlayController
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStateBuffering
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStateFailed
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStatePaused
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStatePlaying
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStateStopped
import swiftPMImport.dev.markturnip.streamplayer.PlayerSubscription
import swiftPMImport.dev.markturnip.streamplayer.cancelSubscriptions
import swiftPMImport.dev.markturnip.streamplayer.subscribeErrorWithCallback
import kotlinx.cinterop.ExperimentalForeignApi
import swiftPMImport.dev.markturnip.streamplayer.addQueueItems
import swiftPMImport.dev.markturnip.streamplayer.jumpToQueueIndex
import swiftPMImport.dev.markturnip.streamplayer.nextQueueItem
import swiftPMImport.dev.markturnip.streamplayer.playQueueItems
import swiftPMImport.dev.markturnip.streamplayer.previousQueueItem
import swiftPMImport.dev.markturnip.streamplayer.subscribeMetadataWithCallback
import swiftPMImport.dev.markturnip.streamplayer.subscribeProgressWithCallback
import swiftPMImport.dev.markturnip.streamplayer.subscribeQueueWithCallback
import swiftPMImport.dev.markturnip.streamplayer.subscribeStateWithCallback
import swiftPMImport.dev.markturnip.streamplayer.QueueItem as NativeQueueItem
import swiftPMImport.dev.markturnip.streamplayer.ResolvedQueueItem as NativeResolvedQueueItem
import platform.Foundation.NSError
import platform.Foundation.NSLocalizedDescriptionKey
import platform.Foundation.NSNumber

@OptIn(ExperimentalForeignApi::class)
actual class PlatformMediaPlayer actual constructor() : MediaPlayController() {
    actual fun playItem(mediaPlayerItem: MediaPlayerItem) {
        playWithUrl(
            url = mediaPlayerItem.url.toNSURL(),
            title = mediaPlayerItem.title,
            artist = mediaPlayerItem.artist,
            artworkURL = mediaPlayerItem.artworkUrl?.toNSURL(),
            isLive = mediaPlayerItem.isLive
        )
    }

    actual fun updateMetadata(mediaPlayerItem: MediaPlayerItem) {
        updateNowPlayingWithTitle(
            title = mediaPlayerItem.title,
            artist = mediaPlayerItem.artist,
            artworkURL = mediaPlayerItem.artworkUrl?.toNSURL()
        )
    }

    actual fun subscribeState(callback: (PlaybackState) -> Unit): Subscription =
        subscribeStateWithCallback { state ->
            when (state) {
                StreamPlayerStatePaused -> callback(PlaybackState.PAUSED)
                StreamPlayerStatePlaying -> callback(PlaybackState.PLAYING)
                StreamPlayerStateStopped -> callback(PlaybackState.STOPPED)
                StreamPlayerStateBuffering -> callback(PlaybackState.BUFFERING)
                StreamPlayerStateFailed -> callback(PlaybackState.ERROR)
                else -> callback(PlaybackState.STOPPED)
            }
        }.toSubscription()

    actual fun subscribeProgress(callback: (Progress) -> Unit): Subscription =
        subscribeProgressWithCallback { elapsed, duration ->
            callback(Progress(elapsed, duration))
        }.toSubscription()

    actual fun subscribeMetadata(callback: (StreamMetadata) -> Unit): Subscription =
        subscribeMetadataWithCallback { title, artist ->
            callback(StreamMetadata(title, artist))
        }.toSubscription()

    actual fun subscribeError(callback: (PlaybackError) -> Unit): Subscription =
        subscribeErrorWithCallback { code, message ->
            callback(PlaybackError(code.toInt(), message ?: ""))
        }.toSubscription()

    actual fun release() {
        stop()
        cancelSubscriptions()
    }

    actual fun addToQueue(items: List<QueueItem>) {
        addQueueItems(items.map { it.toNative() })
    }

    actual fun nextItem() {
        nextQueueItem()
    }

    actual fun previousItem() {
        previousQueueItem()
    }

    actual fun playQueue(items: List<QueueItem>, startIndex: Int, resolver: QueueItemResolver) {
        playQueueItems(items.map { it.toNative() }, startIndex.toLong()) { item, completion ->
            val queueItem = checkNotNull(item) { "StreamPlayer passed a null queue item" }.toCommon()
            resolver.resolve(queueItem) { resolved, message ->
                if (resolved != null) {
                    completion?.invoke(resolved.toNative(), null)
                } else {
                    completion?.invoke(
                        null,
                        NSError.errorWithDomain(
                            "StreamPlayer.Queue",
                            1,
                            mapOf<Any?, Any?>(NSLocalizedDescriptionKey to (message ?: "The item could not be resolved"))
                        )
                    )
                }
            }
        }
    }

    actual fun jumpToItem(index: Int) {
        jumpToQueueIndex(index.toLong())
    }

    actual fun subscribeQueue(callback: (QueueState?) -> Unit): Subscription =
        subscribeQueueWithCallback { items, index ->
            callback(
                if (index < 0) null
                else QueueState(items.orEmpty().filterIsInstance<NativeQueueItem>().map { it.toCommon() }, index.toInt())
            )
        }.toSubscription()

    private fun PlayerSubscription.toSubscription() = Subscription { cancel() }

    private fun QueueItem.toNative() = NativeQueueItem(
        id = id,
        title = title,
        artist = artist,
        artworkURL = artworkUrl?.toNSURL(),
        duration = duration?.let { seconds -> NSNumber(double = seconds) }
    )

    private fun ResolvedQueueItem.toNative() = NativeResolvedQueueItem(
        url = url.toNSURL(),
        title = title,
        artist = artist,
        artworkURL = artworkUrl?.toNSURL()
    )

    private fun NativeQueueItem.toCommon() = QueueItem(
        id = id,
        title = title,
        artist = artist,
        artworkUrl = artworkURL?.absoluteString,
        duration = duration?.doubleValue
    )
}

package dev.markturnip.streamplayer
import swiftPMImport.dev.markturnip.streamplayer.MediaPlayController
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStateBuffering
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStatePaused
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStatePlaying
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStateStopped
import kotlinx.cinterop.ExperimentalForeignApi
import swiftPMImport.dev.markturnip.streamplayer.jumpToQueueIndex
import swiftPMImport.dev.markturnip.streamplayer.nextQueueItem
import swiftPMImport.dev.markturnip.streamplayer.playQueueItems
import swiftPMImport.dev.markturnip.streamplayer.previousQueueItem
import swiftPMImport.dev.markturnip.streamplayer.subscribeQueueWithCallback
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

    actual fun subscribeState(callback: (PlaybackState) -> Unit) {
        subscribeStateWithCallback { state ->
            when (state) {
                StreamPlayerStatePaused -> callback(PlaybackState.PAUSED)
                StreamPlayerStatePlaying -> callback(PlaybackState.PLAYING)
                StreamPlayerStateStopped -> callback(PlaybackState.STOPPED)
                StreamPlayerStateBuffering -> callback(PlaybackState.BUFFERING)
                else -> {
                    callback(PlaybackState.STOPPED)
                }
            }
        }
    }

    actual fun subscribeProgress(callback: (Progress) -> Unit) {
        subscribeProgressWithCallback { elapsed, duration ->
            callback(Progress(elapsed, duration))
        }
    }

    actual fun subscribeMetadata(callback: (StreamMetadata) -> Unit) {
        subscribeMetadataWithCallback { title, artist ->
            callback(StreamMetadata(title, artist))
        }
    }

    actual fun nextItem() {
        nextQueueItem()
    }

    actual fun previousItem() {
        previousQueueItem()
    }

    actual fun playQueue(items: List<QueueItem>, startIndex: Int, resolver: QueueItemResolver) {
        val native = items.map {
            NativeQueueItem(
                id = it.id,
                title = it.title,
                artist = it.artist,
                artworkURL = it.artworkUrl?.toNSURL(),
                duration = it.duration?.let { seconds -> NSNumber(double = seconds) }
            )
        }
        playQueueItems(native, startIndex.toLong()) { item, completion ->
            resolver.resolve(item!!.toCommon()) { resolved, message ->
                if (resolved != null) {
                    completion?.invoke(
                        NativeResolvedQueueItem(
                            url = resolved.url.toNSURL(),
                            title = resolved.title,
                            artist = resolved.artist,
                            artworkURL = resolved.artworkUrl?.toNSURL()
                        ),
                        null
                    )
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

    actual fun subscribeQueue(callback: (QueueState?) -> Unit) {
        subscribeQueueWithCallback { items, index ->
            callback(if (index < 0) null else QueueState(items.orEmpty().map { (it as NativeQueueItem).toCommon() }, index.toInt()))
        }
    }

    private fun NativeQueueItem.toCommon() = QueueItem(
        id = id,
        title = title,
        artist = artist,
        artworkUrl = artworkURL?.absoluteString,
        duration = duration?.doubleValue
    )
}

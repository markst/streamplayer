package dev.markturnip.streamplayer
import swiftPMImport.dev.markturnip.streamplayer.MediaPlayController
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStateBuffering
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStateFailed
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStatePaused
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStatePlaying
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStateStopped
import kotlinx.cinterop.ExperimentalForeignApi
import swiftPMImport.dev.markturnip.streamplayer.PlayerSubscription
import swiftPMImport.dev.markturnip.streamplayer.cancelSubscriptions
import swiftPMImport.dev.markturnip.streamplayer.subscribeErrorWithCallback
import swiftPMImport.dev.markturnip.streamplayer.subscribeMetadataWithCallback
import swiftPMImport.dev.markturnip.streamplayer.subscribeProgressWithCallback
import swiftPMImport.dev.markturnip.streamplayer.subscribeStateWithCallback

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

    private fun PlayerSubscription.toSubscription() = Subscription { cancel() }
}

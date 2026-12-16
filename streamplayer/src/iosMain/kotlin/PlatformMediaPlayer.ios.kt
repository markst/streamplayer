package dev.markturnip.streamplayer
import swiftPMImport.dev.markturnip.streamplayer.MediaPlayController
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStateBuffering
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStateFailed
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStatePaused
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStatePlaying
import swiftPMImport.dev.markturnip.streamplayer.StreamPlayerStateStopped
import kotlinx.cinterop.ExperimentalForeignApi
import swiftPMImport.dev.markturnip.streamplayer.subscribeMetadataWithCallback
import swiftPMImport.dev.markturnip.streamplayer.subscribeProgressWithCallback
import swiftPMImport.dev.markturnip.streamplayer.subscribeStateWithCallback

@OptIn(ExperimentalForeignApi::class)
actual class PlatformMediaPlayer actual constructor() : MediaPlayController() {
    actual fun playItem(mediaPlayerItem: MediaPlayerItem) {
        playWithUrl(mediaPlayerItem.url.toNSURL(), at = null, info = null)
    }

    actual fun subscribeState(callback: (PlaybackState) -> Unit) {
        subscribeStateWithCallback { state ->
            when (state) {
                StreamPlayerStatePaused -> callback(PlaybackState.PAUSED)
                StreamPlayerStatePlaying -> callback(PlaybackState.PLAYING)
                StreamPlayerStateStopped -> callback(PlaybackState.STOPPED)
                StreamPlayerStateBuffering -> callback(PlaybackState.BUFFERING)
                StreamPlayerStateFailed -> callback(PlaybackState.ERROR)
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
}

package dev.markturnip.streamplayer

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper

import kotlinx.coroutines.*
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow

import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Metadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.extractor.metadata.id3.TextInformationFrame
import kotlinx.coroutines.flow.filterNotNull

private const val POLL_INTERVAL_MS = 1000L // 1 second

/**
 * Create one instance per process. Each instance builds its own ExoPlayer and
 * [MediaPlayerService] attaches to the most recently created one.
 */
actual class PlatformMediaPlayer actual constructor() {
    companion object {
        internal lateinit var appContext: android.content.Context
        // Exposed so MediaPlayerService can attach a MediaSession to the same player instance.
        var instance: ExoPlayer? = null
            private set

        fun initialize(context: android.content.Context) {
            appContext = context.applicationContext
        }
    }

    internal val exoPlayer: ExoPlayer = ExoPlayer.Builder(appContext).build().also {
        instance = it
    }

    // Callbacks run on the main thread, like on iOS.
    private val coroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val handler = Handler(Looper.getMainLooper())
    private val queue = QueueController(exoPlayer, handler)
    // Self-rescheduling progress poller: only re-posts itself while playing,
    // so it stops automatically when playback pauses or ends.
    private val updateProgressRunnable = object : Runnable {
        override fun run() {
            val currentPosition = exoPlayer.currentPosition
            val duration = exoPlayer.duration.takeIf { it != C.TIME_UNSET } ?: 0L
            val elapsedSeconds = currentPosition.toDouble() / 1000
            val durationSeconds = duration.toDouble() / 1000
            _progress.value = Progress(elapsedSeconds, durationSeconds)
            queue.onProgress(elapsedSeconds, durationSeconds)
            if (exoPlayer.isPlaying) {
                handler.postDelayed(this, POLL_INTERVAL_MS)
            }
        }
    }

    private val _state = MutableStateFlow(PlaybackState.STOPPED)
    private val _progress = MutableStateFlow<Progress?>(null)
    private val _metadata = MutableStateFlow<StreamMetadata?>(null)
    private val _errors = MutableSharedFlow<PlaybackError>(extraBufferCapacity = 8, onBufferOverflow = BufferOverflow.DROP_OLDEST)

    // <editor-fold desc="Initialization">
    init {
        exoPlayer.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                when (playbackState) {
                    Player.STATE_IDLE -> _state.value = PlaybackState.STOPPED
                    Player.STATE_BUFFERING -> _state.value = PlaybackState.BUFFERING
                    // STATE_READY fires on initial prepare and after seeks/buffering.
                    // Check isPlaying to set the correct initial state, but ongoing
                    // play/pause transitions while in STATE_READY are handled by
                    // onIsPlayingChanged below, since the state integer does not change.
                    Player.STATE_READY -> _state.value = if (exoPlayer.isPlaying) PlaybackState.PLAYING else PlaybackState.PAUSED
                    Player.STATE_ENDED -> {
                        _state.value = PlaybackState.STOPPED
                        queue.onEnded()
                    }
                }
            }

            override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                _metadata.value = StreamMetadata.EMPTY
                queue.onMediaItemTransition(mediaItem, reason)
            }

            // onPlaybackStateChanged does not re-fire when play()/pause() is called while
            // already in STATE_READY, so drive PLAYING/PAUSED state updates from here.
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (isPlaying) {
                    _state.value = PlaybackState.PLAYING
                    // Cancel any already-queued tick before posting a fresh one.
                    // onIsPlayingChanged(true) can fire multiple times per session
                    // (e.g. initial play, resume after seek, resume after buffering),
                    // so without removeCallbacks each call would spawn an extra loop.
                    handler.removeCallbacks(updateProgressRunnable)
                    handler.post(updateProgressRunnable)
                } else if (exoPlayer.playbackState == Player.STATE_READY) {
                    // Only emit PAUSED when the player is still ready (i.e. genuinely
                    // paused). Transitions to IDLE/ENDED are owned by onPlaybackStateChanged.
                    _state.value = PlaybackState.PAUSED
                }
            }

            override fun onPlayerError(error: PlaybackException) {
                _state.value = PlaybackState.ERROR
                _errors.tryEmit(PlaybackError(error.errorCode, error.message ?: error.errorCodeName))
            }

            override fun onMetadata(metadata: Metadata) {
                metadata.toStreamMetadata()?.let { _metadata.value = it }
            }
        })
    }
    // </editor-fold>

    actual fun playItem(mediaPlayerItem: MediaPlayerItem) {
        queue.clear()
        _metadata.value = StreamMetadata.EMPTY
        val mediaItem = MediaItem.Builder()
            .setUri(mediaPlayerItem.url)
            .setMediaMetadata(mediaPlayerItem.toMediaMetadata())
            .build()
        exoPlayer.setMediaItem(mediaItem)
        exoPlayer.prepare()
        play()
        startPlaybackService()
    }

    private fun startPlaybackService() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            appContext.startForegroundService(Intent(appContext, MediaPlayerService::class.java))
        }
    }

    // Use play()/pause() rather than playWhenReady so ExoPlayer applies the
    // command immediately and fires the correct listener callbacks.
    actual fun play() {
        exoPlayer.play()
    }

    actual fun pause() {
        exoPlayer.pause()
    }

    actual fun stop() {
        queue.clear()
        exoPlayer.stop()
        _state.value = PlaybackState.STOPPED
        _metadata.value = StreamMetadata.EMPTY
        handler.removeCallbacks(updateProgressRunnable)
        appContext.stopService(Intent(appContext, MediaPlayerService::class.java))
    }

    actual fun skip(delta: Double) {
        exoPlayer.seekTo(exoPlayer.currentPosition + (delta * 1000).toLong())
    }

    actual fun seekWithPosition(position: Double) {
        exoPlayer.seekTo((position * 1000).toLong())
    }

    actual fun updateMetadata(mediaPlayerItem: MediaPlayerItem) {
        // ExoPlayer must be called on its application thread (the main looper).
        handler.post {
            val current = exoPlayer.currentMediaItem ?: return@post
            // Same URI, new metadata: media3 applies this in place without re-preparing, and the
            // media session republishes it to the notification.
            exoPlayer.replaceMediaItem(
                exoPlayer.currentMediaItemIndex,
                current.buildUpon().setMediaMetadata(mediaPlayerItem.toMediaMetadata()).build()
            )
        }
    }

    private fun subscribe(block: suspend CoroutineScope.() -> Unit): Subscription {
        val job = coroutineScope.launch(block = block)
        return Subscription { job.cancel() }
    }

    actual fun subscribeState(callback: (PlaybackState) -> Unit): Subscription = subscribe {
        _state.collect { playbackState ->
            callback(playbackState)
        }
    }

    actual fun subscribeProgress(callback: (Progress) -> Unit): Subscription = subscribe {
        _progress.filterNotNull().collect { progress ->
            callback(progress)
        }
    }

    actual fun subscribeMetadata(callback: (StreamMetadata) -> Unit): Subscription = subscribe {
        _metadata.filterNotNull().collect { metadata ->
            callback(metadata)
        }
    }

    actual fun subscribeError(callback: (PlaybackError) -> Unit): Subscription = subscribe {
        _errors.collect { error ->
            callback(error)
        }
    }

    actual fun playQueue(items: List<QueueItem>, startIndex: Int, resolver: QueueItemResolver) {
        queue.play(items, startIndex, resolver)
        startPlaybackService()
    }

    actual fun addToQueue(items: List<QueueItem>) = queue.append(items)

    actual fun nextItem() = queue.next()

    actual fun previousItem() = queue.previous()

    actual fun jumpToItem(index: Int) = queue.jump(index)

    actual fun subscribeQueue(callback: (QueueState?) -> Unit): Subscription = subscribe {
        queue.state.collect { state ->
            callback(state)
        }
    }

    // Release ExoPlayer resources
    actual fun release() {
        stop()
        exoPlayer.release()
        handler.removeCallbacksAndMessages(null)
        coroutineScope.cancel()
    }
}

private fun MediaPlayerItem.toMediaMetadata(): MediaMetadata = mediaMetadata(title, artist, artworkUrl)

internal fun mediaMetadata(title: String?, artist: String?, artworkUrl: String?): MediaMetadata = MediaMetadata.Builder()
    .setTitle(title)
    .setArtist(artist)
    .setArtworkUri(artworkUrl?.let { Uri.parse(it) })
    .build()

/** Maps ID3 `TIT2`/`TPE1` frames to [StreamMetadata]; null when neither is present. */
internal fun Metadata.toStreamMetadata(): StreamMetadata? {
    var title: String? = null
    var artist: String? = null
    for (i in 0 until length()) {
        val frame = get(i) as? TextInformationFrame ?: continue
        when (frame.id) {
            "TIT2" -> title = frame.values.firstOrNull()
            "TPE1" -> artist = frame.values.firstOrNull()
        }
    }
    return if (title == null && artist == null) null else StreamMetadata(title, artist)
}

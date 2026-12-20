# StreamPlayer

An audio and video stream player for **Android**, **iOS** and **macOS**, from one repository. Use it as a native Swift package, as a native Android library, or as a Kotlin Multiplatform dependency. It is built for internet radio and long-form audio, and it also plays HLS and progressive video.

<p align="center">
  <img src="docs/media/architecture.svg" alt="StreamPlayer architecture: Android apps use the Android library, iOS apps use the Swift package, Kotlin Multiplatform apps use the common API, which maps to both" width="760">
</p>

- **Android** is Kotlin on [AndroidX Media3 ExoPlayer](https://developer.android.com/media/media3/exoplayer), with a foreground media-session service.
- **iOS and macOS** is plain Swift on [AVPlayer](https://developer.apple.com/documentation/avfoundation/avplayer/). It is a normal Swift package with its own `Package.swift`, so a Swift app never needs Kotlin.
- **Kotlin Multiplatform** apps get one common API, `PlatformMediaPlayer`, whose iOS implementation is that same Swift package, imported with Kotlin's [SwiftPM import](https://kotlinlang.org/docs/multiplatform/multiplatform-spm-import.html) instead of being rewritten in Kotlin.

## Features

| | Android | iOS | macOS |
|---|---|---|---|
| Play, pause, stop, skip, seek, progress, state | yes | yes | yes |
| Live streams | yes (duration 0) | yes (no seek or skip controls) | yes (no seek or skip controls) |
| Lock screen / media notification, remote commands | yes | yes | yes |
| Live in-stream metadata (HLS ID3 title and artist) | yes | yes | yes |
| Update the Now Playing text without restarting | yes | yes | yes |
| Queue with lazy resolving and gapless preload | yes | yes | yes |
| Error reporting, cancellable subscriptions, `release()` | yes | yes | yes |
| Video surface (`videoView()`) | yes | yes | no |

macOS builds and passes its unit tests. There is no audio session on macOS, so audio interruption and route-change handling is iOS-only.

## Install

### Swift (iOS 14+, macOS 13+)

Add the package in Xcode, or in `Package.swift`:

```swift
.package(url: "https://github.com/markst/streamplayer", branch: "main")
```

and depend on the `StreamPlayer` product.

### Android and Kotlin Multiplatform

StreamPlayer is not published to a Maven repository yet. Add this repository as a Git submodule and include it as a composite build:

```
git submodule add https://github.com/markst/streamplayer submodules/streamplayer
```

```kotlin
// settings.gradle.kts
includeBuild("submodules/streamplayer")
```

```kotlin
// build.gradle.kts: an Android module, or commonMain of a Kotlin Multiplatform module
implementation("dev.markturnip:streamplayer")
```

Requirements: Kotlin 2.4 with SwiftPM import support, `minSdk` 24, Java 11 bytecode. iOS framework builds need Xcode.

On Android, declare the playback service and permissions in your manifest (the player starts it for you):

```xml
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK" />

<service
    android:name="dev.markturnip.streamplayer.MediaPlayerService"
    android:exported="true"
    android:foregroundServiceType="mediaPlayback">
    <intent-filter>
        <action android:name="androidx.media3.session.MediaSessionService" />
    </intent-filter>
</service>
```

and initialise once in `Application.onCreate()`: `PlatformMediaPlayer.initialize(this)`.

## Usage

### Kotlin (Android and Kotlin Multiplatform)

```kotlin
val player = PlatformMediaPlayer()   // one per process on Android

player.subscribeState { state -> /* PLAYING, PAUSED, STOPPED, BUFFERING, ERROR */ }
player.subscribeProgress { p -> /* p.elapsed, p.duration (0 for live) */ }

player.playItem(object : MediaPlayerItem {
    override val id = "station"
    override val title = "My Station"
    override val artist: String? = "Now playing"
    override val url = "https://example.com/live/stream.aac"
    override val isLive = true
    override val artworkUrl: String? = "https://example.com/station.png"
})

player.pause(); player.play(); player.skip(30.0); player.seekWithPosition(120.0)
player.release()                     // when you are done with the player
```

### Swift (iOS and macOS)

```swift
import StreamPlayer
import Combine

let player = MediaPlayController()
var bag = Set<AnyCancellable>()

player.state.sink { state in /* .playing, .paused, .buffering, .stopped, .failed */ }.store(in: &bag)
player.playProgress.sink { progress in /* progress.elapsed, progress.duration */ }.store(in: &bag)

player.play(
    url: URL(string: "https://example.com/live/stream.aac")!,
    at: nil,
    info: NowPlayingInfo(title: "My Station", artist: "Now playing", artworkURL: logoURL, isLive: true)
)
```

The Swift API is Combine publishers. The callback API (`subscribeState`, `subscribeProgress`, ...) exists for Objective-C and Kotlin callers.

### Stream metadata

```kotlin
player.subscribeMetadata { meta -> /* meta.title, meta.artist */ }
```

Live in-stream metadata is read from HLS timed ID3 frames (`TIT2` title, `TPE1` artist). `StreamMetadata(null, null)` is delivered when a new item starts or playback stops, so you can clear stale text; repeated identical tags are not re-emitted.

On iOS the metadata comes from an `AVPlayerItemMetadataOutput`, so it appears only when AVFoundation surfaces the tags. For packed-audio (`.aac`) HLS that means a separate ID3 tag after the segment's leading `transportStreamTimestamp` tag (iHeart streams do this). Streams that put `TIT2`/`TPE1` inside the leading timestamp tag (StreamTheWorld) report no in-stream metadata on iOS.

AVPlayer treats most Shoutcast/Icecast servers as seekable files and never surfaces their in-band ICY metadata. For those, read the title yourself and publish it with `updateMetadata(item)` (Kotlin) or `updateNowPlaying(title:artist:artworkURL:)` (Swift).

### Now Playing and artwork

Pass an `artworkURL` and the player fetches the image asynchronously: Now Playing shows the text at once and the artwork when it arrives. Fetching goes through an `ArtworkResolving`; the default, `URLSessionArtworkResolver`, uses `URLSession.shared` and its HTTP cache. Inject your own with `MediaPlayController(artworkResolver:)`. An explicit `artwork:` image skips the resolver.

Swift-only options on `MediaPlayController`:

- `userAgent`: sent as the `User-Agent` header of streams played afterwards (some radio servers reject requests without one).
- `forwardBufferSeconds`: preferred forward buffer; 0 keeps the system default.
- `onNextTrack` / `onPreviousTrack`: lock-screen and headphone buttons; they appear only while a handler is set (a playing queue provides its own).

### Queue

Play a list of items whose stream URLs are only known when they are about to play, for example tracks that need an API call for a signed URL:

```kotlin
player.playQueue(items, startIndex = 0) { item, completion ->
    api.resolve(item.id) { url -> completion(ResolvedQueueItem(url, null, null, null), null) }
}
player.subscribeQueue { state -> /* state?.items, state?.currentIndex; null when no queue is playing */ }
player.nextItem(); player.previousItem(); player.jumpToItem(2)
player.addToQueue(moreItems)
```

The resolver runs when an item is reached, and the next item is resolved about 30 seconds before the current one ends, so the hand-off is gapless. Call `completion` exactly once: with a result, or with null and an error message, which leaves the queue where it is so you can retry or move on. `previousItem()` restarts the current item when it is more than 3 seconds in. `addToQueue` appends without interrupting playback and does nothing when no queue is playing. Non-null fields of `ResolvedQueueItem` override the item's own title, artist and artwork.

Swift callers also get `retryCurrentItem(at:)`, `repeatsQueue`, and the `queueItemFailure` and `queueDidFinish` publishers.

### Errors and lifecycle

Every `subscribe…` function returns a `Subscription`; call `cancel()` to stop that callback. Callbacks are delivered on the main thread. `subscribeError` reports failures as a platform error code (`PlaybackException.errorCode` on Android, `NSError.code` on iOS, for example -11828 "cannot open" for an unsupported stream format) and a message. Call `release()` when the player is no longer needed.

### Video

`player.videoView()` returns a native video surface (an ExoPlayer `SurfaceView` on Android, an `AVPlayerLayer`-backed view on iOS) to embed in your UI, for example with Compose's `AndroidView` or `UIKitView`. Android stretches to fill its bounds, iOS letterboxes, so fix the aspect ratio in your layout.

## Repository layout

| Path | What it is |
|---|---|
| `Package.swift` | Swift package for consumers, with the unit tests (`swift test`). |
| `streamplayer/native/` | The Swift sources and tests, plus the manifest Kotlin's SwiftPM import uses. |
| `streamplayer/src/commonMain` | The common Kotlin API. |
| `streamplayer/src/androidMain` | The Android implementation (ExoPlayer, media session service, queue). |
| `streamplayer/src/iosMain` | The iOS actuals, which wrap the Swift package. |
| `docs/REFACTORING.md` | Backlog and status of cleanups. |

## Build and test

```
swift test                                                  # Swift package on macOS
./gradlew :streamplayer:testAndroidHostTest                 # Android unit tests on the JVM
./gradlew :streamplayer:compileAndroidMain :streamplayer:linkDebugFrameworkIosSimulatorArm64
```

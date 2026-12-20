# Getting started

## Swift (iOS 14+, macOS 13+)

Add the package in Xcode, or in `Package.swift`:

```swift
.package(url: "https://github.com/markst/streamplayer", branch: "main")
```

and depend on the `StreamPlayer` product.

## Android and Kotlin Multiplatform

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

## Basic usage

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

More, such as stream metadata, the queue and video, is in [Features](features.md).

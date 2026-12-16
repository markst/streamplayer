# StreamPlayer

Demonstrating a multipurpose Kotlin Multiplatform and Swift Package media player.

**StreamPlayer** combines shared Kotlin logic with native implementations using [ExoPlayer](https://developer.android.com/media/media3/exoplayer) for Android and [AVPlayer](https://developer.apple.com/documentation/avfoundation/avplayer/) in Swift for iOS, showcasing the future potential of Kotlin Multiplatform packages.

This repository demonstrates how a package can be structured to share implementation between:
- Kotlin Android Package
- Kotlin Android Multiplatform Package
- Kotlin iOS Multiplatform Package
- Swift Package

By leveraging the native Kotlin [SwiftPM import](https://kotlinlang.org/docs/multiplatform/multiplatform-spm-import.html) feature for importing Swift code into the Kotlin Multiplatform shared module, the iOS StreamPlayer implementation is native Swift code rather than using interpolation. This means we can serve the Swift code as its own independent `Package.swift`.

### Multi-Purpose

This means one repository can serve as both a Kotlin Multiplatform Package and a Native Swift Package, rather than using interpolation and writing native iOS sourceset in Kotlin.

<p align="center">
  <img src="docs/media/diagram.png" alt="StreamPlayer Diagram" width="512">
</p>

## iOS Package

By leveraging the native Kotlin SwiftPM import for importing Swift code into the Kotlin Multiplatform shared module, StreamPlayer is implemented as a native Swift package.

The iOS component can be developed and maintained independently using the Swift Package Manager, making it easier to manage native iOS code.

It can serve as a native iOS component:

![Swift Package](docs/media/swift-package.png)

Add it with Swift Package Manager (iOS 14+, macOS 13+):

```swift
.package(url: "https://github.com/markst/radioplayer-kt", branch: "main")
```

then depend on the `StreamPlayer` product.

## Android Package

On Android, it utilizes ExoPlayer, a powerful and flexible media player.

![Android Package](docs/media/android-package.png)

## Integration

### Android

Initialize the player in your `Application.onCreate()`:

```kotlin
class MyApp : Application() {
    override fun onCreate() {
        super.onCreate()
        PlatformMediaPlayer.initialize(this)
    }
}
```

Then create and retain a reference — call `stop()` when no longer needed:

```kotlin
val player = PlatformMediaPlayer()
player.playItem(myMediaItem)

// When finished:
player.stop()
```

### iOS

Add the KMP framework to your Xcode project, then use `PlatformMediaPlayer` directly — no additional setup required:

```swift
let player = PlatformMediaPlayer()
player.playItem(mediaPlayerItem: myItem)
```

### Stream metadata

Subscribe to live now-playing metadata (HLS timed ID3 `TIT2` title / `TPE1` artist):

```kotlin
player.subscribeMetadata { meta ->
    // meta.title, meta.artist
}
```

`StreamMetadata(title = null, artist = null)` is emitted when a new item starts or playback stops, so stale text from the previous stream can be cleared. Repeated identical tags are not re-emitted.

On iOS, in-stream metadata comes from an `AVPlayerItemMetadataOutput`, so it only appears when AVFoundation surfaces the ID3 tags. For packed-audio (`.aac`) HLS, that means a separate ID3 tag after the segment's leading `transportStreamTimestamp` tag (e.g. iHeart streams). Streams that put `TIT2`/`TPE1` inside the leading timestamp tag (e.g. StreamTheWorld) don't report in-stream metadata on iOS.

### Now Playing artwork

Pass an `artworkURL` and the player fetches the image asynchronously, publishing the text to Now Playing immediately and the artwork once it arrives:

```swift
player.play(url: stream, at: nil, info: NowPlayingInfo(title: "Show", artist: "Station", artworkURL: logoURL))
```

Fetching goes through an `ArtworkResolving`. The default, `URLSessionArtworkResolver`, uses `URLSession.shared` and its HTTP cache. Inject your own with `MediaPlayController(artworkResolver:)`. The `artwork:` image parameter still works and skips the resolver.

### Live radio on iOS

For internet-radio streams, `PlatformMediaPlayer.playItem(item)` on iOS now uses the item's `title`, `artist` (shown as the track subtitle) and `artworkUrl` for Now Playing, and `isLive` (live streams get no skip/seek buttons or progress bar on the lock screen). Also available from the Swift `MediaPlayController`:

- `userAgent` — sent as the `User-Agent` header of streams played afterwards (some radio servers reject requests without one).
- `forwardBufferSeconds` — preferred forward buffer; 0 keeps the system default.
- `onNextTrack` / `onPreviousTrack` — handlers for the lock-screen / headphone buttons; the buttons appear only while a handler is set.
- `updateNowPlaying(title:artist:artworkURL:)` — updates the lock screen without restarting playback; pass nil `title`/`artworkURL` to keep the current ones. From Kotlin use `updateMetadata(item)`.

Current track: AVPlayer treats most Shoutcast/Icecast servers as seekable files and never surfaces their in-band ICY metadata, so it only reports HLS/ID3 metadata through `subscribeMetadata`. Apps that need ICY titles for those servers should read them themselves and publish them with `updateNowPlaying(title: nil, artist: …, artworkURL: nil)`.

### Queue

Play a list of items whose streams are only known when they are about to play (for example tracks that need an API call to get a signed URL):

```kotlin
player.playQueue(items, startIndex = 0) { item, completion ->
    api.resolve(item.id) { url -> completion(ResolvedQueueItem(url, null, null, null), null) }
}
player.subscribeQueue { state -> /* state?.items, state?.currentIndex; null when no queue is playing */ }
player.nextItem(); player.previousItem(); player.jumpToItem(2)
```

The resolver runs when an item is reached, and the next item is resolved about 30 seconds before the current one ends so the hand-off is gapless. Call `completion` exactly once: with a result, or with null and an error message, which leaves the queue where it is so the app can retry or move on. `previousItem()` restarts the current item when it is more than 3 seconds in. `addToQueue(items)` appends items to the playing queue without interrupting the current track (they use the queue's resolver; it does nothing when no queue is playing). Non-null fields of `ResolvedQueueItem` override the item's own title, artist and artwork. Works on iOS and Android.

### Lifecycle

Every `subscribe…` function returns a `Subscription`; call `cancel()` to stop that callback. Callbacks are delivered on the main thread. `subscribeError` reports playback failures as a platform error code (`PlaybackException.errorCode` on Android, `NSError.code` on iOS, e.g. -11828 "cannot open" for an unsupported stream format) and a message. Call `release()` when the player is no longer needed: it stops playback and frees the player.

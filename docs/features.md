# Features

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

## Stream metadata

```kotlin
player.subscribeMetadata { meta -> /* meta.title, meta.artist */ }
```

Live in-stream metadata is read from HLS timed ID3 frames (`TIT2` title, `TPE1` artist). `StreamMetadata(null, null)` is delivered when a new item starts or playback stops, so you can clear stale text; repeated identical tags are not re-emitted.

On iOS the metadata comes from an `AVPlayerItemMetadataOutput`, so it appears only when AVFoundation surfaces the tags. For packed-audio (`.aac`) HLS that means a separate ID3 tag after the segment's leading `transportStreamTimestamp` tag (iHeart streams do this). Streams that put `TIT2`/`TPE1` inside the leading timestamp tag (StreamTheWorld) report no in-stream metadata on iOS.

AVPlayer treats most Shoutcast/Icecast servers as seekable files and never surfaces their in-band ICY metadata. For those, read the title yourself and publish it with `updateMetadata(item)` (Kotlin) or `updateNowPlaying(title:artist:artworkURL:)` (Swift).

## Now Playing and artwork

Pass an `artworkURL` and the player fetches the image asynchronously: Now Playing shows the text at once and the artwork when it arrives. Fetching goes through an `ArtworkResolving`; the default, `URLSessionArtworkResolver`, uses `URLSession.shared` and its HTTP cache. Inject your own with `MediaPlayController(artworkResolver:)`. An explicit `artwork:` image skips the resolver.

Swift-only options on `MediaPlayController`:

- `userAgent`: sent as the `User-Agent` header of streams played afterwards (some radio servers reject requests without one).
- `forwardBufferSeconds`: preferred forward buffer; 0 keeps the system default.
- `onNextTrack` / `onPreviousTrack`: lock-screen and headphone buttons; they appear only while a handler is set (a playing queue provides its own).

## Queue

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

## Errors and lifecycle

Every `subscribe…` function returns a `Subscription`; call `cancel()` to stop that callback. Callbacks are delivered on the main thread. `subscribeError` reports failures as a platform error code (`PlaybackException.errorCode` on Android, `NSError.code` on iOS, for example -11828 "cannot open" for an unsupported stream format) and a message. Call `release()` when the player is no longer needed.

## Video

`player.videoView()` returns a native video surface (an ExoPlayer `SurfaceView` on Android, an `AVPlayerLayer`-backed view on iOS) to embed in your UI, for example with Compose's `AndroidView` or `UIKitView`. Android stretches to fill its bounds, iOS letterboxes, so fix the aspect ratio in your layout.

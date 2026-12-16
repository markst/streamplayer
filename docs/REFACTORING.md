# Refactoring backlog

Findings from a static review of the repository (no builds or tests were run, so items marked
*[unverified]* need confirming before fixing). Tick items off as they land. Suggested order: 1 → 2 → 3 → 4 → 5.

Paths are relative to `streamplayer/`; `native/StreamPlayer/` is abbreviated to `swift/`.

## 1. Likely bugs

- [ ] **`play(url:at:)` ignores `position`** — `swift/MediaPlayController.swift` forwards `at: nil`, so callers can never start at an offset.
- [ ] **Strong `self` in remote command handlers** — the play/pause closures in `swift/RemoteCommandCenter.swift` capture `self`; `MPRemoteCommandCenter.shared()` keeps them alive, so `deinit` (and its `removeTarget` calls) never runs.
- [ ] **Retain cycle controller ↔ remote command center** — `RemoteCommandCenter.streamPlayer` is a strong reference to the `MediaPlayController` that owns it. Make it `weak`/`unowned`. *[unverified]*
- [ ] **Android `skip` truncates** — `delta.toLong() * 1000` in `src/androidMain/.../PlatformMediaPlayer.android.kt` should be `(delta * 1000).toLong()`.
- [ ] **Android live duration is negative** — `exoPlayer.duration` is `C.TIME_UNSET` for live streams; iOS reports 0. Normalise to 0. *[unverified]*
- [ ] **Misleading error in `MediaPlayerService`** — it tells users to call `initialize(context)`, but `instance` is only set once a `PlatformMediaPlayer()` is constructed.

## 2. Dead or redundant code

- [ ] Delete the subscriber-less pipeline and stale `TODO` at the end of `MediaPlayController.configure`.
- [ ] Delete `filterSignficant` (unused, misspelled) in `swift/NowPlayingInfoCenter.swift`.
- [ ] Remove `#available(iOS 13.0, *)` (package targets iOS 14+).
- [ ] Remove `info.isLive = false` and the one-line `makePlayerItem` wrapper in `swift/Queue/QueueController.swift`.
- [ ] Remove unused `PlatformMediaPlayerInterface` (`src/commonMain/.../PlatformMediaPlayer.kt`).
- [ ] Remove unused `mavenPublish` from `gradle/libs.versions.toml`, the empty `buildscript {}` in `build.gradle.kts`, and `TYPESAFE_PROJECT_ACCESSORS` (single module) in `settings.gradle.kts`.
- [ ] Check whether `kotlin.swift-export.enabled` in `gradle.properties` is used; fix the misleading `#Composite Build Support` comment above `group=`.
- [ ] Check whether `import SwiftUI` in `MediaPlayController.swift` is needed.
- [ ] Decide on the public `MediaPlayController.rate` publisher (unused in the repo; removing is breaking).
- [ ] Fix doc comments in `VideoView.kt` / `VideoView.android.kt` that reference `streamplayer-compose` and `PlaybackVideoArea`, which are not in this repo.

## 3. Swift structure

- [ ] **Split `MediaPlayController` (≈450 lines).** Extract an `AudioSessionController` (the `#if os(iOS)` code plus notifications), and `+Publishers` / `+Subscriptions` extensions, as `+Queue` already does.
- [ ] **Convert `setupNotifications` to Combine** (see 3a).
- [ ] **Fold artwork resolution into the Now Playing pipeline** (see 3b).
- [ ] **Collapse the `play` overloads** — `play(url:)`, `play(url:at:)`, `play(url:at:info:)` and the plain-types overload overlap; one method carries the defaults and the rest forward to it.
- [ ] **One `CMTime(seconds:)` helper** instead of repeating `preferredTimescale: CMTimeScale(NSEC_PER_SEC)` (`MediaPlayController`, `QueueController`, `AVPlayer+Extensions`).
- [ ] **One `AVPlayer` exact-seek helper** — the seek block is duplicated in `MediaPlayController.play(url:at:info:)` and `QueueController.load`.
- [ ] **`QueueController.resetPreload()`** — `preloadRequest`, `preloadRequested`, `preloadedItem`, `indices` are reset in `clear`, `load` and `handleCurrentItem`.
- [ ] **`RemoteCommandCenter`** — helper for the repetitive command registration; name the hardcoded skip interval `30`; make `streamPlayer` a `let`.
- [ ] **Single source of truth for next/previous handlers** — currently in `MediaPlayController`, `RemoteCommandCenter` and `updateTrackCommands`.
- [ ] **Naming/layout** — rename `Progress` (shadows `Foundation.Progress`) to `PlaybackProgress`, also resolving its TODO; move `TimedMetadata` to its own file; make `NowPlayingInfoCenter.cancellables` private; make `NowPlayingInfo` `final` with `let` fields.
- [ ] **Replace `debugPrint`/`print`** with `os.Logger` (`updateNowPlaying` logs every few seconds).
- [ ] **State mapping** — `playbackState` maps `.unknown` and `@unknown default` to the same case; `StreamPlayerState.stopped` is only reachable via `@unknown default`, so Kotlin sees `PAUSED` after `stop()`. *[unverified]*

### 3a. `setupNotifications` → Combine

Replace the `addObserver(selector:)` / `@objc` handlers with `NotificationCenter.default.publisher(for:)`:

- `AVAudioSession.interruptionNotification` → map to an `.began` / `.ended(shouldResume)` value → `pause()` / `play()`.
- `AVAudioSession.routeChangeNotification` → map to (reason, previous route) → `play()` on headphones connected, `pause()` on headphones removed.
- Do the parsing in small pure functions (`userInfo` → value) so they can be unit tested without an audio session.
- Natural home is the extracted `AudioSessionController`; the controller then has no `@objc` handlers and no `#if` for notifications. macOS keeps a no-op.
- **Caveat:** store the subscriptions in their own set, not `cancellables` — `cancelSubscriptions()` empties that one and would silently stop interruption handling (the reason `queueBindings` exists).

### 3b. `resolveArtwork` in the Now Playing pipeline

Today `NowPlayingInfoCenter` keeps four extra vars for artwork — `resolvedArtwork`, `requestedArtworkURL`, `artworkCancellable`, `latest` — and `updateNowPlaying` has a side effect (it triggers the fetch, and the sink calls it again). Derive artwork as a publisher instead:

```swift
let artwork = publisher
    .map { $0?.artworkURL }
    .removeDuplicates()                       // same URL on a metadata refresh: no refetch, no retry of a failing URL
    .map { url in
        url.map { resolver.image(for: $0).prepend(nil).eraseToAnyPublisher() }
            ?? Just(nil).eraseToAnyPublisher()
    }
    .switchToLatest()                         // cancels the in-flight fetch for a previous URL
    .receive(on: DispatchQueue.main)

// Combine has no CombineLatest5: fold info + artwork first, then reuse CombineLatest4.
let infoAndArtwork = Publishers.CombineLatest(publisher, artwork)
```

`updateNowPlaying(info:artwork:state:progress:)` becomes pure (explicit `info.artwork` wins, else the resolved image). Removes all four vars and the re-entrant call.

Check while implementing:
- A new `NowPlayingInfo` is created on every `updateNowPlaying`, so `removeDuplicates` must key on the URL, not the object.
- Switching URL emits `nil` first (`prepend`), so the old image is cleared while the new one loads; today the old one stays until the new one arrives.
- `CombineLatest` can emit twice for one info change (new info with old artwork, then `nil`); harmless but worth a test with a stub `ArtworkResolving`.
- The 5 s progress throttle must not delay artwork arrival (any input triggers `CombineLatest4`, so it should not).

## 4. Cross-platform API consistency

- [ ] **Queue on Android** — `playQueue`/`nextItem`/`previousItem`/`jumpToItem`/`subscribeQueue` throw `UnsupportedOperationException`. Implement with Media3 playlists, or move the queue to an iOS-only interface.
- [ ] **Errors** — `subscribeError` is Swift-only and iOS never emits `PlaybackState.ERROR`. Add error reporting to the common API.
- [ ] **Lifecycle** — add `release()` to the common API (Android has one that nothing calls) and an unsubscribe handle for `subscribe*`.
- [ ] **Threading** — Android callbacks run on `Dispatchers.Default`, iOS on main. Make them consistent or document.
- [ ] **`StreamMetadata.EMPTY`** instead of repeating `StreamMetadata(null, null)`.
- [ ] **Android instances** — each `PlatformMediaPlayer()` builds an `ExoPlayer` and overwrites the global `instance`; make it a singleton or document it.
- [ ] **iOS actual** — remove `item!!` and the unchecked `it as NativeQueueItem`; add a `toNative()` mirror of `toCommon()`.
- [ ] **(Design decision, breaking)** the iOS actual extends `MediaPlayController`, leaking all Swift API into the Kotlin class. Composition would be cleaner.

## 5. Build and config

- [ ] Drop `-Xskip-metadata-version-check` unless something needs it.
- [ ] Revisit `jvmTarget = JVM_1_8` (minSdk 24; 11 or 17 is possible).
- [ ] `group` is set in both `gradle.properties` and `streamplayer/build.gradle.kts`; keep one.
- [ ] Declare `media3-extractor` explicitly (`TextInformationFrame` is currently transitive).
- [ ] Rename version key `media3Exoplayer` to `media3`.
- [ ] Two `Package.swift` manifests (root for consumers, `streamplayer/native` for Kotlin SwiftPM import) have drifted (only the root has the test target). Keep both, but document why, or generate one from the other.

## 6. Tests and docs

- [ ] Tests for the pure mappings: `TimedMetadata(items:)`, `toStreamMetadata()`, the notification parsing from 3a, and the artwork pipeline from 3b with a stub resolver. `kotlin-test` is declared but there are no Kotlin tests; Swift only covers `PlaybackQueue`.
- [ ] README: document the queue API, macOS support, `release()` and how to install the Swift package; "interpolation" probably means "interop".

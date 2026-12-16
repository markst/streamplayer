# Refactoring backlog

Findings from a static review of the repository, and what became of them. Every item below was checked
against `main` after the work landed (see the PR stack #18 to #31): `[x]` means the code on `main` does what the
item asked, `[ ]` means it is still open. Items that were marked *[unverified]* in the review were handled
defensively (the safe behaviour was implemented) rather than reproduced.

What the checks covered: `swift test` (macOS) and `xcodebuild test` (iOS simulator) for the Swift package, the Android
host tests (`PlaybackQueueTest`, `StreamMetadataMappingTest`), and the Android and iOS builds. None of this ran on a
device or emulator in CI; see section 7 for the gaps.

Paths are relative to `streamplayer/`; `native/StreamPlayer/` is abbreviated to `swift/`.

## 1. Likely bugs

- [x] **`play(url:at:)` ignores `position`** — `swift/MediaPlayController.swift` forwards `at: nil`, so callers can never start at an offset.
- [x] **Strong `self` in remote command handlers** — the play/pause closures in `swift/RemoteCommandCenter.swift` capture `self`; `MPRemoteCommandCenter.shared()` keeps them alive, so `deinit` (and its `removeTarget` calls) never runs.
- [x] **Retain cycle controller ↔ remote command center** — `RemoteCommandCenter.streamPlayer` is a strong reference to the `MediaPlayController` that owns it. Make it `weak`/`unowned`. *[unverified]*
- [x] **Android `skip` truncates** — `delta.toLong() * 1000` in `src/androidMain/.../PlatformMediaPlayer.android.kt` should be `(delta * 1000).toLong()`.
- [x] **Android live duration is negative** — `exoPlayer.duration` is `C.TIME_UNSET` for live streams; iOS reports 0. Normalise to 0. *[unverified]*
- [x] **Misleading error in `MediaPlayerService`** — it tells users to call `initialize(context)`, but `instance` is only set once a `PlatformMediaPlayer()` is constructed.

## 2. Dead or redundant code

- [x] Delete the subscriber-less pipeline and stale `TODO` at the end of `MediaPlayController.configure`.
- [x] Delete `filterSignficant` (unused, misspelled) in `swift/NowPlayingInfoCenter.swift`.
- [x] Remove `#available(iOS 13.0, *)` (package targets iOS 14+).
- [x] Remove `info.isLive = false` and the one-line `makePlayerItem` wrapper in `swift/Queue/QueueController.swift`.
- [x] Remove unused `PlatformMediaPlayerInterface` (`src/commonMain/.../PlatformMediaPlayer.kt`).
- [x] Remove unused `mavenPublish` from `gradle/libs.versions.toml`, the empty `buildscript {}` in `build.gradle.kts`, and `TYPESAFE_PROJECT_ACCESSORS` (single module) in `settings.gradle.kts`.
- [x] Check whether `kotlin.swift-export.enabled` in `gradle.properties` is used; fix the misleading `#Composite Build Support` comment above `group=`.
- [x] Check whether `import SwiftUI` in `MediaPlayController.swift` is needed.
- [x] Decide on the public `MediaPlayController.rate` publisher (unused in the repo; removing is breaking).
- [x] Fix doc comments in `VideoView.kt` / `VideoView.android.kt` that reference `streamplayer-compose` and `PlaybackVideoArea`, which are not in this repo.

## 3. Swift structure

- [x] **Split `MediaPlayController` (≈450 lines).** Extracted an `AudioSessionController` (the `#if os(iOS)` code plus notifications) and `+Subscriptions`, as `+Queue` already did. `+Publishers` was not extracted: the publishers are stored lazy properties, which cannot live in an extension.
- [x] **Convert `setupNotifications` to Combine** (see 3a).
- [x] **Fold artwork resolution into the Now Playing pipeline** (see 3b).
- [x] **Collapse the `play` overloads** — `play(url:)`, `play(url:at:)`, `play(url:at:info:)` and the plain-types overload overlap; one method carries the defaults and the rest forward to it.
- [x] **One `CMTime(seconds:)` helper** instead of repeating `preferredTimescale: CMTimeScale(NSEC_PER_SEC)` (`MediaPlayController`, `QueueController`, `AVPlayer+Extensions`).
- [x] **One `AVPlayer` exact-seek helper** — the seek block is duplicated in `MediaPlayController.play(url:at:info:)` and `QueueController.load`.
- [x] **`QueueController.resetPreload()`** — `preloadRequest`, `preloadRequested`, `preloadedItem`, `indices` are reset in `clear`, `load` and `handleCurrentItem`.
- [x] **`RemoteCommandCenter`** — helper for the repetitive command registration; name the hardcoded skip interval `30`; make `streamPlayer` weak.
- [x] **Single source of truth for next/previous handlers** — `RemoteCommandCenter` no longer keeps its own; `updateTrackCommands(for:)` is the only place that decides them.
- [x] **Naming/layout** — rename `Progress` (shadows `Foundation.Progress`) to `PlaybackProgress`, also resolving its TODO; move `TimedMetadata` to its own file; make `NowPlayingInfoCenter.cancellables` private; make `NowPlayingInfo` `final` with `let` fields.
- [x] **Replace `debugPrint`/`print`** with `os.Logger` (`updateNowPlaying` logs every few seconds).
- [x] **State mapping** — `playbackState` maps `.unknown` and `@unknown default` to the same case; `StreamPlayerState.stopped` is only reachable via `@unknown default`, so Kotlin sees `PAUSED` after `stop()`. *[unverified]*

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

- [x] **Queue on Android** — `playQueue`/`nextItem`/`previousItem`/`jumpToItem`/`subscribeQueue` throw `UnsupportedOperationException`. Implement with Media3 playlists, or move the queue to an iOS-only interface.
- [x] **Errors** — `subscribeError` is Swift-only and iOS never emits `PlaybackState.ERROR`. Add error reporting to the common API.
- [x] **Lifecycle** — add `release()` to the common API (Android has one that nothing calls) and an unsubscribe handle for `subscribe*`.
- [x] **Threading** — Android callbacks run on `Dispatchers.Default`, iOS on main. Make them consistent or document.
- [x] **`StreamMetadata.EMPTY`** instead of repeating `StreamMetadata(null, null)`.
- [x] **Android instances** — each `PlatformMediaPlayer()` builds an `ExoPlayer` and overwrites the global `instance`; make it a singleton or document it.
- [x] **iOS actual** — remove `item!!` and the unchecked `it as NativeQueueItem`; add a `toNative()` mirror of `toCommon()`.
- [ ] **(Design decision, breaking; deferred, still open)** the iOS actual extends `MediaPlayController` (`actual class PlatformMediaPlayer : MediaPlayController()`), so every `@objc public` Swift member (`userAgent`, `forwardBufferSeconds`, `onNextTrack`, `updateNowPlaying`, `retryCurrentItem`, `repeatsQueue`, `avPlayer`, ...) is callable on the Kotlin class even though it is not part of the common API. It also couples the two sides: Swift renames can break the actuals (the `nextQueueItem` / `previousQueueItem` ObjC names exist only to stop the actuals recursing into Swift extension functions), and the Swift `init()` must stay a designated initializer for the subclass. Options:
  1. **Accept it.** Keep the inheritance and close this item. Least work; the leak and the coupling stay.
  2. **Shrink the leak, keep inheritance.** Make the Swift members Kotlin does not need non-`@objc`, or move the iOS-only extras (`userAgent`, `updateNowPlaying`, `repeatsQueue`, ...) onto a separate Swift type. Kotlin then sees only what the common API needs, with no forwarding code. The shadowing and initializer coupling remain.
  3. **Composition with Kotlin delegation.** Hold the controller privately and avoid hand-written forwarding of `play()`, `pause()`, `stop()`, `skip` and `seekWithPosition` by declaring an `@objc` protocol in Swift with just the shared controls, making `MediaPlayController` conform to it, and writing `PlatformMediaPlayer : ThatProtocol by controller`. Open question: whether Kotlin accepts delegated members as the `actual` implementations of an `expect class` (otherwise explicit overrides come back); it needs a prototype. Protocol members must also have ObjC-compatible signatures. Hand-written forwarding of every common member (plain composition) was rejected as pure boilerplate.

  Breaking for anything that calls iOS-only members through `PlatformMediaPlayer` (options 2 and 3). Recommended: option 2 if the leak matters, otherwise option 1; try option 3 only as a small experiment.

## 5. Build and config

- [x] Drop `-Xskip-metadata-version-check` unless something needs it.
- [x] Revisit `jvmTarget = JVM_1_8` (minSdk 24; 11 or 17 is possible).
- [x] `group` is set in both `gradle.properties` and `streamplayer/build.gradle.kts`; keep one.
- [x] Declare `media3-extractor` explicitly (`TextInformationFrame` is currently transitive).
- [x] Rename version key `media3Exoplayer` to `media3`.
- [x] Two `Package.swift` manifests (root for consumers, `streamplayer/native` for Kotlin SwiftPM import) have drifted (only the root has the test target). Keep both, but document why, or generate one from the other.

## 6. Tests and docs

- [x] Tests for the pure mappings: `TimedMetadata(items:)`, `toStreamMetadata()`, the notification parsing from 3a, and the artwork pipeline from 3b with a stub resolver. `kotlin-test` is declared but there are no Kotlin tests; Swift only covers `PlaybackQueue`.
- [x] README: document the queue API, macOS support, `release()` and how to install the Swift package; "interpolation" probably means "interop".

## 7. Follow-ups found while landing this

Open items, none of them started.

- [ ] **Queue engines are untested.** `QueueController` (Swift) and `QueueController.android.kt` have no tests; only the pure `PlaybackQueue` models do. Preloading, resolver failures, `previous` restart and append-while-playing are verified only by manual runs.
- [ ] **Queue failure and retry are iOS/Swift only.** `retryCurrentItem(at:)`, `repeatsQueue`, `queueItemFailure` and `queueDidFinish` exist in Swift but not in the common Kotlin API; on Android a resolver failure is silent and there is no retry or repeat.
- [ ] **`RemoteCommandCenter` is untested** (live-aware skip and seek, track handlers, target removal on `deinit`); it talks to the shared `MPRemoteCommandCenter`, so it needs an injected double.
- [ ] **`MediaPlayController` is still ~290 lines** with the player, publishers and playback controls together; `+Publishers` could not be extracted because they are stored lazy properties.
- [ ] **Android `PlatformMediaPlayer.instance` is a process-wide global** that `MediaPlayerService` reads; the one-instance rule is documented, not enforced.
- [ ] **Device verification.** Background audio, lock-screen controls, interruption handling and gapless queue hand-off need runs on real devices and an Android emulator, in CI if possible.

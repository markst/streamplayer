# StreamPlayer

One media player, three ways to use it: as a **native Swift package**, as a **native Android library**, or as a **Kotlin Multiplatform** dependency that shares one API across both. It plays internet radio, long-form audio and video on Android, iOS and macOS.

<p align="center">
  <img src="docs/media/architecture.svg" alt="StreamPlayer architecture: Android apps use the Android library, iOS apps use the Swift package, Kotlin Multiplatform apps use the common API, which maps to both" width="760">
</p>

The iOS and macOS player is plain Swift on AVPlayer. The Android player is Kotlin on ExoPlayer. The Kotlin Multiplatform API sits on top of both and reuses that same Swift package through Kotlin's [SwiftPM import](https://kotlinlang.org/docs/multiplatform/multiplatform-spm-import.html), so the iOS code is never rewritten in Kotlin.

## Pick your path

| You are building | Use | Add it with |
|---|---|---|
| A native iOS or macOS app | The `StreamPlayer` Swift package | Swift Package Manager |
| A native Android app | The `:streamplayer` Android library | Gradle |
| A Kotlin Multiplatform app | `PlatformMediaPlayer` in `commonMain` | Gradle |

```swift
// Swift package
.package(url: "https://github.com/markst/streamplayer", branch: "main")
```

Setup for each path, including the Android manifest and the Gradle composite build, is in [Getting started](docs/getting-started.md).

## Learn more

- [Getting started](docs/getting-started.md): install and basic usage for Swift, Android and Kotlin Multiplatform.
- [Features](docs/features.md): what each platform supports, stream metadata, Now Playing, queue, errors and video.
- [Development](docs/development.md): repository layout, build and test.

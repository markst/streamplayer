# Development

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

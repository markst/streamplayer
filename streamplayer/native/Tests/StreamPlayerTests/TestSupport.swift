import Combine
import Foundation
@testable import StreamPlayer

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Spins the main run loop so `receive(on: DispatchQueue.main)` hops and throttles can deliver.
func settle(_ seconds: TimeInterval = 0.05) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
}

func testImage() -> PlatformImage {
#if canImport(UIKit)
    UIImage()
#else
    NSImage(size: NSSize(width: 1, height: 1))
#endif
}

final class FakeStreamPlayer: StreamPlayerType {
    let stateSubject = CurrentValueSubject<StreamPlayerState, Never>(.playing)
    let progressSubject = CurrentValueSubject<PlaybackProgress, Never>(PlaybackProgress(elapsed: 0, duration: 0))

    var state: AnyPublisher<StreamPlayerState, Never> { stateSubject.eraseToAnyPublisher() }
    var playProgress: AnyPublisher<PlaybackProgress, Never> { progressSubject.eraseToAnyPublisher() }
    var isPlaying: AnyPublisher<Bool, Never> { Empty().eraseToAnyPublisher() }
    var didPlayToEndTime: AnyPublisher<NowPlayingInfo?, Never> { Empty().eraseToAnyPublisher() }
    var timedMetadata: AnyPublisher<TimedMetadata, Never> { Empty().eraseToAnyPublisher() }

    func play(url: URL, at position: NSNumber?, info: NowPlayingInfo?) {}
    func play() {}
    func pause() {}
    func stop() {}
    func togglePlaying() {}
    func skip(_ delta: Double) {}
    func seek(position: TimeInterval) {}
}

import Combine
import Foundation

public protocol StreamPlayerType: AnyObject {
    var state: AnyPublisher<StreamPlayerState, Never> { get }
    var playProgress: AnyPublisher<PlaybackProgress, Never> { get }
    var isPlaying: AnyPublisher<Bool, Never> { get }
    var didPlayToEndTime: AnyPublisher<NowPlayingInfo?, Never> { get }
    var timedMetadata: AnyPublisher<TimedMetadata, Never> { get }

    func play(url: URL, at position: NSNumber?, info: NowPlayingInfo?)

    func play()
    func pause()
    func stop()
    func togglePlaying()

    func skip(_ delta: Double)
    func seek(position: TimeInterval)
}

public struct PlaybackProgress {
    /// Seconds played.
    public let elapsed: TimeInterval
    /// Seconds; 0 when unknown (e.g. a live stream).
    public let duration: TimeInterval
}

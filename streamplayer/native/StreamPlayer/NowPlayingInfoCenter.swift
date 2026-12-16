import AVFoundation
import MediaPlayer
import Combine
#if canImport(UIKit)
import UIKit
public typealias PlatformImage = UIImage
#else
import AppKit
public typealias PlatformImage = NSImage
#endif

public final class NowPlayingInfo: NSObject {
    let title: String
    let artist: String?
    let artwork: PlatformImage?
    let artworkURL: URL?
    let duration: Double?

    /// Live stream (internet radio). Takes precedence over the reported duration: servers that answer range
    /// requests make AVPlayer report a large finite duration for a live stream.
    @objc public let isLive: Bool

    /// Pass `artworkURL` and the player's `ArtworkResolving` fetches the image asynchronously: Now Playing
    /// shows the text immediately and the image once it arrives. An explicit `artwork` takes precedence.
    public init(
        title: String,
        artist: String? = nil,
        artwork: PlatformImage? = nil,
        artworkURL: URL? = nil,
        duration: Double? = nil,
        isLive: Bool = false
    ) {
        self.title = title
        self.artist = artist
        self.artwork = artwork
        self.artworkURL = artworkURL
        self.duration = duration
        self.isLive = isLive
    }
}

/// Where Now Playing is written: `MPNowPlayingInfoCenter.default()` in production, a recorder in tests.
protocol NowPlayingInfoTarget: AnyObject {
    var nowPlayingInfo: [String: Any]? { get set }
    var playbackState: MPNowPlayingPlaybackState { get set }
}

extension MPNowPlayingInfoCenter: NowPlayingInfoTarget {}

/// Publishes the current item, player state, progress and artwork to the system Now Playing target.
///
/// Artwork is derived in the same pipeline: a new artwork URL clears the previous image until the new one arrives,
/// a refresh with the same URL neither refetches nor retries a failed URL, and an explicit `artwork` skips the resolver.
final class NowPlayingInfoCenter {
    private var cancellables: Set<AnyCancellable> = []

    init(
        streamPlayer: StreamPlayerType,
        nowPlayingInfo: AnyPublisher<NowPlayingInfo?, Never>,
        artworkResolver: ArtworkResolving,
        target: NowPlayingInfoTarget = MPNowPlayingInfoCenter.default(),
        progressThrottle: DispatchQueue.SchedulerTimeType.Stride = .seconds(5)
    ) {
        let artwork = nowPlayingInfo
            .map { $0?.artwork == nil ? $0?.artworkURL : nil }
            .removeDuplicates()
            .map { url -> AnyPublisher<PlatformImage?, Never> in
                guard let url else { return Just(nil).eraseToAnyPublisher() }
                return artworkResolver.image(for: url).prepend(nil).eraseToAnyPublisher()
            }
            .switchToLatest()
            .receive(on: DispatchQueue.main)

        Publishers
            .CombineLatest4(
                streamPlayer.state,
                streamPlayer.playProgress
                    .throttle(for: progressThrottle, scheduler: DispatchQueue.main, latest: true),
                nowPlayingInfo,
                artwork
            )
            .sink { [target] state, progress, info, image in
                target.nowPlayingInfo = state == .failed
                    ? nil
                    : Self.dictionary(info: info, artwork: image, progress: progress)
            }
            .store(in: &cancellables)

        streamPlayer.state
            .map(Self.playbackState(for:))
            .sink { [target] in target.playbackState = $0 }
            .store(in: &cancellables)
    }

    static func playbackState(for state: StreamPlayerState) -> MPNowPlayingPlaybackState {
        switch state {
        case .paused:
            return .paused
        case .playing, .buffering:
            return .playing
        case .stopped, .failed:
            return .stopped
        }
    }

    static func dictionary(info: NowPlayingInfo?, artwork: PlatformImage?, progress: PlaybackProgress) -> [String: Any]? {
        guard let info else { return nil }

        var dictionary = [String: Any]()
        let duration = info.isLive ? nil
            : (progress.duration.isNaN || progress.duration <= 0) == false ? progress.duration : info.duration
        dictionary[MPNowPlayingInfoPropertyIsLiveStream] = duration == nil
        dictionary[MPNowPlayingInfoPropertyElapsedPlaybackTime] = progress.elapsed
        dictionary[MPNowPlayingInfoPropertyMediaType] = NSNumber(value: MPNowPlayingInfoMediaType.audio.rawValue)

        dictionary[MPMediaItemPropertyPlaybackDuration] = duration
        dictionary[MPMediaItemPropertyTitle] = info.title
        dictionary[MPMediaItemPropertyArtist] = info.artist
        dictionary[MPMediaItemPropertyArtwork] = (info.artwork ?? artwork).map { image in
            MPMediaItemArtwork(
                boundsSize: image.size,
                requestHandler: { _ in image }
            )
        }
        return dictionary
    }
}

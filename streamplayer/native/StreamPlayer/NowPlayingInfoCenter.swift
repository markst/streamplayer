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

    /// Pass `artworkURL` and the player's `ArtworkResolving` fetches the image asynchronously: Now Playing
    /// shows the text immediately and the image once it arrives. An explicit `artwork` takes precedence.
    public init(title: String, artist: String? = nil, artwork: PlatformImage? = nil, artworkURL: URL? = nil, duration: Double? = nil) {
        self.title = title
        self.artist = artist
        self.artwork = artwork
        self.artworkURL = artworkURL
        self.duration = duration
    }
}

public class NowPlayingInfoCenter {
    internal var cancellables: Set<AnyCancellable> = []
    
    // MARK: - Init
    
    public init(
        streamPlayer: StreamPlayerType,
        publisher: AnyPublisher<NowPlayingInfo?, Never>
    ) {
        Publishers
            .CombineLatest3(
                streamPlayer.state,
                streamPlayer.playProgress
                    .throttle(for: .seconds(5), scheduler: DispatchQueue.main, latest: true),
                publisher
            )
            .sink { [weak self] (state, playProgress, info) in
                if state == .failed {
                    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
                } else {
                    self?.updateNowPlaying(info: info, state: state, progress: playProgress)
                }
            }
            .store(in: &cancellables)
        
        streamPlayer.state
            .map { state -> MPNowPlayingPlaybackState in
                switch state {
                case .paused:
                    return .paused
                case .playing, .buffering:
                    return .playing
                case .stopped, .failed:
                    return .stopped
                }
            }
            .sink {
                MPNowPlayingInfoCenter.default().playbackState = $0
            }
            .store(in: &cancellables)
    }
    
    func updateNowPlaying(info: NowPlayingInfo?, state: StreamPlayerState, progress: PlaybackProgress) {
        guard let info else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        var nowPlayingInfo = [String: Any]()
        let duration = (progress.duration.isNaN || progress.duration <= 0) == false ? progress.duration : info.duration
        nowPlayingInfo[MPNowPlayingInfoPropertyIsLiveStream] = duration == nil
        nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = progress.elapsed
        nowPlayingInfo[MPNowPlayingInfoPropertyMediaType] = NSNumber(value: MPNowPlayingInfoMediaType.audio.rawValue)

        nowPlayingInfo[MPMediaItemPropertyPlaybackDuration] = duration
        nowPlayingInfo[MPMediaItemPropertyTitle] = info.title
        nowPlayingInfo[MPMediaItemPropertyArtist] = info.artist
        nowPlayingInfo[MPMediaItemPropertyArtwork] = info.artwork.map { image in
            MPMediaItemArtwork(
                boundsSize: image.size,
                requestHandler: { _ in image }
            )
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
    }
}

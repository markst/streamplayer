import AVFoundation
import Combine
import os

@objc public class MediaPlayController: NSObject, StreamPlayerType {
    internal var player: AVQueuePlayer
    internal var cancellables: Set<AnyCancellable> = []
    internal var remoteCommandCenter: RemoteCommandCenter?
    internal var nowPlayingInfoCenter: NowPlayingInfoCenter?
    @Published
    internal var nowPlayingInfo: NowPlayingInfo?

    /// Sent as the `User-Agent` request header of every stream played from now on. Some radio
    /// servers reject requests without one.
    @objc public var userAgent: String?

    /// Forward buffer to aim for in seconds; 0 keeps the system default.
    @objc public var forwardBufferSeconds: Double = 0

    /// Lock-screen / headphone next- and previous-track buttons. Set these to let the app switch
    /// between streams; the buttons are hidden while they are nil.
    @objc public var onNextTrack: (() -> Void)? {
        didSet { updateTrackCommands() }
    }
    @objc public var onPreviousTrack: (() -> Void)? {
        didSet { updateTrackCommands() }
    }
    
    private let notificationCenter: NotificationCenter
    let audioSession: AudioSessionController

    /// Internal wiring. Kept apart from `cancellables`, which `cancelSubscriptions()` empties.
    internal var bindings = Set<AnyCancellable>()

    // MARK: - Init

    public override init() {
        self.player = AVQueuePlayer()
        self.notificationCenter = .default
        self.audioSession = AudioSessionController(notificationCenter: .default)

        super.init()
        configure(artworkResolver: URLSessionArtworkResolver())
    }

    public init(artworkResolver: ArtworkResolving, notificationCenter: NotificationCenter = .default) {
        self.player = AVQueuePlayer()
        self.notificationCenter = notificationCenter
        self.audioSession = AudioSessionController(notificationCenter: notificationCenter)

        super.init()
        configure(artworkResolver: artworkResolver)
    }

    private func configure(artworkResolver: ArtworkResolving) {
        self.remoteCommandCenter = .init(
            streamPlayer: self,
            nowPlayingInfo: $nowPlayingInfo.eraseToAnyPublisher()
        )
        self.nowPlayingInfoCenter = .init(
            streamPlayer: self,
            nowPlayingInfo: $nowPlayingInfo.eraseToAnyPublisher(),
            artworkResolver: artworkResolver
        )

        audioSession.commands
            .sink { [weak self] command in
                switch command {
                case .play: self?.play()
                case .pause: self?.pause()
                }
            }
            .store(in: &bindings)

        // Replace `nowPlayingInfo` on completion
        didPlayToEndTime
            .map { _ in () }
            .handleEvents(receiveOutput: { [weak self] _ in self?.audioSession.deactivate() })
            .map { _ in nil }
            .assign(to: &$nowPlayingInfo)
    }

    func updateTrackCommands() {
        remoteCommandCenter?.setTrackHandlers(next: onNextTrack, previous: onPreviousTrack)
    }

    // Narrow read-only accessor so platform video views can bind AVPlayerLayer
    // without exposing the mutable AVQueuePlayer internals.
    @objc public var avPlayer: AVPlayer { player }

    // MARK: - StreamPlayerType

    public lazy var isPlaying: AnyPublisher<Bool, Never> = {
        player.publisher(for: \.rate)
            .map { $0 != 0 }
            .share()
            .eraseToAnyPublisher()
    }()

    public lazy var state: AnyPublisher<StreamPlayerState, Never> = {
        let itemStatus = player.publisher(for: \.currentItem)
            .map { item -> AnyPublisher<AVPlayerItem.Status?, Never> in
                guard let item else { return Just(nil).eraseToAnyPublisher() }
                return item.publisher(for: \.status).map(Optional.some).eraseToAnyPublisher()
            }
            .switchToLatest()
        return Publishers
            .CombineLatest(player.publisher(for: \.timeControlStatus), itemStatus)
            .map { StreamPlayerState.from(timeControlStatus: $0, itemStatus: $1) }
            .removeDuplicates()
            .share()
            .eraseToAnyPublisher()
    }()

    public lazy var playProgress: AnyPublisher<PlaybackProgress, Never> = {
        player
            .publisher(for: \.currentItem)
            .compactMap { $0 }
            .map { [player] item in
                Publishers
                    .CombineLatest(
                        player
                            .periodicTimePublisher()
                            .prepend(.zero),
                        item.publisher(for: \.duration)
                            // Live streams report an indefinite duration; treat it as 0 so progress,
                            // and therefore Now Playing, still publishes.
                            .map { $0.isValidCMTime ? $0 : .zero }
                    )
                    .map {
                        PlaybackProgress(
                            elapsed: player.currentTime().finiteSeconds,
                            duration: $0.1.seconds
                        )
                    }
            }
            .switchToLatest()
            .share()
            .eraseToAnyPublisher()
    }()

    lazy public var errorPublisher: AnyPublisher<Error, Never> = {
        player.publisher(for: \.currentItem)
            .compactMap { $0?.publisher(for: \.error) }
            .switchToLatest()
            .compactMap { $0 }
            .eraseToAnyPublisher()
    }()

    lazy public var didPlayToEndTime: AnyPublisher<NowPlayingInfo?, Never> = {
        let notificationCenter = notificationCenter
        return player
            .publisher(for: \.currentItem)
            .compactMap {
                notificationCenter.publisher(
                    for: AVPlayerItem.didPlayToEndTimeNotification,
                    object: $0
                )
                .compactMap { $0.object as? CustomAVPlayerItem }
            }
            .switchToLatest()
            .map { $0.info }
            .share()
            .eraseToAnyPublisher()
    }()

    /// Emits `.empty` when the item changes or is cleared, then each ID3 title/artist update.
    public lazy var timedMetadata: AnyPublisher<TimedMetadata, Never> = {
        player
            .publisher(for: \.currentItem)
            .map { item -> AnyPublisher<TimedMetadata, Never> in
                guard let item = item as? CustomAVPlayerItem else {
                    return Just(TimedMetadata.empty).eraseToAnyPublisher()
                }
                return item.pushedMetadata
                    .prepend(.empty)
                    .eraseToAnyPublisher()
            }
            .switchToLatest()
            .removeDuplicates()
            .share()
            .eraseToAnyPublisher()
    }()

    // MARK: - Playback Controls

    /// Plain-types overload for callers that cannot construct a `NowPlayingInfo` (Kotlin).
    /// `artist` is shown as the subtitle; `isLive` hides skip/seek and the progress bar.
    @objc public func play(url: URL, title: String, artist: String?, artworkURL: URL?, isLive: Bool) {
        play(url: url, at: nil, info: NowPlayingInfo(title: title, artist: artist, artworkURL: artworkURL, isLive: isLive))
    }

    @objc public func play(url: URL, at position: NSNumber? = nil, info: NowPlayingInfo? = nil) {
        Logger.player.debug("play \(url.absoluteString) at \(position?.doubleValue ?? 0)")
        audioSession.activate()

        let playerItem = CustomAVPlayerItem(
            url: url,
            info: info,
            userAgent: userAgent,
            preferredForwardBufferDuration: forwardBufferSeconds
        )
        player.replaceCurrentItem(with: playerItem)

        if let startTime = position?.doubleValue {
            player.seekExactly(to: startTime)
        }

        player.play()
        nowPlayingInfo = info
    }

    @objc public func play() {
        Logger.player.debug("play")
        player.play()
    }

    @objc public func pause() {
        Logger.player.debug("pause")
        player.pause()
    }

    @objc public func stop() {
        Logger.player.debug("stop")
        player.pause()
        player.replaceCurrentItem(with: nil)
        nowPlayingInfo = nil
    }

    /// Updates what the lock screen shows for the current item without restarting playback.
    /// `artist` (the subtitle) is always replaced; a nil `title` or `artworkURL` keeps the current one.
    /// Duration and the live flag are kept.
    @objc public func updateNowPlaying(title: String?, artist: String?, artworkURL: URL?) {
        guard let info = nowPlayingInfo else { return }
        // A new URL replaces any image that was supplied directly.
        updateNowPlaying(NowPlayingInfo(
            title: title ?? info.title,
            artist: artist,
            artwork: artworkURL == nil ? info.artwork : nil,
            artworkURL: artworkURL ?? info.artworkURL,
            duration: info.duration,
            isLive: info.isLive
        ))
    }

    /// Replaces the Now Playing info for the current item, e.g. when live stream metadata changes.
    @objc public func updateNowPlaying(_ info: NowPlayingInfo?) {
        nowPlayingInfo = info
    }

    @objc public func togglePlaying() {
        Logger.player.debug("togglePlaying")
        if player.rate != 0 {
            pause()
        } else {
            play()
        }
    }

    @objc public func skip(_ delta: Double) {
        Logger.player.debug("skip")
        let currentTime = player.currentTime()
        let newTime = CMTimeGetSeconds(currentTime) + delta
        seek(position: newTime)
    }

    @objc public func seek(position: TimeInterval) {
        Logger.player.debug("seek")
        player.seek(to: CMTime(seconds: position))
    }

    
    // MARK: - Value Getters

    @objc public func currentTime() -> NSNumber? {
        guard player.currentTime().isValidCMTime else { return nil }
        return NSNumber(value: player.currentTime().seconds)
    }
    
    // MARK: - Subscriptions

    @objc public func subscribeProgress(callback: @escaping (_ progress: TimeInterval, _ duration: TimeInterval) -> Void) {
        playProgress
            .map { ($0.elapsed, $0.duration) }
            .sink(receiveValue: callback)
            .store(in: &cancellables)
    }

    @objc public func subscribeState(callback: @escaping (StreamPlayerState) -> Void) {
        state
            .sink(receiveValue: callback)
            .store(in: &cancellables)
    }

    @objc public func cancelSubscriptions() {
        cancellables.removeAll()
    }
}

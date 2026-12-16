import Foundation
#if os(iOS)
import UIKit
#endif
import Combine
import MediaPlayer

class RemoteCommandCenter {

    static let skipInterval: NSNumber = 30

    private weak var streamPlayer: StreamPlayerType?
    private let commandCenter: MPRemoteCommandCenter
    private var nextTrack: (() -> Void)?
    private var previousTrack: (() -> Void)?
    @Published
    private var state: StreamPlayerState = .stopped
    private var cancellables: Set<AnyCancellable> = []
    /// Registered command targets; closure targets are removed by the token `addTarget` returned.
    private var targets: [(command: MPRemoteCommand, token: Any)] = []

    // MARK: - Init

    init(
        streamPlayer: StreamPlayerType,
        nowPlayingInfo: AnyPublisher<NowPlayingInfo?, Never>,
        commandCenter: MPRemoteCommandCenter = .shared()
    ) {
        self.streamPlayer = streamPlayer
        self.commandCenter = commandCenter
        streamPlayer.state.assign(to: &$state)

        // Skip and seek only make sense for items with a duration that are not live streams.
        // Servers that answer range requests (most Icecast) make AVPlayer report a large finite
        // duration for a live stream, so `NowPlayingInfo.isLive` takes precedence over it.
        Publishers.CombineLatest(
            streamPlayer.playProgress.map { $0.duration > 0 },
            nowPlayingInfo.map { $0?.isLive ?? false }
        )
        .map { hasDuration, isLive in hasDuration && !isLive }
        .removeDuplicates()
        .sink { [weak self] seekable in self?.setSeekingEnabled(seekable) }
        .store(in: &cancellables)

        setupRemoteCommandCenter()
    }

    deinit {
        targets.forEach { $0.command.removeTarget($0.token) }

#if os(iOS)
        UIApplication.shared.endReceivingRemoteControlEvents()
#endif
    }

    private func register(
        _ command: MPRemoteCommand,
        _ handler: @escaping (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus
    ) {
        targets.append((command, command.addTarget(handler: handler)))
    }

    func setupRemoteCommandCenter() {
#if os(iOS)
        UIApplication.shared.beginReceivingRemoteControlEvents() /// Required for `MPNowPlayingInfoCenter`
#endif

        commandCenter.togglePlayPauseCommand.isEnabled = true
        register(commandCenter.togglePlayPauseCommand) { [weak self] _ in
            guard let player = self?.streamPlayer else { return .noActionableNowPlayingItem }
            player.togglePlaying()
            return .success
        }
        commandCenter.playCommand.isEnabled = true
        register(commandCenter.playCommand) { [weak self] _ in
            guard let self, let player = streamPlayer, state != .playing else { return .noActionableNowPlayingItem }
            player.play()
            return .success
        }
        commandCenter.pauseCommand.isEnabled = true
        register(commandCenter.pauseCommand) { [weak self] _ in
            guard let self, let player = streamPlayer, state == .playing else { return .noActionableNowPlayingItem }
            player.pause()
            return .success
        }
        register(commandCenter.nextTrackCommand) { [weak self] _ in
            guard let handler = self?.nextTrack else { return .noActionableNowPlayingItem }
            handler()
            return .success
        }
        register(commandCenter.previousTrackCommand) { [weak self] _ in
            guard let handler = self?.previousTrack else { return .noActionableNowPlayingItem }
            handler()
            return .success
        }
        commandCenter.stopCommand.isEnabled = true
        register(commandCenter.stopCommand) { [weak self] _ in
            guard let player = self?.streamPlayer else { return .noActionableNowPlayingItem }
            player.stop()
            return .success
        }

        commandCenter.skipForwardCommand.isEnabled = true
        commandCenter.skipForwardCommand.preferredIntervals = [Self.skipInterval]
        register(commandCenter.skipForwardCommand) { [weak self] event in
            guard let player = self?.streamPlayer else { return .noActionableNowPlayingItem }
            guard let interval = (event as? MPSkipIntervalCommandEvent)?.interval else { return .commandFailed }
            player.skip(interval)
            return .success
        }

        commandCenter.skipBackwardCommand.isEnabled = true
        commandCenter.skipBackwardCommand.preferredIntervals = [Self.skipInterval]
        register(commandCenter.skipBackwardCommand) { [weak self] event in
            guard let player = self?.streamPlayer else { return .noActionableNowPlayingItem }
            guard let interval = (event as? MPSkipIntervalCommandEvent)?.interval else { return .commandFailed }
            player.skip(-interval)
            return .success
        }

        commandCenter.changePlaybackPositionCommand.isEnabled = true
        register(commandCenter.changePlaybackPositionCommand) { [weak self] event in
            guard let player = self?.streamPlayer else { return .noActionableNowPlayingItem }
            guard let positionTime = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            player.seek(position: positionTime)
            return .success
        }
    }

    /// Applies the effective next/previous handlers; a command is enabled only while it has one.
    func setTrackHandlers(next: (() -> Void)?, previous: (() -> Void)?) {
        nextTrack = next
        previousTrack = previous
        commandCenter.nextTrackCommand.isEnabled = next != nil
        commandCenter.previousTrackCommand.isEnabled = previous != nil
    }

    /// Toggle the skip and seek commands, such as when a live stream has no duration to seek in.
    private func setSeekingEnabled(_ enabled: Bool) {
        commandCenter.skipForwardCommand.isEnabled = enabled
        commandCenter.skipBackwardCommand.isEnabled = enabled
        commandCenter.changePlaybackPositionCommand.isEnabled = enabled
    }
}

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
    @Published
    private var state: StreamPlayerState = .stopped
    /// Registered command targets; closure targets are removed by the token `addTarget` returned.
    private var targets: [(command: MPRemoteCommand, token: Any)] = []

    // MARK: - Init

    init(
        streamPlayer: StreamPlayerType,
        commandCenter: MPRemoteCommandCenter = .shared()
    ) {
        self.streamPlayer = streamPlayer
        self.commandCenter = commandCenter
        streamPlayer.state.assign(to: &$state)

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

    /// Toggle the skip buttons visibility, such as when live stream.
    func skip(enabled: Bool) {
        commandCenter.skipForwardCommand.isEnabled = enabled
        commandCenter.skipBackwardCommand.isEnabled = enabled
    }
}

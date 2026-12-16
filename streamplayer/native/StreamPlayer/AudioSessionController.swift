import AVFoundation
import Combine
import os

/// What an audio-session event asks the player to do.
enum AudioSessionCommand: Equatable {
    case play
    case pause
}

#if os(iOS)
/// Owns the audio session and turns its interruption and route-change notifications into player commands.
final class AudioSessionController {
    let commands: AnyPublisher<AudioSessionCommand, Never>
    private let session: AVAudioSession

    init(session: AVAudioSession = .sharedInstance(), notificationCenter: NotificationCenter) {
        self.session = session

        let interruptions = notificationCenter
            .publisher(for: AVAudioSession.interruptionNotification)
            .compactMap { Self.command(forInterruption: $0.userInfo) }
        let routeChanges = notificationCenter
            .publisher(for: AVAudioSession.routeChangeNotification)
            .compactMap { [weak session] in
                Self.command(
                    forRouteChange: $0.userInfo,
                    currentOutputs: session?.currentRoute.outputs.map(\.portType) ?? []
                )
            }
        commands = interruptions
            .merge(with: routeChanges)
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    func activate() {
        do {
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
            try session.setActive(true)
        } catch {
            Logger.player.error("Audio session activation failed: \(error.localizedDescription)")
        }
    }

    func deactivate() {
        do {
            try session.setActive(false)
        } catch {
            Logger.player.error("Audio session deactivation failed: \(error.localizedDescription)")
        }
    }

    /// Pause when an interruption begins; resume when it ends and the system says we should.
    static func command(forInterruption userInfo: [AnyHashable: Any]?) -> AudioSessionCommand? {
        guard let userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return nil }

        switch type {
        case .began:
            return .pause
        case .ended:
            guard let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt else { return nil }
            return AVAudioSession.InterruptionOptions(rawValue: optionsValue).contains(.shouldResume) ? .play : nil
        @unknown default:
            return nil
        }
    }

    /// Play when headphones are connected; pause when they are unplugged.
    static func command(forRouteChange userInfo: [AnyHashable: Any]?, currentOutputs: [AVAudioSession.Port]) -> AudioSessionCommand? {
        guard let userInfo,
              let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return nil }

        switch reason {
        case .newDeviceAvailable:
            return currentOutputs.contains(.headphones) ? .play : nil
        case .oldDeviceUnavailable:
            guard let previousRoute = userInfo[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription else { return nil }
            return previousRoute.outputs.contains { $0.portType == .headphones } ? .pause : nil
        default:
            return nil
        }
    }
}
#else
/// macOS has no AVAudioSession; the system arbitrates audio output.
final class AudioSessionController {
    let commands: AnyPublisher<AudioSessionCommand, Never> = Empty().eraseToAnyPublisher()

    init(notificationCenter: NotificationCenter) {}

    func activate() {}
    func deactivate() {}
}
#endif

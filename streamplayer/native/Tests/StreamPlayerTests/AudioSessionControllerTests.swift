#if os(iOS)
import AVFoundation
import Combine
import XCTest
@testable import StreamPlayer

final class AudioSessionControllerTests: XCTestCase {
    private func interruption(_ type: AVAudioSession.InterruptionType, options: AVAudioSession.InterruptionOptions? = nil) -> [AnyHashable: Any] {
        var userInfo: [AnyHashable: Any] = [AVAudioSessionInterruptionTypeKey: type.rawValue]
        if let options { userInfo[AVAudioSessionInterruptionOptionKey] = options.rawValue }
        return userInfo
    }

    private func routeChange(_ reason: AVAudioSession.RouteChangeReason) -> [AnyHashable: Any] {
        [AVAudioSessionRouteChangeReasonKey: reason.rawValue]
    }

    func testAnInterruptionThatBeginsPauses() {
        XCTAssertEqual(AudioSessionController.command(forInterruption: interruption(.began)), .pause)
    }

    func testAnInterruptionThatEndsResumesOnlyWhenTheSystemSaysSo() {
        XCTAssertEqual(AudioSessionController.command(forInterruption: interruption(.ended, options: .shouldResume)), .play)
        XCTAssertNil(AudioSessionController.command(forInterruption: interruption(.ended, options: [])))
    }

    func testMalformedInterruptionsAreIgnored() {
        XCTAssertNil(AudioSessionController.command(forInterruption: nil))
        XCTAssertNil(AudioSessionController.command(forInterruption: [:]))
    }

    func testConnectingHeadphonesPlays() {
        let command = AudioSessionController.command(forRouteChange: routeChange(.newDeviceAvailable), currentOutputs: [.headphones])
        XCTAssertEqual(command, .play)
    }

    func testConnectingOtherOutputsDoesNothing() {
        let command = AudioSessionController.command(forRouteChange: routeChange(.newDeviceAvailable), currentOutputs: [.builtInSpeaker])
        XCTAssertNil(command)
    }

    func testARemovedDeviceWithoutAPreviousRouteDoesNothing() {
        XCTAssertNil(AudioSessionController.command(forRouteChange: routeChange(.oldDeviceUnavailable), currentOutputs: []))
    }

    func testInterruptionNotificationsArriveAsCommandsOnTheInjectedCenter() {
        let center = NotificationCenter()
        let controller = AudioSessionController(notificationCenter: center)
        var received: [AudioSessionCommand] = []
        let subscription = controller.commands.sink { received.append($0) }

        center.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: interruption(.began))
        settle()

        XCTAssertEqual(received, [.pause])
        subscription.cancel()
    }
}
#endif

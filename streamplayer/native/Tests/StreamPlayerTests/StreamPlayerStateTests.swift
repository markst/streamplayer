import AVFoundation
import XCTest
@testable import StreamPlayer

final class StreamPlayerStateTests: XCTestCase {
    func testNoItemIsStoppedWhateverTheTimeControlStatus() {
        XCTAssertEqual(StreamPlayerState.from(timeControlStatus: .playing, itemStatus: nil), .stopped)
        XCTAssertEqual(StreamPlayerState.from(timeControlStatus: .paused, itemStatus: nil), .stopped)
    }

    func testFailedItemIsFailed() {
        XCTAssertEqual(StreamPlayerState.from(timeControlStatus: .playing, itemStatus: .failed), .failed)
    }

    func testWaitingIsBuffering() {
        XCTAssertEqual(StreamPlayerState.from(timeControlStatus: .waitingToPlayAtSpecifiedRate, itemStatus: .readyToPlay), .buffering)
    }

    func testPausedWithAnItemIsPaused() {
        XCTAssertEqual(StreamPlayerState.from(timeControlStatus: .paused, itemStatus: .unknown), .paused)
    }

    func testPlayingIsPlaying() {
        XCTAssertEqual(StreamPlayerState.from(timeControlStatus: .playing, itemStatus: .readyToPlay), .playing)
    }
}

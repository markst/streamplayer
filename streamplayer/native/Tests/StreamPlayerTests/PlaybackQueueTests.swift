import XCTest
@testable import StreamPlayer

final class PlaybackQueueTests: XCTestCase {
    private let items = (0..<3).map { QueueItem(id: "\($0)", title: "Item \($0)", artist: nil, artworkURL: nil, duration: nil) }

    private func queue(at index: Int, repeats: Bool = false) -> PlaybackQueue {
        PlaybackQueue(items: items, startIndex: index, repeats: repeats)
    }

    func testNextIndexAdvancesInTheMiddle() {
        XCTAssertEqual(queue(at: 1).nextIndex, 2)
    }

    func testNextIndexStopsAtTheEndWithoutRepeat() {
        XCTAssertNil(queue(at: 2).nextIndex)
    }

    func testNextIndexWrapsWithRepeat() {
        XCTAssertEqual(queue(at: 2, repeats: true).nextIndex, 0)
    }

    func testPreviousIndexStepsBackEarlyInAnItem() {
        XCTAssertEqual(queue(at: 2).previousIndex(elapsed: 1), 1)
    }

    func testPreviousIndexRestartsAfterTheThreshold() {
        XCTAssertEqual(queue(at: 2).previousIndex(elapsed: 5), 2)
    }

    func testPreviousIndexStaysAtTheFirstItem() {
        XCTAssertEqual(queue(at: 0).previousIndex(elapsed: 1), 0)
    }

    func testShouldPreloadNeedsAKnownDuration() {
        XCTAssertFalse(PlaybackQueue.shouldPreload(elapsed: 0, duration: 0))
    }

    func testShouldPreloadAtTheLeadTime() {
        XCTAssertTrue(PlaybackQueue.shouldPreload(elapsed: 70, duration: 100))
        XCTAssertFalse(PlaybackQueue.shouldPreload(elapsed: 69, duration: 100))
    }

    func testStartIndexIsClamped() {
        XCTAssertEqual(queue(at: 5).currentIndex, 2)
        XCTAssertEqual(queue(at: -1).currentIndex, 0)
    }

    func testAppendedItemsExtendTheQueueAndAddANextItemAtTheEnd() {
        var queue = queue(at: 2)
        XCTAssertNil(queue.nextIndex)

        queue.append([QueueItem(id: "3", title: "Item 3", artist: nil, artworkURL: nil, duration: nil)])

        XCTAssertEqual(queue.items.count, 4)
        XCTAssertEqual(queue.nextIndex, 3)
        XCTAssertEqual(queue.currentIndex, 2)
    }
}

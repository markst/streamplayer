import Combine
import MediaPlayer
import XCTest
@testable import StreamPlayer

private final class RecordingTarget: NowPlayingInfoTarget {
    var nowPlayingInfo: [String: Any]?
    var playbackState: MPNowPlayingPlaybackState = .unknown
}

private final class StubArtworkResolver: ArtworkResolving {
    private(set) var requests: [URL] = []
    private var subjects: [URL: PassthroughSubject<PlatformImage?, Never>] = [:]

    func subject(for url: URL) -> PassthroughSubject<PlatformImage?, Never> {
        if let subject = subjects[url] { return subject }
        let subject = PassthroughSubject<PlatformImage?, Never>()
        subjects[url] = subject
        return subject
    }

    func image(for url: URL) -> AnyPublisher<PlatformImage?, Never> {
        requests.append(url)
        return subject(for: url).eraseToAnyPublisher()
    }
}

final class NowPlayingInfoCenterTests: XCTestCase {
    private let urlA = URL(string: "https://example.com/a.png")!
    private let urlB = URL(string: "https://example.com/b.png")!

    private var player: FakeStreamPlayer!
    private var info: CurrentValueSubject<NowPlayingInfo?, Never>!
    private var resolver: StubArtworkResolver!
    private var target: RecordingTarget!
    private var center: NowPlayingInfoCenter!

    override func setUp() {
        super.setUp()
        player = FakeStreamPlayer()
        info = CurrentValueSubject(nil)
        resolver = StubArtworkResolver()
        target = RecordingTarget()
        center = NowPlayingInfoCenter(
            streamPlayer: player,
            nowPlayingInfo: info.eraseToAnyPublisher(),
            artworkResolver: resolver,
            target: target,
            progressThrottle: .milliseconds(1)
        )
    }

    private var hasArtwork: Bool { target.nowPlayingInfo?[MPMediaItemPropertyArtwork] != nil }

    func testTextIsPublishedBeforeTheArtworkArrives() {
        info.send(NowPlayingInfo(title: "Show", artist: "Station", artworkURL: urlA))
        settle()
        XCTAssertEqual(target.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String, "Show")
        XCTAssertFalse(hasArtwork)

        resolver.subject(for: urlA).send(testImage())
        settle()
        XCTAssertTrue(hasArtwork)
    }

    func testRefreshWithTheSameURLNeitherRefetchesNorDropsTheArtwork() {
        info.send(NowPlayingInfo(title: "One", artworkURL: urlA))
        settle()
        resolver.subject(for: urlA).send(testImage())
        settle()

        info.send(NowPlayingInfo(title: "Two", artworkURL: urlA))
        settle()

        XCTAssertEqual(resolver.requests, [urlA])
        XCTAssertEqual(target.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String, "Two")
        XCTAssertTrue(hasArtwork)
    }

    func testALateImageForAReplacedURLIsIgnored() {
        info.send(NowPlayingInfo(title: "One", artworkURL: urlA))
        settle()
        info.send(NowPlayingInfo(title: "Two", artworkURL: urlB))
        settle()

        resolver.subject(for: urlA).send(testImage())
        settle()

        XCTAssertEqual(resolver.requests, [urlA, urlB])
        XCTAssertFalse(hasArtwork)
    }

    func testAnExplicitImageSkipsTheResolver() {
        info.send(NowPlayingInfo(title: "Show", artwork: testImage(), artworkURL: urlA))
        settle()

        XCTAssertTrue(resolver.requests.isEmpty)
        XCTAssertTrue(hasArtwork)
    }

    func testAFailedPlayerClearsNowPlaying() {
        info.send(NowPlayingInfo(title: "Show"))
        settle()
        XCTAssertNotNil(target.nowPlayingInfo)

        player.stateSubject.send(.failed)
        settle()

        XCTAssertNil(target.nowPlayingInfo)
        XCTAssertEqual(target.playbackState, .stopped)
    }

    func testLiveItemsPublishNoDuration() {
        player.progressSubject.send(PlaybackProgress(elapsed: 5, duration: 86_400))
        info.send(NowPlayingInfo(title: "Radio", isLive: true))
        settle()

        XCTAssertEqual(target.nowPlayingInfo?[MPNowPlayingInfoPropertyIsLiveStream] as? Bool, true)
        XCTAssertNil(target.nowPlayingInfo?[MPMediaItemPropertyPlaybackDuration])
    }
}

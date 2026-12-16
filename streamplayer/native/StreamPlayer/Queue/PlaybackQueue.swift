import Combine
import Foundation

/// One entry in a playback queue. `id` is app-defined and handed back to the resolver (e.g. a track permalink).
@objc public final class QueueItem: NSObject {
    @objc public let id: String
    @objc public let title: String
    @objc public let artist: String?
    @objc public let artworkURL: URL?
    /// Seconds, if known before the item is resolved.
    @objc public let duration: NSNumber?

    @objc public init(id: String, title: String, artist: String?, artworkURL: URL?, duration: NSNumber?) {
        self.id = id
        self.title = title
        self.artist = artist
        self.artworkURL = artworkURL
        self.duration = duration
    }
}

/// A playable URL for a queue item; non-nil fields override the item's own Now Playing text and artwork.
@objc public final class ResolvedQueueItem: NSObject {
    @objc public let url: URL
    @objc public let title: String?
    @objc public let artist: String?
    @objc public let artworkURL: URL?

    @objc public init(url: URL, title: String?, artist: String?, artworkURL: URL?) {
        self.url = url
        self.title = title
        self.artist = artist
        self.artworkURL = artworkURL
    }
}

/// Called on the main thread when an item is about to play (or be preloaded). Call `completion` exactly once,
/// from any thread, with a result or an error. The ObjC/Kotlin form; Swift callers pass a `QueueItemPublisher`.
public typealias QueueItemResolver = (_ item: QueueItem, _ completion: @escaping (ResolvedQueueItem?, Error?) -> Void) -> Void

/// Called on the main thread when an item is about to play (or be preloaded). The player subscribes and cancels the
/// subscription if the queue moves on first; it may complete on any thread.
public typealias QueueItemPublisher = (_ item: QueueItem) -> AnyPublisher<ResolvedQueueItem, Error>

public struct QueueState: Equatable {
    public let items: [QueueItem]
    public let currentIndex: Int
    public let hasNext: Bool
}

/// The current item could not be resolved or failed to play. The queue is kept, so the app can retry or move on.
public struct QueueItemFailure {
    public let index: Int
    public let item: QueueItem
    public let error: Error
}

/// Resolver completed with neither a result nor an error.
struct QueueItemUnresolved: LocalizedError {
    var errorDescription: String? { "The item could not be resolved" }
}

/// Index arithmetic for the queue; kept free of AVFoundation so it can be unit-tested.
struct PlaybackQueue {
    static let preloadLeadTime: TimeInterval = 30
    static let restartThreshold: TimeInterval = 3

    private(set) var items: [QueueItem]
    var currentIndex: Int
    var repeats: Bool

    /// `startIndex` is clamped into the list; `items` must not be empty.
    init(items: [QueueItem], startIndex: Int, repeats: Bool) {
        precondition(!items.isEmpty, "PlaybackQueue needs at least one item")
        self.items = items
        self.currentIndex = min(max(startIndex, 0), items.count - 1)
        self.repeats = repeats
    }

    /// Adds items after the last one.
    mutating func append(_ newItems: [QueueItem]) {
        items.append(contentsOf: newItems)
    }

    /// The following index; wraps to 0 when repeating; nil at the end otherwise.
    var nextIndex: Int? {
        if currentIndex + 1 < items.count { return currentIndex + 1 }
        return repeats ? 0 : nil
    }

    /// `previousItem()` restarts the current item if more than `restartThreshold` seconds in or at index 0, else steps back one.
    func previousIndex(elapsed: TimeInterval) -> Int {
        if currentIndex == 0 || elapsed > Self.restartThreshold { return currentIndex }
        return currentIndex - 1
    }

    /// Preload the next item once at most `preloadLeadTime` seconds remain of a known duration.
    static func shouldPreload(elapsed: TimeInterval, duration: TimeInterval) -> Bool {
        duration > 0 && duration - elapsed <= preloadLeadTime
    }
}

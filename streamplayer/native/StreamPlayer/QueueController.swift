import AVFoundation
import Combine
import Foundation

/// Plays a list of lazily resolved items on an AVQueuePlayer: resolves each item when it's reached, preloads the next,
/// advances, and reports failures without dropping the list. Use from the main thread.
final class QueueController {
    /// The queue and position; nil when no queue is playing.
    @Published private(set) var state: QueueState?
    /// Now Playing for the item being loaded or played; nil once the queue finishes.
    let nowPlaying = PassthroughSubject<NowPlayingInfo?, Never>()
    let failures = PassthroughSubject<QueueItemFailure, Never>()
    /// The last item played to its end with `repeats` off.
    let finished = PassthroughSubject<Void, Never>()
    var repeats = false {
        didSet {
            queue?.repeats = repeats
            publishState()
        }
    }
    var isActive: Bool { queue != nil }

    private let player: AVQueuePlayer
    private let makeItem: (URL, NowPlayingInfo) -> CustomAVPlayerItem
    private var queue: PlaybackQueue?
    private var resolve: QueueItemPublisher?
    /// The current item's resolution; replaced or cancelled whenever the queue moves or ends.
    private var loadRequest: AnyCancellable?
    /// The next item's resolution while preloading.
    private var preloadRequest: AnyCancellable?
    /// Which queue index each AVPlayerItem we created plays.
    private var indices: [ObjectIdentifier: Int] = [:]
    private var preloadRequested = false
    private var preloadedItem: CustomAVPlayerItem?
    private var cancellables = Set<AnyCancellable>()

    init(player: AVQueuePlayer,
         progress: AnyPublisher<Progress, Never>,
         errors: AnyPublisher<Error, Never>,
         makeItem: @escaping (_ url: URL, _ info: NowPlayingInfo) -> CustomAVPlayerItem) {
        self.player = player
        self.makeItem = makeItem

        progress
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.preloadIfNeeded($0) }
            .store(in: &cancellables)

        player.publisher(for: \.currentItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.handleCurrentItem($0) }
            .store(in: &cancellables)

        NotificationCenter.default
            .publisher(for: AVPlayerItem.didPlayToEndTimeNotification)
            .compactMap { $0.object as? AVPlayerItem }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.handleItemEnded($0) }
            .store(in: &cancellables)

        errors
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.handleError($0) }
            .store(in: &cancellables)
    }

    // MARK: - Commands

    func play(_ items: [QueueItem], startAt index: Int, resolve: @escaping QueueItemPublisher) {
        guard !items.isEmpty else {
            clear()
            player.removeAllItems()
            return
        }
        let queue = PlaybackQueue(items: items, startIndex: index, repeats: repeats)
        self.queue = queue
        self.resolve = resolve
        load(at: queue.currentIndex, position: nil)
    }

    func next() {
        guard let next = queue?.nextIndex else { return }
        load(at: next, position: nil)
    }

    func previous() {
        guard let queue else { return }
        let elapsed = player.currentTime().seconds
        let target = queue.previousIndex(elapsed: elapsed.isNaN ? 0 : elapsed)
        if target == queue.currentIndex, player.currentItem != nil {
            player.seek(to: .zero)
        } else {
            load(at: target, position: nil)
        }
    }

    func jump(to index: Int) {
        guard let queue, queue.items.indices.contains(index) else { return }
        load(at: index, position: nil)
    }

    func retry(at position: TimeInterval?) {
        guard let queue else { return }
        load(at: queue.currentIndex, position: position)
    }

    /// Doesn't touch the player; the controller's `stop()`/`play(url:)` already replace the item.
    func clear() {
        queue = nil
        resolve = nil
        loadRequest = nil
        preloadRequest = nil
        indices = [:]
        preloadRequested = false
        preloadedItem = nil
        publishState()
    }

    private func finish() {
        clear()
        nowPlaying.send(nil)
        finished.send()
    }

    // MARK: - Loading

    private func load(at index: Int, position: TimeInterval?) {
        guard var queue, let resolve, queue.items.indices.contains(index) else { return }
        queue.currentIndex = index
        self.queue = queue
        preloadRequest = nil
        preloadRequested = false
        preloadedItem = nil
        indices = [:]
        player.removeAllItems()

        let item = queue.items[index]
        nowPlaying.send(nowPlayingInfo(for: item, resolved: nil))
        publishState()

        loadRequest = resolve(item)
            .first()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] completion in
                if case .failure(let error) = completion {
                    self?.failures.send(QueueItemFailure(index: index, item: item, error: error))
                }
            } receiveValue: { [weak self] resolved in
                guard let self else { return }
                let avItem = makePlayerItem(for: item, resolved: resolved)
                indices[ObjectIdentifier(avItem)] = index
                player.replaceCurrentItem(with: avItem)
                if let position {
                    player.seek(
                        to: CMTime(seconds: position, preferredTimescale: CMTimeScale(NSEC_PER_SEC)),
                        toleranceBefore: .zero,
                        toleranceAfter: .zero
                    )
                }
                player.play()
                nowPlaying.send(avItem.info)
            }
    }

    private func makePlayerItem(for item: QueueItem, resolved: ResolvedQueueItem) -> CustomAVPlayerItem {
        makeItem(resolved.url, nowPlayingInfo(for: item, resolved: resolved))
    }

    private func nowPlayingInfo(for item: QueueItem, resolved: ResolvedQueueItem?) -> NowPlayingInfo {
        let title = resolved?.title ?? item.title
        let artist = resolved?.artist ?? item.artist
        let duration = item.duration?.doubleValue
        let info: NowPlayingInfo
        if let artworkURL = resolved?.artworkURL ?? item.artworkURL {
            info = NowPlayingInfo(title: title, artist: artist, artworkURL: artworkURL, duration: duration)
        } else {
            info = NowPlayingInfo(title: title, artist: artist, duration: duration)
        }
        info.isLive = false
        return info
    }

    private func publishState() {
        state = queue.map { QueueState(items: $0.items, currentIndex: $0.currentIndex, hasNext: $0.nextIndex != nil) }
    }

    // MARK: - Player events

    private func preloadIfNeeded(_ progress: Progress) {
        guard let queue, let resolve, !preloadRequested, let next = queue.nextIndex,
              let current = player.currentItem, indices[ObjectIdentifier(current)] == queue.currentIndex,
              PlaybackQueue.shouldPreload(elapsed: progress.progress, duration: progress.duration)
        else { return }

        preloadRequested = true
        let item = queue.items[next]
        preloadRequest = resolve(item)
            .first()
            .receive(on: DispatchQueue.main)
            // A failure is ignored: the item is resolved again at hand-off, and reported then.
            .sink { _ in } receiveValue: { [weak self] resolved in
                guard let self, player.currentItem === current else { return }
                let avItem = makePlayerItem(for: item, resolved: resolved)
                guard player.canInsert(avItem, after: current) else { return }
                indices[ObjectIdentifier(avItem)] = next
                preloadedItem = avItem
                player.insert(avItem, after: current)
            }
    }

    private func handleCurrentItem(_ item: AVPlayerItem?) {
        guard var queue, let item, let preloaded = preloadedItem, item === preloaded,
              let index = indices[ObjectIdentifier(item)] else { return }
        queue.currentIndex = index
        self.queue = queue
        preloadRequest = nil
        preloadRequested = false
        preloadedItem = nil
        indices = [ObjectIdentifier(item): index]
        nowPlaying.send(preloaded.info)
        publishState()
    }

    private func handleItemEnded(_ ended: AVPlayerItem) {
        guard let queue, indices[ObjectIdentifier(ended)] != nil else { return }
        // Already advanced to the preloaded item.
        if let current = player.currentItem, current !== ended { return }
        // AVQueuePlayer is about to advance.
        if let preloadedItem, player.items().contains(where: { $0 === preloadedItem }) { return }
        if let next = queue.nextIndex {
            load(at: next, position: nil)
        } else {
            finish()
        }
    }

    private func handleError(_ error: Error) {
        guard let queue, let current = player.currentItem, let index = indices[ObjectIdentifier(current)] else { return }
        failures.send(QueueItemFailure(index: index, item: queue.items[index], error: error))
    }
}

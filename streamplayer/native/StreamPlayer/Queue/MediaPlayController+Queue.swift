import Combine
import Foundation

/// Playback queue. Every member forwards to `queueController`; call them on the main thread.
extension MediaPlayController {
    /// Swift API: `resolve` returns a publisher for the item's stream. It's subscribed when the item is about to play or be
    /// preloaded, and cancelled if the queue moves on first.
    public func playQueue(_ items: [QueueItem], startAt index: Int, resolve: @escaping QueueItemPublisher) {
        audioSession.activate()
        queueController.play(items, startAt: index, resolve: resolve)
    }

    /// ObjC/Kotlin API: adapts the completion-based resolver to a publisher and calls the overload above.
    @objc(playQueueItems:startIndex:resolver:)
    public func playQueue(_ items: [QueueItem], startAt index: Int, resolver: @escaping QueueItemResolver) {
        // `Deferred` keeps the resolver from running until the player subscribes; a completion that arrives after
        // cancellation goes to a dead `Future` and is dropped.
        playQueue(items, startAt: index, resolve: { item in
            Deferred {
                Future { promise in
                    resolver(item) { resolved, error in
                        promise(resolved.map { .success($0) } ?? .failure(error ?? QueueItemUnresolved()))
                    }
                }
            }
            .eraseToAnyPublisher()
        })
    }

    /// Appends items to the playing queue without interrupting the current item. Does nothing when no queue is playing.
    @objc(addQueueItems:)
    public func addToQueue(_ items: [QueueItem]) {
        queueController.append(items)
    }

    /// The ObjC names differ from the Swift ones: Kotlin imports this extension's members as extension functions, and the
    /// `PlatformMediaPlayer` actuals of the same name would shadow them and recurse.
    @objc(nextQueueItem)
    public func nextItem() {
        queueController.next()
    }

    @objc(previousQueueItem)
    public func previousItem() {
        queueController.previous()
    }

    @objc(jumpToQueueIndex:)
    public func jumpToItem(at index: Int) {
        queueController.jump(to: index)
    }

    /// Resolves the current item again (e.g. after its signed URL expired) and resumes at `position` seconds.
    @objc public func retryCurrentItem(at position: NSNumber?) {
        queueController.retry(at: position?.doubleValue)
    }

    /// Loop back to the first item after the last. Off by default: the queue stops at the end.
    @objc public var repeatsQueue: Bool {
        get { queueController.repeats }
        set { queueController.repeats = newValue }
    }

    public var queue: AnyPublisher<QueueState?, Never> {
        queueController.$state.removeDuplicates().eraseToAnyPublisher()
    }

    public var queueItemFailure: AnyPublisher<QueueItemFailure, Never> {
        queueController.failures.eraseToAnyPublisher()
    }

    /// The last item played to its end and `repeatsQueue` is off.
    public var queueDidFinish: AnyPublisher<Void, Never> {
        queueController.finished.eraseToAnyPublisher()
    }

    /// Kotlin/ObjC: `items` empty and `currentIndex` -1 when no queue is playing.
    @discardableResult
    @objc public func subscribeQueue(callback: @escaping (_ items: [QueueItem], _ currentIndex: Int) -> Void) -> PlayerSubscription {
        keep(queue.sink { state in callback(state?.items ?? [], state?.currentIndex ?? -1) })
    }

    // MARK: - Internal wiring

    func bindQueue() {
        queueController.nowPlaying.assign(to: &$nowPlayingInfo)
        queueController.finished
            .sink { [weak self] in self?.audioSession.deactivate() }
            .store(in: &bindings)
        // `$state` publishes before the property changes, so use the value it hands over.
        queueController.$state
            .sink { [weak self] state in self?.updateTrackCommands(for: state) }
            .store(in: &bindings)
    }

    func updateTrackCommands() {
        updateTrackCommands(for: queueController.state)
    }

    /// App-set handlers win over the queue's own.
    private func updateTrackCommands(for state: QueueState?) {
        remoteCommandCenter?.setTrackHandlers(
            next: onNextTrack ?? (state?.hasNext == true ? { [weak self] in self?.nextItem() } : nil),
            previous: onPreviousTrack ?? (state != nil ? { [weak self] in self?.previousItem() } : nil)
        )
    }
}

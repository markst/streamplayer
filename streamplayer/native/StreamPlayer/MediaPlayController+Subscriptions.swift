import Combine
import Foundation

/// Cancels one `subscribe…` callback. The controller keeps the subscription alive until this is called or
/// `cancelSubscriptions()` runs.
@objc public final class PlayerSubscription: NSObject {
    private let onCancel: () -> Void

    init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    @objc public func cancel() {
        onCancel()
    }
}

/// Callback API for Kotlin/Objective-C callers, which cannot consume the Combine publishers directly.
extension MediaPlayController {
    @discardableResult
    @objc public func subscribeProgress(callback: @escaping (_ progress: TimeInterval, _ duration: TimeInterval) -> Void) -> PlayerSubscription {
        keep(playProgress
            .map { ($0.elapsed, $0.duration) }
            .sink(receiveValue: callback))
    }

    @discardableResult
    @objc public func subscribeState(callback: @escaping (StreamPlayerState) -> Void) -> PlayerSubscription {
        keep(state.sink(receiveValue: callback))
    }

    @discardableResult
    @objc public func subscribeMetadata(callback: @escaping (_ title: String?, _ artist: String?) -> Void) -> PlayerSubscription {
        keep(timedMetadata
            .map { ($0.title, $0.artist) }
            .sink(receiveValue: callback))
    }

    @objc public func cancelSubscriptions() {
        cancellables.removeAll()
    }

    /// Keeps `cancellable` alive and returns the handle that cancels it.
    func keep(_ cancellable: AnyCancellable) -> PlayerSubscription {
        cancellables.insert(cancellable)
        return PlayerSubscription { [weak self] in
            cancellable.cancel()
            self?.cancellables.remove(cancellable)
        }
    }
}

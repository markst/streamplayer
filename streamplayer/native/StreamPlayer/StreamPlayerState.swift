import AVFoundation

@objc public enum StreamPlayerState: Int {
    case stopped
    case playing
    case paused
    case buffering
    case failed
}

extension StreamPlayerState {
    /// No item: stopped. Failed item: failed. Otherwise follows AVPlayer's time control status.
    static func from(timeControlStatus: AVPlayer.TimeControlStatus, itemStatus: AVPlayerItem.Status?) -> StreamPlayerState {
        guard let itemStatus else { return .stopped }
        if itemStatus == .failed { return .failed }
        switch timeControlStatus {
        case .paused:
            return .paused
        case .waitingToPlayAtSpecifiedRate:
            return .buffering
        case .playing:
            return .playing
        @unknown default:
            return .paused
        }
    }
}

import Foundation
import AVFoundation

class CustomAVPlayerItem: AVPlayerItem {
    let info: NowPlayingInfo?

    init(url: URL, info: NowPlayingInfo?, userAgent: String? = nil, preferredForwardBufferDuration: TimeInterval = 0) {
        self.info = info
        // "AVURLAssetHTTPHeaderFieldsKey" is the long-standing (if undocumented) way to set request
        // headers such as User-Agent; some radio servers reject requests without one.
        let options: [String: Any]? = userAgent.flatMap { $0.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": $0]] }
        super.init(asset: AVURLAsset(url: url, options: options), automaticallyLoadedAssetKeys: nil)
        self.canUseNetworkResourcesForLiveStreamingWhilePaused = false
        if preferredForwardBufferDuration > 0 {
            self.preferredForwardBufferDuration = preferredForwardBufferDuration
        }
    }
}

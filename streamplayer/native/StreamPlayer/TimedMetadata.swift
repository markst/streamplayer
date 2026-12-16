import AVFoundation

/// Live in-stream metadata (HLS ID3 `TIT2` title / `TPE1` artist).
/// Both fields nil means metadata was cleared (new item or stopped).
public struct TimedMetadata: Equatable {
    public let title: String?
    public let artist: String?

    static let empty = TimedMetadata(title: nil, artist: nil)

    init(title: String?, artist: String?) {
        self.title = title
        self.artist = artist
    }

    /// Returns nil when the payload carries neither a title nor an artist.
    init?(items: [AVMetadataItem]) {
        let title = items.first {
            $0.commonKey == .commonKeyTitle || $0.identifier == .id3MetadataTitleDescription
        }?.stringValue
        let artist = items.first {
            $0.commonKey == .commonKeyArtist || $0.identifier == .id3MetadataLeadPerformer
        }?.stringValue
        guard title != nil || artist != nil else { return nil }
        self.init(title: title, artist: artist)
    }
}

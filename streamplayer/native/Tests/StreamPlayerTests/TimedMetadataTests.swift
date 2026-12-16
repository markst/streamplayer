import AVFoundation
import XCTest
@testable import StreamPlayer

final class TimedMetadataTests: XCTestCase {
    private func item(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value as NSString
        return item
    }

    func testTitleAndArtistComeFromID3Frames() {
        let metadata = TimedMetadata(items: [
            item(.id3MetadataTitleDescription, "Song"),
            item(.id3MetadataLeadPerformer, "Artist")
        ])
        XCTAssertEqual(metadata, TimedMetadata(title: "Song", artist: "Artist"))
    }

    func testArtistAloneLeavesTheTitleNil() {
        let metadata = TimedMetadata(items: [item(.id3MetadataLeadPerformer, "Artist")])
        XCTAssertEqual(metadata, TimedMetadata(title: nil, artist: "Artist"))
    }

    func testUnrelatedItemsProduceNoMetadata() {
        XCTAssertNil(TimedMetadata(items: [item(.id3MetadataAlbumTitle, "Album")]))
    }
}

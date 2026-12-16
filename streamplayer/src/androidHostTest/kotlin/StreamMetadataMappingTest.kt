package dev.markturnip.streamplayer

import androidx.media3.common.Metadata
import androidx.media3.extractor.metadata.id3.TextInformationFrame
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class StreamMetadataMappingTest {
    private fun frame(id: String, value: String) = TextInformationFrame(id, null, listOf(value))

    @Test
    fun titleAndArtistComeFromTheID3Frames() {
        val metadata = Metadata(frame("TIT2", "Song"), frame("TPE1", "Artist"))

        assertEquals(StreamMetadata("Song", "Artist"), metadata.toStreamMetadata())
    }

    @Test
    fun anArtistAloneLeavesTheTitleNull() {
        val metadata = Metadata(frame("TPE1", "Artist"))

        assertEquals(StreamMetadata(null, "Artist"), metadata.toStreamMetadata())
    }

    @Test
    fun unrelatedFramesProduceNoMetadata() {
        assertNull(Metadata(frame("TALB", "Album")).toStreamMetadata())
        assertNull(Metadata().toStreamMetadata())
    }
}

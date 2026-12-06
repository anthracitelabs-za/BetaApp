package dev.scanner.qrscanner

import android.content.ClipDescription
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], manifest = Config.NONE)
class AndroidClipboardTest {
    @Test
    fun networkNameClipContainsOnlySsidAndRequestsPreviewRedaction() {
        val clip = wifiNameClip("Fixture Network")

        assertEquals(1, clip.itemCount)
        assertEquals("Fixture Network", clip.getItemAt(0).text.toString())
        assertEquals("Network name", clip.description.label.toString())
        assertTrue(clip.description.extras!!.getBoolean(ClipDescription.EXTRA_IS_SENSITIVE))
    }
}

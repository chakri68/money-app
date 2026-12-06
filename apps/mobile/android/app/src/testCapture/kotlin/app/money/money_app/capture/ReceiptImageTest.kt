package app.money.money_app.capture

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
import java.io.ByteArrayOutputStream
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/**
 * Receipt photos (T19): sizes, orientation, and stripping the metadata of a
 * synthetic JPEG that carries an EXIF GPS location. No real photo anywhere.
 */
class ReceiptImageTest {

    private val gpsMark = "GPS-SYNTHETIC-12.9716N-77.5946E"
    private val comment = "SYNTHETIC-COMMENT"
    private val scanData = byteArrayOf(0x12, 0x34, 0x56, 0x78, 0x9a.toByte(), 0xbc.toByte())

    private fun ByteArrayOutputStream.u16(v: Int, little: Boolean = false) {
        if (little) {
            write(v and 0xff); write((v shr 8) and 0xff)
        } else {
            write((v shr 8) and 0xff); write(v and 0xff)
        }
    }

    private fun ByteArrayOutputStream.u32(v: Int, little: Boolean = false) {
        if (little) {
            u16(v and 0xffff, true); u16((v ushr 16) and 0xffff, true)
        } else {
            u16((v ushr 16) and 0xffff); u16(v and 0xffff)
        }
    }

    private fun segment(out: ByteArrayOutputStream, marker: Int, body: ByteArray) {
        out.write(0xff); out.write(marker)
        out.u16(body.size + 2)
        out.write(body)
    }

    /** EXIF (TIFF) with IFD0 orientation [orientation] and a GPS IFD holding [gpsMark]. */
    private fun exif(orientation: Int, little: Boolean): ByteArray {
        val t = ByteArrayOutputStream()
        t.write(("Exif\u0000\u0000").toByteArray(Charsets.ISO_8859_1))
        t.write((if (little) "II" else "MM").toByteArray(Charsets.ISO_8859_1))
        t.u16(42, little)
        t.u32(8, little)
        // IFD0 at 8: two entries (orientation, GPS IFD pointer), next 0.
        t.u16(2, little)
        t.u16(0x0112, little); t.u16(3, little); t.u32(1, little); t.u16(orientation, little); t.u16(0, little)
        val gpsAt = 8 + 2 + 2 * 12 + 4
        t.u16(0x8825, little); t.u16(4, little); t.u32(1, little); t.u32(gpsAt, little)
        t.u32(0, little)
        // GPS IFD: one ASCII entry pointing at the mark.
        val mark = (gpsMark + "\u0000").toByteArray(Charsets.ISO_8859_1)
        t.u16(1, little)
        t.u16(0x0002, little); t.u16(2, little); t.u32(mark.size, little); t.u32(gpsAt + 2 + 12 + 4, little)
        t.u32(0, little)
        t.write(mark)
        return t.toByteArray()
    }

    /** A synthetic JPEG: JFIF, EXIF with GPS, XMP, a comment, a table, a frame, a scan. */
    private fun jpeg(orientation: Int = 6, little: Boolean = false): ByteArray {
        val out = ByteArrayOutputStream()
        out.write(0xff); out.write(0xd8)
        segment(out, 0xe0, "JFIF\u0000\u0001\u0001\u0000\u0000\u0001\u0000\u0001\u0000\u0000".toByteArray(Charsets.ISO_8859_1))
        segment(out, 0xe1, exif(orientation, little))
        segment(out, 0xe1, "http://ns.adobe.com/xap/1.0/\u0000<x:xmpmeta>$gpsMark</x:xmpmeta>".toByteArray(Charsets.ISO_8859_1))
        segment(out, 0xfe, comment.toByteArray(Charsets.ISO_8859_1))
        // A colour profile (APP2 ICC_PROFILE) and another APP2 (e.g. FlashPix) that hides a mark.
        segment(out, 0xe2, "ICC_PROFILE\u0000\u0001\u0001SYNTHETIC-ICC".toByteArray(Charsets.ISO_8859_1))
        segment(out, 0xe2, "FPXR\u0000$gpsMark".toByteArray(Charsets.ISO_8859_1))
        segment(out, 0xdb, ByteArray(65) { (it % 7).toByte() })
        segment(out, 0xc0, byteArrayOf(8, 0, 1, 0, 1, 1, 1, 0x11, 0))
        segment(out, 0xda, byteArrayOf(1, 1, 0, 0, 0x3f, 0))
        out.write(scanData)
        out.write(0xff); out.write(0xd9)
        return out.toByteArray()
    }

    private fun ByteArray.has(text: String): Boolean = String(this, Charsets.ISO_8859_1).contains(text)

    @Test
    fun theGpsLocationAndEveryOtherMetadataSegmentAreStripped() {
        val input = jpeg()
        assertTrue(input.has(gpsMark))
        assertTrue(input.has("Exif"))
        val out = ReceiptImage.stripMetadata(input)
        assertFalse(out.has(gpsMark))
        assertFalse(out.has("Exif"))
        assertFalse(out.has("xmpmeta"))
        assertFalse(out.has(comment))
        assertTrue("JFIF stays", out.has("JFIF"))
        assertTrue("the ICC colour profile stays", out.has("ICC_PROFILE\u0000\u0001\u0001SYNTHETIC-ICC"))
        assertFalse("any other APP2 goes", out.has("FPXR"))
        assertEquals(1, ReceiptImage.exifOrientation(out))
        // Starts as a JPEG, ends with the scan as it was.
        assertEquals(0xff, out[0].toInt() and 0xff)
        assertEquals(0xd8, out[1].toInt() and 0xff)
        assertArrayEquals(input.copyOfRange(input.size - scanData.size - 2, input.size), out.copyOfRange(out.size - scanData.size - 2, out.size))
        // Stripping again changes nothing.
        assertArrayEquals(out, ReceiptImage.stripMetadata(out))
    }

    @Test
    fun orientationIsReadBigAndLittleEndian() {
        assertEquals(6, ReceiptImage.exifOrientation(jpeg(6)))
        assertEquals(8, ReceiptImage.exifOrientation(jpeg(8, little = true)))
        assertEquals(3, ReceiptImage.exifOrientation(jpeg(3, little = true)))
        assertEquals(1, ReceiptImage.exifOrientation(jpeg(42)))
        assertEquals(1, ReceiptImage.exifOrientation(byteArrayOf(1, 2, 3)))
        assertEquals(1, ReceiptImage.exifOrientation(jpeg().copyOf(30)))
    }

    @Test
    fun orientationDrawsUpright() {
        assertEquals(0 to false, ReceiptImage.orientation(1))
        assertEquals(0 to true, ReceiptImage.orientation(2))
        assertEquals(180 to false, ReceiptImage.orientation(3))
        assertEquals(180 to true, ReceiptImage.orientation(4))
        assertEquals(90 to true, ReceiptImage.orientation(5))
        assertEquals(90 to false, ReceiptImage.orientation(6))
        assertEquals(270 to true, ReceiptImage.orientation(7))
        assertEquals(270 to false, ReceiptImage.orientation(8))
        assertEquals(0 to false, ReceiptImage.orientation(0))
    }

    @Test
    fun aMalformedJpegIsRefusedAndAnythingElseKept() {
        val cut = jpeg().copyOf(40)
        try {
            ReceiptImage.stripMetadata(cut)
            throw AssertionError("expected a refusal")
        } catch (e: IllegalArgumentException) {
            assertEquals("malformed jpeg", e.message)
        }
        val png = byteArrayOf(0x89.toByte(), 'P'.code.toByte(), 'N'.code.toByte(), 'G'.code.toByte())
        assertArrayEquals(png, ReceiptImage.stripMetadata(png))
    }

    @Test
    fun photosAreDownscaledToTheLongSideNeverUp() {
        assertEquals(2048 to 1536, ReceiptImage.fit(4000, 3000))
        assertEquals(1536 to 2048, ReceiptImage.fit(3000, 4000))
        assertEquals(1000 to 800, ReceiptImage.fit(1000, 800))
        assertEquals(2048 to 2048, ReceiptImage.fit(2048, 2048))
        assertEquals(2048 to 1, ReceiptImage.fit(9000, 1))
        // The decoder's sample leaves at least the target size.
        assertEquals(1, ReceiptImage.sampleSize(4000, 3000))
        assertEquals(4, ReceiptImage.sampleSize(9000, 3000))
        assertEquals(1, ReceiptImage.sampleSize(800, 600))
        for (w in listOf(2049, 4095, 4096, 8192, 12000)) {
            val s = ReceiptImage.sampleSize(w, 100)
            assertTrue(w / s >= ReceiptImage.MAX_SIDE)
            assertTrue(w / (s * 2) < ReceiptImage.MAX_SIDE)
        }
    }

    @Test
    fun pdfPagesAreDrawnWithinTheBitmapCap() {
        // A4 at the asked width.
        assertEquals(1000 to 1415, ReceiptImage.pageSize(595, 842, 1000))
        // Never wider than the cap.
        assertEquals(2048 to 2898, ReceiptImage.pageSize(595, 842, 5000))
        // A very tall page (a long till slip) is drawn narrower, at most 4096 tall.
        val (w, h) = ReceiptImage.pageSize(200, 20000, 2048)
        assertEquals(ReceiptImage.MAX_PAGE_HEIGHT, h)
        assertEquals(40, w)
        // Odd sizes never give an empty bitmap.
        assertEquals(64 to 64, ReceiptImage.pageSize(0, 0, 1))
    }

    @Test
    fun aSharedCopyIsKeptTenMinutesEverywhere() {
        val t = 1_000_000_000L
        assertFalse("a copy shared a moment ago survives a restart", ReceiptImage.shareExpired(t, t + 5_000))
        assertFalse(ReceiptImage.shareExpired(t, t + ReceiptImage.SHARE_KEEP_MS - 1))
        assertTrue(ReceiptImage.shareExpired(t, t + ReceiptImage.SHARE_KEEP_MS))
        assertFalse("a clock set back keeps it", ReceiptImage.shareExpired(t, t - 60_000))
    }

    @Test
    fun pdfsAreKnownByTheirHeader() {
        assertTrue(ReceiptImage.isPdf("%PDF-1.7\n".toByteArray()))
        assertFalse(ReceiptImage.isPdf("%PDF".toByteArray()))
        assertFalse(ReceiptImage.isPdf(jpeg()))
        assertEquals(20 * 1024 * 1024, ReceiptImage.MAX_PDF_BYTES)
    }

    private val android = "http://schemas.android.com/apk/res/android"

    @Test
    fun theFileProviderIsPrivateAndServesOnlyTheReceiptCacheFolders() {
        val doc = DocumentBuilderFactory.newInstance().apply { isNamespaceAware = true }
            .newDocumentBuilder().parse(File("src/capture/AndroidManifest.xml")).documentElement
        val providers = doc.getElementsByTagName("provider")
        val p = (0 until providers.length).map { providers.item(it) as Element }
            .single { it.getAttributeNS(android, "name") == "androidx.core.content.FileProvider" }
        assertEquals("false", p.getAttributeNS(android, "exported"))
        assertEquals("true", p.getAttributeNS(android, "grantUriPermissions"))
        assertEquals("\${applicationId}.receipts", p.getAttributeNS(android, "authorities"))
        val paths = DocumentBuilderFactory.newInstance().newDocumentBuilder()
            .parse(File("src/capture/res/xml/receipt_paths.xml")).documentElement
        val kinds = (0 until paths.childNodes.length).mapNotNull { paths.childNodes.item(it) as? Element }
        assertEquals(listOf("cache-path", "cache-path"), kinds.map { it.tagName })
        assertEquals(setOf("receipts/in/", "receipts/share/"), kinds.map { it.getAttribute("path") }.toSet())
    }

    @Test
    fun noPermissionIsAddedForReceipts() {
        for (m in listOf("src/main/AndroidManifest.xml", "src/capture/AndroidManifest.xml")) {
            val text = File(m).readText()
            for (p in listOf("CAMERA", "READ_MEDIA_IMAGES", "READ_EXTERNAL_STORAGE", "WRITE_EXTERNAL_STORAGE", "READ_MEDIA_VISUAL")) {
                assertFalse("$m asks for $p", text.contains("android.permission.$p"))
            }
        }
    }
}

package app.money.money_app.capture

/**
 * The pure parts of preparing a receipt photo (T19), JVM-tested: sizes,
 * EXIF orientation, and stripping a JPEG's metadata (EXIF with its GPS
 * location, XMP, comments) so nothing but the picture is kept. No Android
 * types here; [Receipts] does the decoding and encoding.
 */
object ReceiptImage {
    /** The longest side a stored photo keeps. */
    const val MAX_SIDE = 2048

    /** JPEG quality of a stored photo. */
    const val QUALITY = 85

    /** The largest PDF kept (as it is). */
    const val MAX_PDF_BYTES = 20 * 1024 * 1024

    /** The widest and tallest a drawn PDF page may be (a 2048 x 4096 bitmap is 32 MB). */
    const val MAX_PAGE_WIDTH = 2048
    const val MAX_PAGE_HEIGHT = 4096

    /**
     * The bitmap size to draw a [pageWidth] x [pageHeight] PDF page at about
     * [width] pixels wide: never wider than [MAX_PAGE_WIDTH] nor taller than
     * [MAX_PAGE_HEIGHT] (a very tall page is drawn narrower), at least 1.
     */
    fun pageSize(pageWidth: Int, pageHeight: Int, width: Int): Pair<Int, Int> {
        val pw = maxOf(1, pageWidth)
        val ph = maxOf(1, pageHeight)
        var w = width.coerceIn(64, MAX_PAGE_WIDTH).toLong()
        var h = maxOf(1L, ph.toLong() * w / pw)
        if (h > MAX_PAGE_HEIGHT) {
            h = MAX_PAGE_HEIGHT.toLong()
            w = maxOf(1L, pw.toLong() * h / ph)
        }
        return w.toInt() to h.toInt()
    }

    /** How long a shared copy is kept for the app it went to (then deleted). */
    const val SHARE_KEEP_MS = 10 * 60 * 1000L

    /**
     * Whether a shared copy written at [modified] may be deleted at [now]:
     * once [SHARE_KEEP_MS] old (the same rule for the timer, the next share
     * and the start-up sweep). A time in the future (a clock change) keeps it.
     */
    fun shareExpired(modified: Long, now: Long): Boolean = now - modified >= SHARE_KEEP_MS

    /** The largest image read in before it is downscaled. */
    const val MAX_IMAGE_BYTES = 40 * 1024 * 1024

    /**
     * The decoder's power-of-two sample size for a [width] x [height] image:
     * the largest that still leaves the long side at least [maxSide], so the
     * final scale only ever shrinks.
     */
    fun sampleSize(width: Int, height: Int, maxSide: Int = MAX_SIDE): Int {
        require(width > 0 && height > 0 && maxSide > 0) { "bad size" }
        val long = maxOf(width, height)
        var s = 1
        while (long / (s * 2) >= maxSide) s *= 2
        return s
    }

    /** [width] x [height] scaled down (never up) so its long side is at most [maxSide]. */
    fun fit(width: Int, height: Int, maxSide: Int = MAX_SIDE): Pair<Int, Int> {
        require(width > 0 && height > 0 && maxSide > 0) { "bad size" }
        val long = maxOf(width, height)
        if (long <= maxSide) return width to height
        val w = maxOf(1, Math.round(width.toDouble() * maxSide / long).toInt())
        val h = maxOf(1, Math.round(height.toDouble() * maxSide / long).toInt())
        return w to h
    }

    /**
     * How to draw an image with EXIF orientation [orientation] upright:
     * rotate clockwise by the degrees, then mirror horizontally when the
     * flag is set (as the camera meant it). Unknown values: as stored.
     */
    fun orientation(orientation: Int): Pair<Int, Boolean> = when (orientation) {
        2 -> 0 to true
        3 -> 180 to false
        4 -> 180 to true
        5 -> 90 to true
        6 -> 90 to false
        7 -> 270 to true
        8 -> 270 to false
        else -> 0 to false
    }

    /** Whether [bytes] start like a PDF (`%PDF-`). */
    fun isPdf(bytes: ByteArray): Boolean =
        bytes.size >= 5 && bytes[0] == '%'.code.toByte() && bytes[1] == 'P'.code.toByte() &&
            bytes[2] == 'D'.code.toByte() && bytes[3] == 'F'.code.toByte() && bytes[4] == '-'.code.toByte()

    private fun u8(b: ByteArray, i: Int) = b[i].toInt() and 0xff
    private fun isJpeg(b: ByteArray) = b.size >= 4 && u8(b, 0) == 0xff && u8(b, 1) == 0xd8

    /**
     * The EXIF orientation (1–8) of a JPEG, 1 when it has none or is not a
     * JPEG. Reads only the first APP1 "Exif" segment's IFD0; never throws.
     */
    fun exifOrientation(b: ByteArray): Int {
        if (!isJpeg(b)) return 1
        try {
            var i = 2
            while (i + 4 <= b.size) {
                if (u8(b, i) != 0xff) return 1
                val m = u8(b, i + 1)
                if (m == 0xda || m == 0xd9) return 1
                val len = (u8(b, i + 2) shl 8) or u8(b, i + 3)
                if (len < 2 || i + 2 + len > b.size) return 1
                if (m == 0xe1 && len >= 8 && String(b, i + 4, 6, Charsets.ISO_8859_1) == "Exif\u0000\u0000") {
                    return tiffOrientation(b, i + 10, i + 2 + len)
                }
                i += 2 + len
            }
        } catch (e: IndexOutOfBoundsException) {
            return 1
        }
        return 1
    }

    private fun tiffOrientation(b: ByteArray, start: Int, end: Int): Int {
        if (start + 8 > end) return 1
        val little = when (String(b, start, 2, Charsets.ISO_8859_1)) {
            "II" -> true
            "MM" -> false
            else -> return 1
        }
        fun u16(at: Int): Int {
            require(at + 2 <= end) { "short" }
            return if (little) u8(b, at) or (u8(b, at + 1) shl 8) else (u8(b, at) shl 8) or u8(b, at + 1)
        }
        fun u32(at: Int): Long {
            require(at + 4 <= end) { "short" }
            val x = if (little) {
                u8(b, at).toLong() or (u8(b, at + 1).toLong() shl 8) or (u8(b, at + 2).toLong() shl 16) or
                    (u8(b, at + 3).toLong() shl 24)
            } else {
                (u8(b, at).toLong() shl 24) or (u8(b, at + 1).toLong() shl 16) or (u8(b, at + 2).toLong() shl 8) or
                    u8(b, at + 3).toLong()
            }
            return x
        }
        return try {
            if (u16(start + 2) != 42) return 1
            val ifd = start + u32(start + 4).toInt()
            val n = u16(ifd)
            for (k in 0 until n) {
                val e = ifd + 2 + k * 12
                if (u16(e) == 0x0112) {
                    val v = u16(e + 8)
                    return if (v in 1..8) v else 1
                }
            }
            1
        } catch (e: IllegalArgumentException) {
            1
        }
    }

    private const val ICC = "ICC_PROFILE\u0000"

    private fun isIcc(b: ByteArray, at: Int, length: Int): Boolean =
        length >= ICC.length && String(b, at, ICC.length, Charsets.ISO_8859_1) == ICC

    /**
     * [b] without its metadata: every APP1–APP15 segment (EXIF with GPS,
     * XMP, maker notes and the like) and comments are dropped, except an
     * APP2 ICC colour profile; JFIF (APP0), the tables, the frame and the
     * scan stay. Not a JPEG: as it is (the caller
     * only ever passes its own encoder's output). A malformed JPEG throws
     * [IllegalArgumentException].
     */
    fun stripMetadata(b: ByteArray): ByteArray {
        if (!isJpeg(b)) return b
        val out = java.io.ByteArrayOutputStream(b.size)
        out.write(b, 0, 2)
        var i = 2
        while (true) {
            require(i + 2 <= b.size && u8(b, i) == 0xff) { "malformed jpeg" }
            val m = u8(b, i + 1)
            when {
                m == 0xff -> {
                    // Fill byte before a marker.
                    i += 1
                }
                m == 0xda -> {
                    // Start of scan: the picture itself, to the end.
                    out.write(b, i, b.size - i)
                    return out.toByteArray()
                }
                m == 0xd9 || m in 0xd0..0xd7 || m == 0x01 -> {
                    out.write(b, i, 2)
                    i += 2
                    if (m == 0xd9) return out.toByteArray()
                }
                else -> {
                    require(i + 4 <= b.size) { "malformed jpeg" }
                    val len = (u8(b, i + 2) shl 8) or u8(b, i + 3)
                    require(len >= 2 && i + 2 + len <= b.size) { "malformed jpeg" }
                    // An APP2 ICC_PROFILE (the colours of a wide-gamut photo)
                    // stays: it says nothing about where or who.
                    val drop = (m in 0xe1..0xef || m == 0xfe) && !(m == 0xe2 && isIcc(b, i + 4, len - 2))
                    if (!drop) out.write(b, i, 2 + len)
                    i += 2 + len
                }
            }
        }
    }
}

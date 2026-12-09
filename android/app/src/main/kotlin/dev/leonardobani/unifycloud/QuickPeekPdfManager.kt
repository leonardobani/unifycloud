package dev.leonardobani.unifycloud

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Multi-page native PDF renderer backed by Android's built-in [PdfRenderer] (API 21+).
 * Zero external dependencies and 100% F-Droid compliant.
 */
class QuickPeekPdfManager(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "dev.leonardobani.unifycloud/quick_peek_pdf"
        private const val MAX_RENDER_DIMENSION = 2400
    }

    private data class OpenPdfDoc(
        val pfd: ParcelFileDescriptor,
        val renderer: PdfRenderer
    )

    private val channel = MethodChannel(messenger, CHANNEL)
    // PdfRenderer requires single-threaded access per document.
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val docs = ConcurrentHashMap<Int, OpenPdfDoc>()
    private val nextDocId = AtomicInteger(1)
    @Volatile
    private var disposed = false

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "openDocument" -> {
                val path = (call.argument<String>("path") ?: "").trim()
                if (path.isEmpty()) {
                    result.error("INVALID_ARGS", "Missing PDF path", null)
                    return
                }
                executor.execute { openDocumentAsync(path, result) }
            }
            "renderPage" -> {
                val docId = call.argument<Int>("docId") ?: -1
                val pageIndex = call.argument<Int>("pageIndex") ?: 0
                val targetWidth = (call.argument<Int>("width") ?: 1080)
                    .coerceIn(64, MAX_RENDER_DIMENSION)
                executor.execute { renderPageAsync(docId, pageIndex, targetWidth, result) }
            }
            "closeDocument" -> {
                val docId = call.argument<Int>("docId") ?: -1
                executor.execute {
                    closeDocInternal(docId)
                    replySuccess(result, true)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun openDocumentAsync(path: String, result: MethodChannel.Result) {
        if (disposed) return
        val file = File(path)
        if (!file.exists() || !file.isFile || !file.canRead()) {
            replyError(result, "FILE_NOT_FOUND", "PDF file is not readable")
            return
        }
        try {
            val pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            val renderer = try {
                PdfRenderer(pfd)
            } catch (sec: SecurityException) {
                pfd.close()
                replyError(result, "PASSWORD_REQUIRED", sec.message ?: "Password-protected PDF")
                return
            } catch (t: Throwable) {
                pfd.close()
                replyError(result, "OPEN_FAILED", t.message ?: "Unable to open PDF")
                return
            }

            val pageCount = renderer.pageCount
            val pages = ArrayList<Map<String, Double>>(pageCount)
            for (i in 0 until pageCount) {
                renderer.openPage(i).use { page ->
                    pages.add(
                        mapOf(
                            "width" to max(1, page.width).toDouble(),
                            "height" to max(1, page.height).toDouble()
                        )
                    )
                }
            }

            val docId = nextDocId.getAndIncrement()
            docs[docId] = OpenPdfDoc(pfd, renderer)
            replySuccess(
                result,
                mapOf(
                    "docId" to docId,
                    "pageCount" to pageCount,
                    "pages" to pages
                )
            )
        } catch (t: Throwable) {
            replyError(result, "OPEN_FAILED", t.message ?: "Unable to open PDF")
        }
    }

    private fun renderPageAsync(
        docId: Int,
        pageIndex: Int,
        targetWidth: Int,
        result: MethodChannel.Result
    ) {
        if (disposed) return
        val doc = docs[docId]
        if (doc == null) {
            replyError(result, "NOT_OPEN", "PDF document is not open")
            return
        }
        try {
            if (pageIndex < 0 || pageIndex >= doc.renderer.pageCount) {
                replyError(result, "OUT_OF_RANGE", "Invalid page index $pageIndex")
                return
            }
            val bytes = doc.renderer.openPage(pageIndex).use { page ->
                val pageW = max(1, page.width)
                val pageH = max(1, page.height)
                val scale = targetWidth.toFloat() / pageW.toFloat()
                val renderW = max(1, (pageW * scale).roundToInt()).coerceAtMost(MAX_RENDER_DIMENSION)
                val renderH = max(1, (pageH * scale).roundToInt()).coerceAtMost(MAX_RENDER_DIMENSION)

                val bitmap = Bitmap.createBitmap(renderW, renderH, Bitmap.Config.ARGB_8888)
                try {
                    val canvas = Canvas(bitmap)
                    canvas.drawColor(Color.WHITE)
                    page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    val baos = ByteArrayOutputStream()
                    if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, baos)) {
                        null
                    } else {
                        baos.toByteArray()
                    }
                } finally {
                    bitmap.recycle()
                }
            }
            replySuccess(result, bytes)
        } catch (t: Throwable) {
            replyError(result, "RENDER_FAILED", t.message ?: "Failed to render PDF page")
        }
    }

    private fun closeDocInternal(docId: Int) {
        val doc = docs.remove(docId) ?: return
        try {
            doc.renderer.close()
        } catch (_: Throwable) {
        }
        try {
            doc.pfd.close()
        } catch (_: Throwable) {
        }
    }

    private fun replySuccess(result: MethodChannel.Result, value: Any?) {
        if (disposed) return
        mainHandler.post {
            if (!disposed) {
                try {
                    result.success(value)
                } catch (_: Throwable) {
                }
            }
        }
    }

    private fun replyError(result: MethodChannel.Result, code: String, message: String) {
        if (disposed) return
        mainHandler.post {
            if (!disposed) {
                try {
                    result.error(code, message, null)
                } catch (_: Throwable) {
                }
            }
        }
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        executor.execute {
            for (id in docs.keys.toList()) {
                closeDocInternal(id)
            }
        }
        executor.shutdown()
    }
}

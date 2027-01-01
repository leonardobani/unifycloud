package dev.leonardobani.unifycloud

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaDataSource
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.view.Surface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.InputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger

/**
 * Hardware-accelerated video player backed by Android's built-in [MediaPlayer]
 * rendered directly onto a Flutter [TextureRegistry.SurfaceTextureEntry].
 * Zero external dependencies and 100% F-Droid compliant.
 */
class QuickPeekVideoManager(
    private val context: Context,
    messenger: BinaryMessenger,
    private val textureRegistry: TextureRegistry
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL = "dev.leonardobani.unifycloud/quick_peek_video"
        const val EVENT_CHANNEL = "dev.leonardobani.unifycloud/quick_peek_video_events"
        private const val POLL_INTERVAL_MS = 250L
    }

    private class PlayerInstance(
        val id: Int,
        val textureEntry: TextureRegistry.SurfaceTextureEntry,
        val surface: Surface,
        val mediaPlayer: MediaPlayer
    ) {
        var dataSource: MediaDataSource? = null
        var prepared: Boolean = false
        var bufferedPercent: Int = 0
        var width: Int = 0
        var height: Int = 0
        var lastError: String? = null
        var disposed: Boolean = false
    }

    /**
     * In-process MediaDataSource that connects exclusively to 127.0.0.1 over a raw
     * loopback socket using HTTP/1.0 Range requests against Go's authenticated media
     * proxy. Avoids permitting cleartext HTTP in NetworkSecurityPolicy.
     */
    private class LoopbackRangeMediaDataSource(
        private val port: Int,
        private val requestTarget: String
    ) : MediaDataSource() {
        private val lock = Any()
        private var closed = false
        private var cachedSize: Long = -1L
        private var streamSocket: Socket? = null
        private var streamInput: InputStream? = null
        private var streamOffset: Long = -1L

        private fun readHeaderLine(input: InputStream): String {
            val out = ByteArrayOutputStream(128)
            while (true) {
                val b = input.read()
                if (b == -1) break
                if (b == '\n'.code) break
                if (b != '\r'.code) out.write(b)
            }
            return out.toString("ISO-8859-1")
        }

        private fun openLoopbackRequest(method: String, rangeStart: Long?): Pair<Socket, Map<String, String>> {
            val socket = Socket()
            socket.connect(InetSocketAddress("127.0.0.1", port), 5000)
            socket.soTimeout = 15000
            val req = StringBuilder()
                .append(method).append(' ').append(requestTarget).append(" HTTP/1.0\r\n")
                .append("Host: 127.0.0.1:").append(port).append("\r\n")
                .append("Accept-Encoding: identity\r\n")
                .append("Connection: close\r\n")
            if (rangeStart != null && rangeStart > 0L) {
                req.append("Range: bytes=").append(rangeStart).append("-\r\n")
            }
            req.append("\r\n")
            val out = socket.getOutputStream()
            out.write(req.toString().toByteArray(Charsets.ISO_8859_1))
            out.flush()

            val input = socket.getInputStream()
            val statusLine = readHeaderLine(input)
            val statusParts = statusLine.split(' ')
            val statusCode = statusParts.getOrNull(1)?.toIntOrNull() ?: 0
            val headers = mutableMapOf<String, String>()
            while (true) {
                val line = readHeaderLine(input)
                if (line.isEmpty()) break
                val colon = line.indexOf(':')
                if (colon > 0) {
                    headers[line.substring(0, colon).trim().lowercase()] =
                        line.substring(colon + 1).trim()
                }
            }
            if (statusCode !in 200..299 && statusCode != 416) {
                try {
                    socket.close()
                } catch (_: Throwable) {
                }
                throw java.io.IOException("Loopback stream returned HTTP $statusCode")
            }
            return Pair(socket, headers)
        }

        private fun closeStreamLocked() {
            streamInput = null
            val s = streamSocket
            streamSocket = null
            streamOffset = -1L
            if (s != null) {
                try {
                    s.close()
                } catch (_: Throwable) {
                }
            }
        }

        override fun getSize(): Long {
            synchronized(lock) {
                if (closed) return -1L
                if (cachedSize >= 0L) return cachedSize
                val (sock, headers) = openLoopbackRequest("HEAD", null)
                try {
                    cachedSize = headers["content-length"]?.toLongOrNull() ?: -1L
                } finally {
                    try {
                        sock.close()
                    } catch (_: Throwable) {
                    }
                }
                return cachedSize
            }
        }

        override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
            if (size == 0) return 0
            synchronized(lock) {
                if (closed) return -1
                if (cachedSize >= 0L && position >= cachedSize) return -1
                if (streamInput == null || streamOffset != position) {
                    closeStreamLocked()
                    val (sock, headers) = openLoopbackRequest("GET", position)
                    if (cachedSize < 0L) {
                        val contentRange = headers["content-range"]
                        val total = contentRange?.substringAfterLast('/')?.toLongOrNull()
                        if (total != null && total >= 0L) {
                            cachedSize = total
                        } else if (position == 0L) {
                            cachedSize = headers["content-length"]?.toLongOrNull() ?: -1L
                        }
                    }
                    streamSocket = sock
                    streamInput = sock.getInputStream()
                    streamOffset = position
                }
                val input = streamInput ?: return -1
                val read = input.read(buffer, offset, size)
                if (read <= 0) {
                    closeStreamLocked()
                    return -1
                }
                streamOffset += read.toLong()
                return read
            }
        }

        override fun close() {
            synchronized(lock) {
                closed = true
                closeStreamLocked()
            }
        }
    }

    private fun resolveSafeLocalVideoFile(rawPath: String): File {
        val candidate = File(rawPath).canonicalFile
        val allowedRoots = mutableListOf<File>()
        allowedRoots.add(context.cacheDir.canonicalFile)
        allowedRoots.add(context.filesDir.canonicalFile)
        Environment.getExternalStorageDirectory()?.let { allowedRoots.add(it.canonicalFile) }
        for (dir in context.getExternalFilesDirs(null)) {
            if (dir != null) {
                val canon = dir.canonicalFile
                allowedRoots.add(canon)
                val marker = "/Android/data/"
                val idx = canon.path.indexOf(marker)
                if (idx > 0) {
                    allowedRoots.add(File(canon.path.substring(0, idx)).canonicalFile)
                }
            }
        }
        val insideAllowed = allowedRoots.any { root ->
            candidate.path.startsWith(root.path + File.separator)
        }
        if (!insideAllowed) {
            throw SecurityException("Refusing to play local video outside allowed storage roots")
        }
        if (!candidate.exists() || !candidate.isFile || !candidate.canRead()) {
            throw java.io.FileNotFoundException("Video file not readable")
        }
        return candidate
    }

    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val players = ConcurrentHashMap<Int, PlayerInstance>()
    private val nextPlayerId = AtomicInteger(1)
    @Volatile
    private var eventSink: EventChannel.EventSink? = null
    @Volatile
    private var managerDisposed = false

    private val progressPoller = object : Runnable {
        override fun run() {
            if (managerDisposed) return
            var anyActive = false
            for (inst in players.values) {
                if (inst.disposed || !inst.prepared) continue
                try {
                    val isPlaying = inst.mediaPlayer.isPlaying
                    if (isPlaying) {
                        anyActive = true
                        emitEvent(inst, "playing")
                    }
                } catch (_: Throwable) {
                }
            }
            if (anyActive) {
                mainHandler.postDelayed(this, POLL_INTERVAL_MS)
            }
        }
    }

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        if (events != null && !managerDisposed) {
            for (inst in players.values) {
                if (inst.disposed) continue
                val err = inst.lastError
                if (err != null) {
                    emitError(inst.id, err)
                } else if (inst.prepared) {
                    val state = try {
                        if (inst.mediaPlayer.isPlaying) "playing" else "ready"
                    } catch (_: Throwable) {
                        "ready"
                    }
                    emitEvent(inst, state)
                }
            }
        }
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "create" -> {
                val uriStr = (call.argument<String>("uri") ?: "").trim()
                val autoPlay = call.argument<Boolean>("autoPlay") ?: true
                if (uriStr.isEmpty()) {
                    result.error("INVALID_ARGS", "Missing video uri", null)
                    return
                }
                createPlayer(uriStr, autoPlay, result)
            }
            "play" -> {
                val inst = players[call.argument<Int>("playerId") ?: -1]
                if (inst != null && inst.prepared && !inst.disposed) {
                    try {
                        inst.mediaPlayer.start()
                        emitEvent(inst, "playing")
                        schedulePoller()
                    } catch (_: Throwable) {
                    }
                }
                result.success(null)
            }
            "pause" -> {
                val inst = players[call.argument<Int>("playerId") ?: -1]
                if (inst != null && inst.prepared && !inst.disposed) {
                    try {
                        if (inst.mediaPlayer.isPlaying) {
                            inst.mediaPlayer.pause()
                        }
                        emitEvent(inst, "paused")
                    } catch (_: Throwable) {
                    }
                }
                result.success(null)
            }
            "seekTo" -> {
                val inst = players[call.argument<Int>("playerId") ?: -1]
                val posMs = (call.argument<Number>("positionMs")?.toInt() ?: 0).coerceAtLeast(0)
                if (inst != null && inst.prepared && !inst.disposed) {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            inst.mediaPlayer.seekTo(posMs.toLong(), MediaPlayer.SEEK_CLOSEST)
                        } else {
                            inst.mediaPlayer.seekTo(posMs)
                        }
                        emitEvent(inst, if (inst.mediaPlayer.isPlaying) "playing" else "paused")
                    } catch (_: Throwable) {
                    }
                }
                result.success(null)
            }
            "setVolume" -> {
                val inst = players[call.argument<Int>("playerId") ?: -1]
                val vol = (call.argument<Number>("volume")?.toFloat() ?: 1f).coerceIn(0f, 1f)
                if (inst != null && !inst.disposed) {
                    try {
                        inst.mediaPlayer.setVolume(vol, vol)
                    } catch (_: Throwable) {
                    }
                }
                result.success(null)
            }
            "setPlaybackSpeed" -> {
                val inst = players[call.argument<Int>("playerId") ?: -1]
                val speed = (call.argument<Number>("speed")?.toFloat() ?: 1f).coerceIn(0.25f, 4.0f)
                if (inst != null && inst.prepared && !inst.disposed && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    try {
                        val wasPlaying = inst.mediaPlayer.isPlaying
                        val params = inst.mediaPlayer.playbackParams
                        params.speed = speed
                        inst.mediaPlayer.playbackParams = params
                        if (!wasPlaying && inst.mediaPlayer.isPlaying) {
                            inst.mediaPlayer.pause()
                        }
                    } catch (_: Throwable) {
                    }
                }
                result.success(null)
            }
            "setLooping" -> {
                val inst = players[call.argument<Int>("playerId") ?: -1]
                val looping = call.argument<Boolean>("looping") ?: false
                if (inst != null && !inst.disposed) {
                    try {
                        inst.mediaPlayer.isLooping = looping
                    } catch (_: Throwable) {
                    }
                }
                result.success(null)
            }
            "dispose" -> {
                val id = call.argument<Int>("playerId") ?: -1
                disposePlayer(id)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun createPlayer(uriStr: String, autoPlay: Boolean, result: MethodChannel.Result) {
        val textureEntry = textureRegistry.createSurfaceTexture()
        val surface = Surface(textureEntry.surfaceTexture())
        val mp = MediaPlayer()
        val id = nextPlayerId.getAndIncrement()
        val inst = PlayerInstance(id, textureEntry, surface, mp)
        players[id] = inst

        try {
            mp.setAudioAttributes(
                AudioAttributes.Builder()
                    .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .build()
            )
            mp.setSurface(surface)
            if (uriStr.startsWith("http://", ignoreCase = true)) {
                val parsed = Uri.parse(uriStr)
                val host = parsed.host?.lowercase() ?: ""
                val port = parsed.port
                if ((host != "127.0.0.1" && host != "localhost") || port !in 1..65535) {
                    throw SecurityException("External cleartext HTTP video streams are not permitted")
                }
                val rawPath = parsed.encodedPath?.takeIf { it.isNotEmpty() } ?: "/"
                val rawQuery = parsed.encodedQuery
                val target = if (!rawQuery.isNullOrEmpty()) "$rawPath?$rawQuery" else rawPath
                val ds = LoopbackRangeMediaDataSource(port, target)
                inst.dataSource = ds
                mp.setDataSource(ds)
            } else if (uriStr.startsWith("https://", ignoreCase = true) ||
                uriStr.startsWith("content://", ignoreCase = true)
            ) {
                mp.setDataSource(context, Uri.parse(uriStr))
            } else {
                val localPath = if (uriStr.startsWith("file://", ignoreCase = true)) {
                    Uri.parse(uriStr).path.orEmpty()
                } else {
                    uriStr
                }
                val safeFile = resolveSafeLocalVideoFile(localPath)
                FileInputStream(safeFile).use { fis ->
                    mp.setDataSource(fis.fd)
                }
            }

            mp.setOnVideoSizeChangedListener { _, w, h ->
                inst.width = w
                inst.height = h
                if (inst.prepared) {
                    emitEvent(inst, if (mp.isPlaying) "playing" else "paused")
                }
            }
            mp.setOnBufferingUpdateListener { _, percent ->
                inst.bufferedPercent = percent.coerceIn(0, 100)
            }
            mp.setOnInfoListener { _, what, _ ->
                when (what) {
                    MediaPlayer.MEDIA_INFO_BUFFERING_START -> emitEvent(inst, "buffering")
                    MediaPlayer.MEDIA_INFO_BUFFERING_END -> emitEvent(
                        inst,
                        if (mp.isPlaying) "playing" else "paused"
                    )
                }
                false
            }
            mp.setOnCompletionListener {
                if (!mp.isLooping) {
                    emitEvent(inst, "completed")
                }
            }
            mp.setOnErrorListener { _, what, extra ->
                val msg = "MediaPlayer error ($what/$extra)"
                inst.lastError = msg
                emitError(inst.id, msg)
                true
            }
            mp.setOnPreparedListener { player ->
                if (inst.disposed) return@setOnPreparedListener
                inst.prepared = true
                inst.width = player.videoWidth
                inst.height = player.videoHeight
                emitEvent(inst, "ready")
                if (autoPlay) {
                    try {
                        player.start()
                        emitEvent(inst, "playing")
                        schedulePoller()
                    } catch (_: Throwable) {
                    }
                }
            }

            mp.prepareAsync()
            result.success(
                mapOf(
                    "playerId" to id,
                    "textureId" to textureEntry.id()
                )
            )
        } catch (t: Throwable) {
            disposePlayer(id)
            result.error("CREATE_FAILED", t.message ?: "Failed to initialize video player", null)
        }
    }

    private fun schedulePoller() {
        mainHandler.removeCallbacks(progressPoller)
        mainHandler.postDelayed(progressPoller, POLL_INTERVAL_MS)
    }

    private fun emitEvent(inst: PlayerInstance, state: String) {
        if (managerDisposed || inst.disposed) return
        if (eventSink == null) return
        val duration = try {
            if (inst.prepared) inst.mediaPlayer.duration.coerceAtLeast(0) else 0
        } catch (_: Throwable) {
            0
        }
        val position = try {
            if (inst.prepared) inst.mediaPlayer.currentPosition.coerceAtLeast(0) else 0
        } catch (_: Throwable) {
            0
        }
        val bufferedMs = if (duration > 0) (duration * inst.bufferedPercent) / 100 else 0
        mainHandler.post {
            if (managerDisposed || inst.disposed) return@post
            val sink = eventSink ?: return@post
            try {
                sink.success(
                    mapOf(
                        "playerId" to inst.id,
                        "state" to state,
                        "positionMs" to position,
                        "durationMs" to duration,
                        "bufferedMs" to bufferedMs,
                        "width" to inst.width,
                        "height" to inst.height
                    )
                )
            } catch (_: Throwable) {
            }
        }
    }

    private fun emitError(playerId: Int, message: String) {
        if (managerDisposed) return
        if (eventSink == null) return
        mainHandler.post {
            if (managerDisposed) return@post
            val sink = eventSink ?: return@post
            try {
                sink.success(
                    mapOf(
                        "playerId" to playerId,
                        "state" to "error",
                        "error" to message
                    )
                )
            } catch (_: Throwable) {
            }
        }
    }

    private fun disposePlayer(id: Int) {
        val inst = players.remove(id) ?: return
        inst.disposed = true
        try {
            inst.mediaPlayer.stop()
        } catch (_: Throwable) {
        }
        try {
            inst.mediaPlayer.release()
        } catch (_: Throwable) {
        }
        try {
            inst.dataSource?.close()
        } catch (_: Throwable) {
        }
        inst.dataSource = null
        try {
            inst.surface.release()
        } catch (_: Throwable) {
        }
        try {
            inst.textureEntry.release()
        } catch (_: Throwable) {
        }
    }

    fun dispose() {
        managerDisposed = true
        mainHandler.removeCallbacks(progressPoller)
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        eventSink = null
        for (id in players.keys.toList()) {
            disposePlayer(id)
        }
    }
}

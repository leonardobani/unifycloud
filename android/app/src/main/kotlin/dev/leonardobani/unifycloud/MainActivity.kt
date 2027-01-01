package dev.leonardobani.unifycloud

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ComponentCallbacks2
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.content.ContextCompat
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.os.StatFs
import android.os.storage.StorageManager
import android.provider.Settings
import android.system.Os
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import kotlin.math.max
import kotlin.math.roundToInt

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val CHANNEL = "dev.leonardobani.unifycloud/storage_permission"
        private const val THUMBNAILS_CHANNEL = "dev.leonardobani.unifycloud/thumbnails"
        private const val DEEP_LINKS_CHANNEL = "dev.leonardobani.unifycloud/deep_links"
        private const val TRANSFER_FOREGROUND_CHANNEL = "dev.leonardobani.unifycloud/transfer_foreground"
        private const val TRANSFER_NOTIFICATION_CHANNEL_ID = "unifycloud_transfers"
        private const val REQUEST_CODE_MANAGE_STORAGE = 4101
        private const val REQUEST_CODE_LEGACY_STORAGE = 4102
        private val URL_EXTRACT_REGEX = Regex("""https?://[^\s<>"']+""", RegexOption.IGNORE_CASE)
    }

    private var pendingPermissionResult: MethodChannel.Result? = null
    private var deepLinksChannel: MethodChannel? = null
    private var pendingDeepLink: String? = null
    private var deepLinkListenerReady: Boolean = false
    private val thumbnailExecutor = ThreadPoolExecutor(
        2,
        2,
        30L,
        TimeUnit.SECONDS,
        LinkedBlockingQueue()
    ).apply { allowCoreThreadTimeOut(true) }
    private var quickPeekVideoManager: QuickPeekVideoManager? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Ensure Go's os.TempDir() / os.CreateTemp() uses our writable app cache
        // directory rather than /data/local/tmp (which returns EACCES on Android).
        try {
            Os.setenv("TMPDIR", cacheDir.absolutePath, false)
        } catch (_: Throwable) {
        }
        createTransferNotificationChannel()
        extractUrlFromIntent(intent)?.let { url ->
            pendingDeepLink = url
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val url = extractUrlFromIntent(intent) ?: return
        val channel = deepLinksChannel
        if (deepLinkListenerReady && channel != null) {
            runOnUiThread {
                try {
                    channel.invokeMethod("onDeepLink", url)
                } catch (_: Throwable) {
                    pendingDeepLink = url
                }
            }
        } else {
            pendingDeepLink = url
        }
    }

    private fun createTransferNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                TRANSFER_NOTIFICATION_CHANNEL_ID,
                "UnifyCloud Transfers",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shows progress for background cloud file transfers"
                setShowBadge(false)
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager?.createNotificationChannel(channel)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasAllFilesAccess" -> result.success(hasAllFilesAccess())
                    "requestAllFilesAccess" -> handleRequestAllFilesAccess(result)
                    "listStorageVolumes" -> result.success(listStorageVolumes())
                    "setSecureFlag" -> {
                        val secure = when (val args = call.arguments) {
                            is Boolean -> args
                            is Map<*, *> -> (args["secure"] as? Boolean) ?: false
                            else -> false
                        }
                        setSecureFlag(secure)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, THUMBNAILS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isMeteredNetwork" -> result.success(isMeteredNetwork())
                    "renderPdfThumbnail" -> {
                        val args = call.arguments as? Map<*, *>
                        val fileName = (args?.get("fileName") as? String)?.trim().orEmpty()
                        val maxDimension = ((args?.get("maxDimension") as? Number)?.toInt() ?: 256)
                            .coerceIn(64, 512)
                        if (fileName.isEmpty()) {
                            result.success(null)
                        } else {
                            renderPdfThumbnailAsync(fileName, maxDimension, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        deepLinksChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEEP_LINKS_CHANNEL)
        deepLinksChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialLink" -> {
                    deepLinkListenerReady = true
                    val link = pendingDeepLink
                    pendingDeepLink = null
                    result.success(link)
                }
                "openInExternalBrowser" -> {
                    val rawUrl = (call.arguments as? String)?.trim().orEmpty()
                    result.success(openInExternalBrowser(rawUrl))
                }
                else -> result.notImplemented()
            }
        }

        quickPeekVideoManager?.dispose()
        quickPeekVideoManager = QuickPeekVideoManager(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger,
            flutterEngine.renderer
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TRANSFER_FOREGROUND_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startOrUpdate" -> {
                        val args = call.arguments as? Map<*, *>
                        val title = (args?.get("title") as? String)?.trim().orEmpty()
                        val content = (args?.get("content") as? String)?.trim().orEmpty()
                        val intent = Intent(this, TransferForegroundService::class.java).apply {
                            action = TransferForegroundService.ACTION_START_OR_UPDATE
                            putExtra(TransferForegroundService.EXTRA_TITLE, title)
                            putExtra(TransferForegroundService.EXTRA_CONTENT, content)
                        }
                        val ok = try {
                            ContextCompat.startForegroundService(this, intent)
                            true
                        } catch (_: Throwable) {
                            false
                        }
                        result.success(ok)
                    }
                    "stop" -> {
                        if (TransferForegroundService.isRunning) {
                            try {
                                val stopIntent = Intent(this, TransferForegroundService::class.java).apply {
                                    action = TransferForegroundService.ACTION_STOP
                                }
                                stopService(stopIntent)
                            } catch (_: Throwable) {
                            }
                        }
                        result.success(true)
                    }
                    "isRunning" -> result.success(TransferForegroundService.isRunning)
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW) {
            try {
                flutterEngine?.systemChannel?.sendMemoryPressureWarning()
            } catch (_: Throwable) {
            }
        }
    }

    private fun extractUrlFromIntent(intent: Intent?): String? {
        if (intent == null) return null
        return when (intent.action) {
            Intent.ACTION_VIEW -> {
                val data = intent.dataString?.trim().orEmpty()
                if (data.startsWith("https://", ignoreCase = true) ||
                    data.startsWith("http://", ignoreCase = true)
                ) {
                    data
                } else {
                    null
                }
            }
            Intent.ACTION_SEND -> {
                val text = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim().orEmpty()
                if (text.isEmpty()) return null
                val match = URL_EXTRACT_REGEX.find(text)?.value ?: return null
                match.trimEnd('.', ',', ';', ')', ']', '}')
            }
            else -> null
        }
    }

    @Suppress("DEPRECATION")
    private fun openInExternalBrowser(rawUrl: String): Boolean {
        if (!rawUrl.startsWith("https://", ignoreCase = true) &&
            !rawUrl.startsWith("http://", ignoreCase = true)
        ) {
            return false
        }
        return try {
            val uri = Uri.parse(rawUrl)
            val viewIntent = Intent(Intent.ACTION_VIEW, uri).apply {
                addCategory(Intent.CATEGORY_BROWSABLE)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            val candidates = packageManager.queryIntentActivities(
                viewIntent,
                PackageManager.MATCH_DEFAULT_ONLY
            ).filter { it.activityInfo?.packageName != packageName }

            if (candidates.isEmpty()) {
                return false
            }

            if (candidates.size == 1) {
                val only = candidates.first().activityInfo
                val direct = Intent(viewIntent).setClassName(only.packageName, only.name)
                startActivity(direct)
                return true
            }

            // Prefer the system's default web browser so opening a web app never loops
            // back into UnifyCloud even if UnifyCloud is set as default for Drive/OneDrive.
            val probeBrowser = Intent(Intent.ACTION_VIEW, Uri.parse("https://example.com"))
                .addCategory(Intent.CATEGORY_BROWSABLE)
            val resolvedBrowser = packageManager.resolveActivity(
                probeBrowser,
                PackageManager.MATCH_DEFAULT_ONLY
            )?.activityInfo
            val browserPkg = resolvedBrowser?.packageName
            if (!browserPkg.isNullOrEmpty() &&
                browserPkg != "android" &&
                browserPkg != packageName &&
                candidates.any { it.activityInfo?.packageName == browserPkg }
            ) {
                val browserIntent = Intent(viewIntent).setPackage(browserPkg)
                startActivity(browserIntent)
                return true
            }

            // Fallback: chooser explicitly excluding UnifyCloud's MainActivity.
            val chooser = Intent.createChooser(viewIntent, null).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    putExtra(
                        Intent.EXTRA_EXCLUDE_COMPONENTS,
                        arrayOf(ComponentName(this@MainActivity, MainActivity::class.java))
                    )
                }
            }
            startActivity(chooser)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun setSecureFlag(secure: Boolean) {
        runOnUiThread {
            if (secure) {
                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
    }

    override fun onDestroy() {
        pendingPermissionResult = null
        deepLinksChannel?.setMethodCallHandler(null)
        deepLinksChannel = null
        deepLinkListenerReady = false
        quickPeekVideoManager?.dispose()
        quickPeekVideoManager = null
        thumbnailExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun isMeteredNetwork(): Boolean {
        return try {
            val cm = getSystemService(ConnectivityManager::class.java)
            cm?.isActiveNetworkMetered ?: false
        } catch (_: Exception) {
            false
        }
    }

    private fun renderPdfThumbnailAsync(
        fileName: String,
        maxDimension: Int,
        result: MethodChannel.Result
    ) {
        try {
            thumbnailExecutor.execute {
                val bytes = try {
                    renderPdfFirstPageJpeg(fileName, maxDimension)
                } catch (_: Throwable) {
                    null
                }
                if (!isDestroyed) {
                    runOnUiThread {
                        if (!isDestroyed) {
                            try {
                                result.success(bytes)
                            } catch (_: Throwable) {
                            }
                        }
                    }
                }
            }
        } catch (_: Throwable) {
            try {
                result.success(null)
            } catch (_: Throwable) {
            }
        }
    }

    private fun renderPdfFirstPageJpeg(rawName: String, maxDimension: Int): ByteArray? {
        val base = File(cacheDir, "uc_pdf_render").canonicalFile
        val safeName = File(rawName).name
        if (safeName.isEmpty() || !safeName.endsWith(".pdf", ignoreCase = true)) {
            return null
        }
        val candidate = File(base, safeName).canonicalFile
        if (!candidate.path.startsWith(base.path + File.separator)) {
            return null
        }
        if (!candidate.exists() || !candidate.isFile || !candidate.canRead()) {
            return null
        }
        return try {
            ParcelFileDescriptor.open(candidate, ParcelFileDescriptor.MODE_READ_ONLY).use { pfd ->
                PdfRenderer(pfd).use { renderer ->
                    if (renderer.pageCount <= 0) {
                        return null
                    }
                    renderer.openPage(0).use { page ->
                        val pageW = max(1, page.width)
                        val pageH = max(1, page.height)
                        val scale = maxDimension.toFloat() / max(pageW, pageH).toFloat()
                        val targetW = max(1, (pageW * scale).roundToInt())
                        val targetH = max(1, (pageH * scale).roundToInt())

                        val bitmap = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
                        try {
                            val canvas = Canvas(bitmap)
                            canvas.drawColor(Color.WHITE)
                            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                            val baos = ByteArrayOutputStream()
                            if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 82, baos)) {
                                return null
                            }
                            baos.toByteArray()
                        } finally {
                            bitmap.recycle()
                        }
                    }
                }
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun hasAllFilesAccess(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) ==
                PackageManager.PERMISSION_GRANTED &&
                checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    private fun handleRequestAllFilesAccess(result: MethodChannel.Result) {
        if (hasAllFilesAccess()) {
            result.success(true)
            return
        }

        if (pendingPermissionResult != null) {
            result.error("IN_PROGRESS", "A storage permission request is already in progress.", null)
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            pendingPermissionResult = result
            val appIntent = Intent(
                Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                Uri.parse("package:$packageName")
            )
            val fallbackIntent = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
            val targetIntent = if (appIntent.resolveActivity(packageManager) != null) {
                appIntent
            } else {
                fallbackIntent
            }
            try {
                startActivityForResult(targetIntent, REQUEST_CODE_MANAGE_STORAGE)
            } catch (_: Exception) {
                pendingPermissionResult = null
                result.success(false)
            }
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            pendingPermissionResult = result
            requestPermissions(
                arrayOf(
                    Manifest.permission.READ_EXTERNAL_STORAGE,
                    Manifest.permission.WRITE_EXTERNAL_STORAGE
                ),
                REQUEST_CODE_LEGACY_STORAGE
            )
        } else {
            result.success(true)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_CODE_MANAGE_STORAGE) {
            val pending = pendingPermissionResult
            pendingPermissionResult = null
            pending?.success(hasAllFilesAccess())
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_CODE_LEGACY_STORAGE) {
            val pending = pendingPermissionResult
            pendingPermissionResult = null
            pending?.success(hasAllFilesAccess())
        }
    }

    private fun listStorageVolumes(): List<Map<String, Any>> {
        val volumes = mutableListOf<Map<String, Any>>()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) {
            val root = Environment.getExternalStorageDirectory()
            if (root != null && root.exists()) {
                val stats = readStatFs(root.absolutePath)
                volumes.add(
                    mapOf(
                        "label" to "Internal Storage",
                        "mountPath" to root.absolutePath,
                        "isPrimary" to true,
                        "isRemovable" to false,
                        "isReadOnly" to false,
                        "totalBytes" to stats.first,
                        "freeBytes" to stats.second
                    )
                )
            }
            return volumes
        }

        val storageManager = getSystemService(StorageManager::class.java) ?: return volumes
        val externalDirs = getExternalFilesDirs(null)
        val seenPaths = mutableSetOf<String>()

        for ((index, volume) in storageManager.storageVolumes.withIndex()) {
            if (volume.state != Environment.MEDIA_MOUNTED &&
                volume.state != Environment.MEDIA_MOUNTED_READ_ONLY
            ) {
                continue
            }

            var path: String? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                volume.directory?.absolutePath
            } else {
                null
            }

            if (path.isNullOrEmpty()) {
                if (volume.isPrimary) {
                    path = Environment.getExternalStorageDirectory()?.absolutePath
                } else if (index < externalDirs.size && externalDirs[index] != null) {
                    val appPath = externalDirs[index]!!.absolutePath
                    val marker = "/Android/data/"
                    val markerIdx = appPath.indexOf(marker)
                    if (markerIdx > 0) {
                        path = appPath.substring(0, markerIdx)
                    }
                }
            }

            if (path.isNullOrEmpty() || !seenPaths.add(path)) {
                continue
            }

            val stats = readStatFs(path)
            val isReadOnly = volume.state == Environment.MEDIA_MOUNTED_READ_ONLY
            val label = volume.getDescription(this) ?: if (volume.isPrimary) "Internal Storage" else "External Drive"
            volumes.add(
                mapOf(
                    "label" to label,
                    "mountPath" to path,
                    "isPrimary" to volume.isPrimary,
                    "isRemovable" to volume.isRemovable,
                    "isReadOnly" to isReadOnly,
                    "totalBytes" to stats.first,
                    "freeBytes" to stats.second
                )
            )
        }
        return volumes
    }

    private fun readStatFs(path: String): Pair<Long, Long> {
        return try {
            val stat = StatFs(path)
            Pair(stat.totalBytes, stat.availableBytes)
        } catch (_: Exception) {
            Pair(-1L, -1L)
        }
    }
}

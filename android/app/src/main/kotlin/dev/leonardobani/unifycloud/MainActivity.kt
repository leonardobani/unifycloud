package dev.leonardobani.unifycloud

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.StatFs
import android.os.storage.StorageManager
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val CHANNEL = "dev.leonardobani.unifycloud/storage_permission"
        private const val TRANSFER_NOTIFICATION_CHANNEL_ID = "unifycloud_transfers"
        private const val REQUEST_CODE_MANAGE_STORAGE = 4101
        private const val REQUEST_CODE_LEGACY_STORAGE = 4102
    }

    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createTransferNotificationChannel()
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
        super.onDestroy()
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

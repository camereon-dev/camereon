package dev.camereon.camereon.demo

import android.Manifest
import android.app.Activity
import android.content.ContentResolver
import android.content.ContentUris
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.util.Log
import android.util.Size
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * The in-app photo library: newest-first photo IDs, small thumbnails for the
 * grid and the library button, and the full image the user tapped.
 */
class PhotoLibraryChannel(private val activity: Activity, messenger: BinaryMessenger) {
    companion object {
        const val REQUEST_CODE = 733
        private const val PREFS = "photo_library"
        private const val ASKED = "asked"
        private const val MAX_IMAGE_BYTES = 32 * 1024 * 1024
    }

    private var pending: Pair<MethodChannel.Result, Int>? = null
    // Grid cells ask for many thumbnails at once; decode a few in parallel.
    private val workers: ExecutorService = Executors.newFixedThreadPool(4)
    private val collection: Uri = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)

    init {
        MethodChannel(messenger, "dev.camereon/photo_library").setMethodCallHandler { call, result ->
            when (call.method) {
                "latestThumbnail" -> latest(
                    result,
                    size(call.argument<Int>("size")),
                    call.argument<Boolean>("request") == true,
                )
                "recent" -> run(result) {
                    val access = access()
                    mapOf(
                        "access" to access,
                        "ids" to if (access == "denied") emptyList() else recentIds(
                            (call.argument<Int>("offset") ?: 0).coerceAtLeast(0),
                            (call.argument<Int>("limit") ?: 120).coerceIn(1, 500),
                        ),
                    )
                }
                "thumbnail" -> run(result) {
                    thumbnail(id(call.argument<String>("id")), size(call.argument<Int>("size")))
                }
                "image" -> run(result) { image(id(call.argument<String>("id"))) }
                else -> result.notImplemented()
            }
        }
    }

    /** Returns true when the result belonged to this channel. */
    fun onPermissionResult(requestCode: Int): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val (result, size) = pending ?: return true
        pending = null
        loadLatest(result, size)
        return true
    }

    fun close() {
        pending?.first?.success(mapOf("access" to access()))
        pending = null
        workers.shutdownNow()
    }

    private fun size(value: Int?) = (value ?: 192).coerceIn(32, 1024)

    private fun id(value: String?): Long = requireNotNull(value?.toLongOrNull()) { "Missing photo ID" }

    private fun run(result: MethodChannel.Result, work: () -> Any?) {
        workers.execute {
            val outcome = try {
                Result.success(work())
            } catch (error: Exception) {
                Log.w("PhotoLibrary", "Photo library request failed", error)
                Result.failure(error)
            }
            activity.runOnUiThread {
                outcome.fold(
                    { result.success(it) },
                    { result.error("failed", "写真を読み込めませんでした", null) },
                )
            }
        }
    }

    private fun latest(result: MethodChannel.Result, size: Int, request: Boolean) {
        val prefs = activity.getSharedPreferences(PREFS, Activity.MODE_PRIVATE)
        // Ask once per install; afterwards the user decides in Settings.
        if (access() == "denied" && request && pending == null && !prefs.getBoolean(ASKED, false)) {
            prefs.edit().putBoolean(ASKED, true).apply()
            pending = result to size
            try {
                activity.requestPermissions(permissions(), REQUEST_CODE)
            } catch (_: Exception) {
                pending = null
                loadLatest(result, size)
            }
        } else {
            loadLatest(result, size)
        }
    }

    private fun loadLatest(result: MethodChannel.Result, size: Int) {
        val access = access()
        if (access == "denied") {
            result.success(mapOf("access" to access))
            return
        }
        run(result) {
            val bytes = recentIds(0, 1).firstOrNull()?.let {
                try {
                    thumbnail(it.toLong(), size)
                } catch (error: Exception) {
                    Log.w("PhotoLibrary", "Could not read the newest photo", error)
                    null
                }
            }
            mapOf("access" to access, "bytes" to bytes)
        }
    }

    private fun permissions(): Array<String> = when {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE -> arrayOf(
            Manifest.permission.READ_MEDIA_IMAGES,
            Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED,
        )
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU ->
            arrayOf(Manifest.permission.READ_MEDIA_IMAGES)
        else -> arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
    }

    private fun granted(permission: String) =
        activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun access(): String = when {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            granted(Manifest.permission.READ_MEDIA_IMAGES) -> "granted"
        Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU &&
            granted(Manifest.permission.READ_EXTERNAL_STORAGE) -> "granted"
        // Android 14+: the user shared only some photos.
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
            granted(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED) -> "limited"
        else -> "denied"
    }

    private fun recentIds(offset: Int, limit: Int): List<String> {
        val query = Bundle().apply {
            putStringArray(
                ContentResolver.QUERY_ARG_SORT_COLUMNS,
                arrayOf(MediaStore.Images.Media.DATE_ADDED, MediaStore.Images.Media._ID),
            )
            putInt(
                ContentResolver.QUERY_ARG_SORT_DIRECTION,
                ContentResolver.QUERY_SORT_DIRECTION_DESCENDING,
            )
            putInt(ContentResolver.QUERY_ARG_OFFSET, offset)
            putInt(ContentResolver.QUERY_ARG_LIMIT, limit)
        }
        val ids = mutableListOf<String>()
        activity.contentResolver
            .query(collection, arrayOf(MediaStore.Images.Media._ID), query, null)
            ?.use { cursor -> while (cursor.moveToNext()) ids.add(cursor.getLong(0).toString()) }
        return ids
    }

    private fun thumbnail(id: Long, size: Int): ByteArray {
        val bitmap = activity.contentResolver.loadThumbnail(
            ContentUris.withAppendedId(collection, id),
            Size(size, size),
            null,
        )
        return try {
            ByteArrayOutputStream().use { output ->
                bitmap.compress(Bitmap.CompressFormat.JPEG, 85, output)
                output.toByteArray()
            }
        } finally {
            bitmap.recycle()
        }
    }

    private fun image(id: Long): ByteArray {
        val uri = ContentUris.withAppendedId(collection, id)
        return requireNotNull(activity.contentResolver.openInputStream(uri)).use { stream ->
            // Bound memory use even for a provider with no size metadata.
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                check(output.size() + count <= MAX_IMAGE_BYTES) { "Photo is too large" }
                output.write(buffer, 0, count)
            }
            output.toByteArray()
        }
    }
}

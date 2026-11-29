package dev.camereon.camereon.demo

import android.Manifest
import android.app.Activity
import android.content.ContentResolver
import android.content.ContentUris
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.util.Log
import android.util.Size
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/**
 * Reads only a small thumbnail of the newest photo in the library, for the
 * camera screen's library button. Full images still come through the system
 * picker, one explicitly chosen photo at a time.
 */
class PhotoLibraryChannel(private val activity: Activity, messenger: BinaryMessenger) {
    companion object {
        const val REQUEST_CODE = 733
        private const val PREFS = "photo_library"
        private const val ASKED = "asked"
    }

    private var pending: Pair<MethodChannel.Result, Int>? = null

    init {
        MethodChannel(messenger, "dev.camereon/photo_library").setMethodCallHandler { call, result ->
            if (call.method != "latestThumbnail") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val size = (call.argument<Int>("size") ?: 192).coerceIn(32, 1024)
            val prefs = activity.getSharedPreferences(PREFS, Activity.MODE_PRIVATE)
            // Ask once per install; afterwards the user decides in Settings.
            if (access() == "denied" && call.argument<Boolean>("request") == true &&
                pending == null && !prefs.getBoolean(ASKED, false)
            ) {
                prefs.edit().putBoolean(ASKED, true).apply()
                pending = result to size
                try {
                    activity.requestPermissions(permissions(), REQUEST_CODE)
                } catch (_: Exception) {
                    pending = null
                    load(result, size)
                }
            } else {
                load(result, size)
            }
        }
    }

    /** Returns true when the result belonged to this channel. */
    fun onPermissionResult(requestCode: Int): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val (result, size) = pending ?: return true
        pending = null
        load(result, size)
        return true
    }

    fun close() {
        pending?.first?.success(mapOf("access" to access()))
        pending = null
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

    private fun load(result: MethodChannel.Result, size: Int) {
        val access = access()
        if (access == "denied") {
            result.success(mapOf("access" to access))
            return
        }
        Thread {
            val bytes = try {
                latestThumbnail(size)
            } catch (error: Exception) {
                Log.w("PhotoLibrary", "Could not read the newest photo", error)
                null
            }
            activity.runOnUiThread {
                result.success(mapOf("access" to access, "bytes" to bytes))
            }
        }.start()
    }

    private fun latestThumbnail(size: Int): ByteArray? {
        val resolver = activity.contentResolver
        val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        val query = Bundle().apply {
            putStringArray(
                ContentResolver.QUERY_ARG_SORT_COLUMNS,
                arrayOf(MediaStore.Images.Media.DATE_ADDED),
            )
            putInt(
                ContentResolver.QUERY_ARG_SORT_DIRECTION,
                ContentResolver.QUERY_SORT_DIRECTION_DESCENDING,
            )
            putInt(ContentResolver.QUERY_ARG_LIMIT, 1)
        }
        val id = resolver.query(collection, arrayOf(MediaStore.Images.Media._ID), query, null)
            ?.use { cursor -> if (cursor.moveToFirst()) cursor.getLong(0) else null }
            ?: return null
        val bitmap = resolver.loadThumbnail(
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
}

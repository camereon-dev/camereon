package dev.camereon.camereon.demo

import android.graphics.BitmapFactory
import java.util.UUID
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.net.Uri
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var japaneseOcr: JapaneseOcrChannel? = null
    private var faces: MlKitFaceDetectionHandler? = null
    private var deviceRotation: DeviceRotationChannel? = null
    private var photoLibrary: PhotoLibraryChannel? = null
    private val photoPickerRequestCode = 732
    private var pendingPhotoPick: MethodChannel.Result? = null
    private var saveInProgress = false
    // 共有先にはこの画面が直前に保存した写真だけを渡す。
    private var lastSavedUri: Uri? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            // 通常のスクリーンショットを許可したまま、履歴用の撮影だけを止める。
            setRecentsScreenshotEnabled(false)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        japaneseOcr = JapaneseOcrChannel(flutterEngine.dartExecutor.binaryMessenger)
        faces = MlKitFaceDetectionHandler(flutterEngine.dartExecutor.binaryMessenger)
        deviceRotation = DeviceRotationChannel(this, flutterEngine).also { it.resume() }
        photoLibrary = PhotoLibraryChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.camereon/photo_picker")
            .setMethodCallHandler { call, result ->
                if (call.method != "pick") result.notImplemented()
                else if (pendingPhotoPick != null) result.error("busy", "写真を選択中です", null)
                else {
                    pendingPhotoPick = result
                    try {
                        // 選んだ写真だけを読み取るため、システムの選択画面を使う。
                        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "image/*"
                        }, photoPickerRequestCode)
                    } catch (_: Exception) {
                        pendingPhotoPick = null
                        result.error("unavailable", "写真を開けませんでした", null)
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.camereon/app_info")
            .setMethodCallHandler { call, result ->
                if (call.method == "version") {
                    @Suppress("DEPRECATION")
                    val info = packageManager.getPackageInfo(packageName, 0)
                    result.success(mapOf(
                        "versionName" to (info.versionName ?: ""),
                        "versionCode" to info.longVersionCode.toString(),
                    ))
                } else {
                    result.notImplemented()
                }
            }
        // カメラ権限を「今後表示しない」で拒否された場合に、アプリの設定画面へ案内する
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.camereon/app_settings")
            .setMethodCallHandler { call, result ->
                if (call.method == "open") {
                    val intent = Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null),
                    )
                    startActivity(intent)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.camereon/photo_share")
            .setMethodCallHandler { call, result ->
                val uri = lastSavedUri
                if (uri == null || call.method !in setOf("share", "open")) {
                    if (call.method in setOf("share", "open")) result.success(false) else result.notImplemented()
                    return@setMethodCallHandler
                }
                val intent = if (call.method == "share") {
                    Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                        type = "image/jpeg"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        clipData = ClipData.newRawUri("", uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }, null)
                } else {
                    Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "image/jpeg")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                }
                result.success(try {
                    startActivity(intent)
                    true
                } catch (_: ActivityNotFoundException) {
                    false
                })
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.camereon/photo_saver")
            .setMethodCallHandler { call, result ->
                if (call.method != "save") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null || !isJpeg(bytes) || saveInProgress) {
                    result.success("failed")
                    return@setMethodCallHandler
                }

                saveInProgress = true
                saveToGallery(bytes, result)
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        photoLibrary?.onPermissionResult(requestCode)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != photoPickerRequestCode) return
        val result = pendingPhotoPick ?: return
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            pendingPhotoPick = null
            result.success(null)
            return
        }
        Thread {
            try {
                val bytes = requireNotNull(contentResolver.openInputStream(uri)).use { stream ->
                    // サイズが不明な写真でも転送量とメモリ使用量を制限する。
                    val output = java.io.ByteArrayOutputStream()
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val count = stream.read(buffer)
                        if (count < 0) break
                        check(output.size() + count <= 32 * 1024 * 1024)
                        output.write(buffer, 0, count)
                    }
                    output.toByteArray()
                }
                runOnUiThread {
                    if (pendingPhotoPick === result) {
                        pendingPhotoPick = null
                        result.success(bytes)
                    }
                }
            } catch (_: Exception) {
                runOnUiThread {
                    if (pendingPhotoPick === result) {
                        pendingPhotoPick = null
                        result.error("failed", "写真を開けませんでした", null)
                    }
                }
            }
        }.start()
    }

    override fun onResume() {
        super.onResume()
        deviceRotation?.resume()
    }

    override fun onPause() {
        deviceRotation?.pause()
        super.onPause()
    }

    override fun onDestroy() {
        japaneseOcr?.close()
        japaneseOcr = null
        faces?.close()
        faces = null
        deviceRotation?.close()
        deviceRotation = null
        photoLibrary?.close()
        photoLibrary = null
        pendingPhotoPick?.success(null)
        pendingPhotoPick = null
        super.onDestroy()
    }

    private fun isJpeg(bytes: ByteArray): Boolean {
        if (bytes.size < 4 || bytes[0] != 0xff.toByte() || bytes[1] != 0xd8.toByte() ||
            bytes[bytes.size - 2] != 0xff.toByte() || bytes.last() != 0xd9.toByte()
        ) return false
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        return options.outWidth > 0 && options.outHeight > 0 && options.outMimeType == "image/jpeg"
    }

    private fun saveToGallery(bytes: ByteArray, result: MethodChannel.Result) {
        Thread {
            var saved: Uri? = null
            val status = try {
                saved = insertImage(bytes)
                "saved"
            } catch (_: SecurityException) {
                "permissionDenied"
            } catch (_: Exception) {
                "failed"
            }
            runOnUiThread {
                if (saved != null) lastSavedUri = saved
                finishSave(result, status)
            }
        }.start()
    }

    private fun insertImage(bytes: ByteArray): Uri {
        val fileName = "camereon_${UUID.randomUUID()}.jpg"
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
            put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
            put(
                MediaStore.Images.Media.RELATIVE_PATH,
                "${Environment.DIRECTORY_PICTURES}/camereon",
            )
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }

        val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri = contentResolver.insert(collection, values)
            ?: throw IllegalStateException("Could not create gallery entry")
        try {
            val output = contentResolver.openOutputStream(uri)
                ?: throw IllegalStateException("Could not open gallery entry")
            output.use { it.write(bytes) }
            val published = contentResolver.update(
                uri,
                ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) },
                null,
                null,
            )
            check(published == 1) { "Could not publish gallery entry" }
        } catch (error: Exception) {
            try {
                contentResolver.delete(uri, null, null)
            } catch (_: Exception) {
                // 後始末に失敗しても元の例外を伝える。
            }
            throw error
        }
        return uri
    }

    private fun finishSave(result: MethodChannel.Result, status: String) {
        saveInProgress = false
        result.success(status)
    }
}

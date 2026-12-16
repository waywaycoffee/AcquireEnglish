package com.acquire.english

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.graphics.Bitmap
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Bundle
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.DocumentsContract
import android.provider.Settings
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import androidx.core.content.FileProvider
import androidx.documentfile.provider.DocumentFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Locale
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.ceil

class MainActivity : FlutterActivity(), MethodChannel.MethodCallHandler {
    private var battleSounds: BattleSounds? = null
    private var miaPcmAudio: MiaPcmAudio? = null
    private lateinit var importPickerChannel: MethodChannel
    private lateinit var nativeTtsChannel: MethodChannel
    private lateinit var audioToolsChannel: MethodChannel
    private lateinit var orientationChannel: MethodChannel
    private lateinit var subtitleOverlayChannel: MethodChannel
    private lateinit var ocrAssetsChannel: MethodChannel
    private lateinit var microReviewIslandChannel: MethodChannel
    private var ocrAssetPathRegistered: Boolean = false
    private val subtitleFloatingBall: SubtitleFloatingBall
        get() = SubtitleFloatingBall.get(this)
    private var pendingResult: MethodChannel.Result? = null
    private var pendingExtensions: Set<String> = emptySet()
    private var pendingTitle: String = ""
    private var pendingCopyFiles: Boolean = true
    private val mainHandler = Handler(Looper.getMainLooper())
    private var nativeTts: TextToSpeech? = null
    private var nativeTtsEngine: String = ""
    private var nativeTtsInitializing: Boolean = false
    private var nativeTtsReady: Boolean = false
    private val pendingTtsRequests = ArrayDeque<NativeTtsRequest>()
    private var activeTtsResult: MethodChannel.Result? = null
    private var activeTtsUtteranceId: String? = null
    private val pronunciationExtractionRequests =
        ConcurrentHashMap<String, AtomicBoolean>()
    /// Fullscreen video sets this true; otherwise every resume forces portrait.
    private var allowLandscapeFullscreen: Boolean = false

    override fun getCachedEngineId(): String? {
        return if (FlutterEngineCache.getInstance()
                .get(AcquireEnglishApplication.ENGINE_ID) != null
        ) {
            AcquireEnglishApplication.ENGINE_ID
        } else {
            null
        }
    }

    override fun shouldDestroyEngineWithHost(): Boolean {
        return false
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Hard default: portrait. Fullscreen video may temporarily request landscape.
        allowLandscapeFullscreen = false
        requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        super.onCreate(savedInstanceState)
    }

    override fun onStart() {
        super.onStart()
        miaPcmAudio?.onStart()
    }

    override fun onStop() {
        miaPcmAudio?.onStop()
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        isActivityResumed = true
        applyLockedOrientation()
        // Foreground: hide SYSTEM_ALERT_WINDOW pills (in-app FAB owns UI).
        // Do NOT clear user dismissal here — × should stay hidden until the
        // user explicitly re-enables the ball from the App.
        mainHandler.post {
            subtitleFloatingBall.hide()
        }
    }

    override fun onPause() {
        isActivityResumed = false
        super.onPause()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            applyLockedOrientation()
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (!allowLandscapeFullscreen &&
            newConfig.orientation == Configuration.ORIENTATION_LANDSCAPE
        ) {
            // HyperOS may still flip to landscape briefly; yank it back.
            requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
        applyLockedOrientation()
    }

    private fun applyLockedOrientation() {
        val target = if (allowLandscapeFullscreen) {
            ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        } else {
            ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
        if (requestedOrientation != target) {
            requestedOrientation = target
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        battleSounds?.dispose()
        battleSounds = BattleSounds(flutterEngine.dartExecutor.binaryMessenger)
        miaPcmAudio?.dispose()
        miaPcmAudio = MiaPcmAudio(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        importPickerChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.shadowing.english/import_picker",
        )
        importPickerChannel.setMethodCallHandler(this)
        nativeTtsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.shadowing.english/native_tts",
        )
        nativeTtsChannel.setMethodCallHandler(this)
        audioToolsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.shadowing.english/audio_tools",
        )
        audioToolsChannel.setMethodCallHandler(this)
        orientationChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.acquire.english/orientation",
        )
        orientationChannel.setMethodCallHandler(this)
        subtitleOverlayChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.acquire.english/subtitle_overlay",
        )
        subtitleOverlayChannel.setMethodCallHandler(this)
        ocrAssetsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.acquire.english/ocr_assets",
        )
        ocrAssetsChannel.setMethodCallHandler(this)
        microReviewIslandChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.acquire.english/micro_review_island",
        )
        microReviewIslandChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start", "update" -> {
                    val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                    MicroReviewIslandNotifier.showOrUpdate(
                        this,
                        word = args["word"] as? String ?: "",
                        gloss = args["gloss"] as? String ?: "",
                        remainingSec = (args["remainingSec"] as? Number)?.toInt() ?: 0,
                        ratedCount = (args["ratedCount"] as? Number)?.toInt() ?: 0,
                        total = (args["total"] as? Number)?.toInt() ?: 0,
                        endsAtMs = (args["endsAtMs"] as? Number)?.toLong()
                            ?: (System.currentTimeMillis() + 5 * 60_000L),
                    )
                    result.success(true)
                }
                "end" -> {
                    MicroReviewIslandNotifier.cancel(this)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        MicroReviewIslandNotifier.setActionCallback { action ->
            mainHandler.post {
                microReviewIslandChannel.invokeMethod(
                    "action",
                    mapOf("action" to action),
                )
            }
        }
        MicroReviewIslandNotifier.ensureReceiver(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickDirectoryFiles" -> handlePickDirectoryFiles(call, result)
            "copyPickedFile" -> handleCopyPickedFile(call, result)
            "speak" -> handleNativeTtsSpeak(call, result)
            "stop" -> handleNativeTtsStop(result)
            "getEngines" -> handleNativeTtsGetEngines(result)
            "getVoices" -> handleNativeTtsGetVoices(call, result)
            "splitAudio" -> handleSplitAudio(call, result)
            "extractPronunciationAudio" -> handlePronunciationAudioExtraction(call, result)
            "cancelPronunciationAudioExtraction" -> handleCancelPronunciationAudioExtraction(call, result)
            "exportDubbedVideo" -> handleExportDubbedVideo(call, result)
            "shareVideoToMoments" -> handleShareVideoToMoments(call, result)
            "captureFrameAt" -> handleCaptureFrameAt(call, result)
            "setOrientation" -> handleSetOrientation(call, result)
            "isOcrAssetPackReady" -> result.success(isOcrAssetPackReady())
            "installOcrAssetPack" -> handleInstallOcrAssetPack(call, result)
            "canDrawOverlays" -> result.success(subtitleFloatingBall.canDrawOverlays())
            "openOverlaySettings" -> {
                subtitleFloatingBall.openOverlaySettings()
                result.success(true)
            }
            "showSubtitleBall" -> {
                val progress = call.argument<Double>("progress") ?: 0.08
                val label = call.argument<String>("label") ?: "补字幕"
                mainHandler.post {
                    subtitleFloatingBall.show(progress, label)
                    result.success(subtitleFloatingBall.isShowing)
                }
            }
            "updateSubtitleBall" -> {
                val progress = call.argument<Double>("progress") ?: 0.08
                val label = call.argument<String>("label") ?: "补字幕"
                mainHandler.post {
                    subtitleFloatingBall.update(progress, label)
                    result.success(subtitleFloatingBall.isShowing)
                }
            }
            "hideSubtitleBall" -> {
                mainHandler.post {
                    subtitleFloatingBall.hide()
                    result.success(true)
                }
            }
            "isSubtitleBallDismissed" -> {
                result.success(subtitleFloatingBall.isUserDismissed)
            }
            "setSubtitleBallDismissed" -> {
                val dismissed = call.argument<Boolean>("dismissed") ?: true
                mainHandler.post {
                    subtitleFloatingBall.setUserDismissed(dismissed)
                    result.success(subtitleFloatingBall.isUserDismissed)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun ocrModelsRoot(): File {
        return File(filesDir, "ocr_asset_pack")
    }

    private fun isOcrAssetPackReady(): Boolean {
        val marker = File(ocrModelsRoot(), "mlkit-google-ocr-models/.ae_ready")
        if (!marker.exists()) {
            return false
        }
        return registerOcrAssetPath(ocrModelsRoot())
    }

    private fun registerOcrAssetPath(packDir: File): Boolean {
        val models = File(packDir, "mlkit-google-ocr-models")
        if (!models.isDirectory) {
            return false
        }
        if (ocrAssetPathRegistered) {
            return true
        }
        return try {
            val method = android.content.res.AssetManager::class.java
                .getDeclaredMethod("addAssetPath", String::class.java)
            method.isAccessible = true
            val cookie = method.invoke(assets, packDir.absolutePath) as? Int ?: 0
            ocrAssetPathRegistered = cookie != 0
            ocrAssetPathRegistered
        } catch (_: Exception) {
            false
        }
    }

    private fun handleInstallOcrAssetPack(call: MethodCall, result: MethodChannel.Result) {
        val zipPath = call.argument<String>("zipPath")?.trim().orEmpty()
        val destDir = call.argument<String>("destDir")?.trim().orEmpty()
            .ifEmpty { ocrModelsRoot().absolutePath }
        if (zipPath.isEmpty()) {
            result.error("bad_args", "zipPath is required", null)
            return
        }
        Thread {
            try {
                val zip = File(zipPath)
                require(zip.exists() && zip.length() > 1024L) { "ocr zip missing" }
                val pack = File(destDir)
                if (!pack.exists() && !pack.mkdirs()) {
                    error("unable to create ocr pack dir")
                }
                val modelsDir = File(pack, "mlkit-google-ocr-models")
                if (modelsDir.exists()) {
                    modelsDir.deleteRecursively()
                }
                unzipTo(zip, pack)
                require(modelsDir.isDirectory) { "ocr models folder missing after unzip" }
                val marker = File(modelsDir, ".ae_ready")
                marker.writeText(System.currentTimeMillis().toString())
                val ok = registerOcrAssetPath(pack)
                require(ok) { "failed to register ocr asset path" }
                postResult(
                    result,
                    mapOf(
                        "ok" to true,
                        "path" to pack.absolutePath,
                        "bytes" to zip.length(),
                    ),
                )
            } catch (exception: Exception) {
                Handler(Looper.getMainLooper()).post {
                    result.error(
                        "ocr_asset_install_failed",
                        exception.message,
                        null,
                    )
                }
            }
        }.start()
    }

    private fun unzipTo(zipFile: File, destDir: File) {
        java.util.zip.ZipInputStream(zipFile.inputStream().buffered()).use { zis ->
            var entry = zis.nextEntry
            val buffer = ByteArray(64 * 1024)
            while (entry != null) {
                val outFile = File(destDir, entry.name)
                val canonicalDest = destDir.canonicalPath
                val canonicalOut = outFile.canonicalPath
                require(canonicalOut.startsWith(canonicalDest + File.separator) || canonicalOut == canonicalDest) {
                    "zip path traversal: ${entry.name}"
                }
                if (entry.isDirectory) {
                    outFile.mkdirs()
                } else {
                    outFile.parentFile?.mkdirs()
                    FileOutputStream(outFile).use { output ->
                        while (true) {
                            val read = zis.read(buffer)
                            if (read <= 0) break
                            output.write(buffer, 0, read)
                        }
                    }
                }
                zis.closeEntry()
                entry = zis.nextEntry
            }
        }
    }

    private fun handleSetOrientation(call: MethodCall, result: MethodChannel.Result) {
        val mode = call.argument<String>("mode")?.trim().orEmpty()
        mainHandler.post {
            allowLandscapeFullscreen = mode == "landscape"
            applyLockedOrientation()
            result.success(true)
        }
    }

    private fun handlePickDirectoryFiles(call: MethodCall, result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("busy", "Another import picker request is running.", null)
            return
        }

        @Suppress("UNCHECKED_CAST")
        val extensions = (call.argument<List<String>>("extensions") ?: emptyList())
            .map { it.lowercase(Locale.US) }
            .toSet()
        pendingExtensions = extensions
        pendingTitle = call.argument<String>("title") ?: "导入目录"
        pendingCopyFiles = call.argument<Boolean>("copyFiles") ?: true
        pendingResult = result

        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
        startActivityForResult(intent, REQUEST_PICK_DIRECTORY)
    }

    private fun handleCopyPickedFile(call: MethodCall, result: MethodChannel.Result) {
        val sourceUri = call.argument<String>("sourceUri")
        val destinationName = call.argument<String>("destinationName")
        if (sourceUri.isNullOrEmpty() || destinationName.isNullOrEmpty()) {
            result.error("bad_args", "sourceUri and destinationName are required.", null)
            return
        }

        Thread {
            try {
                val copied = copyPickedFileToManagedStorage(
                    Uri.parse(sourceUri),
                    destinationName,
                )
                postResult(result, copied)
            } catch (exception: Exception) {
                postError(result, exception)
            }
        }.start()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_PICK_DIRECTORY) {
          return
        }

        val result = pendingResult
        pendingResult = null
        if (result == null) {
            return
        }
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            result.success(null)
            return
        }

        val uri = data.data!!
        val takeFlags = data.flags and
            (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        contentResolver.takePersistableUriPermission(uri, takeFlags)

        Thread {
            try {
                val tree = DocumentFile.fromTreeUri(this, uri)
                if (tree == null || !tree.isDirectory) {
                    postResult(result, null)
                    return@Thread
                }

                val importId = UUID.randomUUID().toString()
                val targetRoot = File(managedImportBaseDir(), importId)
                ensureDirectoryExists(targetRoot, "imported sources root")

                val copiedFiles = mutableListOf<String>()
                val sourceUris = mutableMapOf<String, String>()
                collectAndCopyFiles(
                    node = tree,
                    root = tree,
                    allowedExtensions = pendingExtensions,
                    targetRoot = targetRoot,
                    copyFiles = pendingCopyFiles,
                    out = copiedFiles,
                    sourceUris = sourceUris,
                )

                val folderName = tree.name ?: pendingTitle
                val label = "$folderName（${copiedFiles.size} 个文件）"
                postResult(
                    result,
                    mapOf(
                        "folderName" to folderName,
                        "label" to label,
                        "files" to copiedFiles,
                        "sourceUris" to sourceUris,
                    ),
                )
            } catch (exception: Exception) {
                postError(result, exception)
            }
        }.start()
    }

    private fun collectAndCopyFiles(
        node: DocumentFile,
        root: DocumentFile,
        allowedExtensions: Set<String>,
        targetRoot: File,
        copyFiles: Boolean,
        out: MutableList<String>,
        sourceUris: MutableMap<String, String>,
    ) {
        if (node.isDirectory) {
            node.listFiles().forEach { child ->
                collectAndCopyFiles(
                    child,
                    root,
                    allowedExtensions,
                    targetRoot,
                    copyFiles,
                    out,
                    sourceUris,
                )
            }
            return
        }
        if (!node.isFile) {
            return
        }

        val name = node.name ?: return
        val extension = name.substringAfterLast('.', "").lowercase(Locale.US)
        if (extension.isEmpty() || !allowedExtensions.contains(extension)) {
            return
        }

        val relativePath = relativePath(root.uri, node.uri)
        val destination = File(targetRoot, sanitizeRelativePath(relativePath))
        destination.parentFile?.let { parent ->
            ensureDirectoryExists(parent, "picked directory copy parent")
        }
        if (copyFiles) {
            copyUriToFile(node.uri, destination)
        } else if (!destination.exists()) {
            destination.createNewFile()
            sourceUris[destination.absolutePath] = node.uri.toString()
        }
        out.add(destination.absolutePath)
    }

    private fun copyPickedFileToManagedStorage(sourceUri: Uri, destinationName: String): String {
        val targetRoot = File(
            managedImportBaseDir(),
            "confirmed_imports/${UUID.randomUUID()}",
        )
        ensureDirectoryExists(targetRoot, "confirmed import root")
        val destination = File(targetRoot, sanitizeFileName(destinationName))
        destination.parentFile?.let { parent ->
            ensureDirectoryExists(parent, "confirmed import parent")
        }
        copyUriToFile(sourceUri, destination)
        return destination.absolutePath
    }

    private fun managedImportBaseDir(): File {
        val externalFilesDir = getExternalFilesDir(null)
        val root = externalFilesDir ?: filesDir
        return File(root, "imported_sources")
    }

    private fun relativePath(rootUri: Uri, fileUri: Uri): String {
        val rootId = DocumentsContract.getDocumentId(rootUri)
        val fileId = DocumentsContract.getDocumentId(fileUri)
        return fileId.removePrefix("$rootId/")
    }

    private fun sanitizeRelativePath(value: String): String {
        return value
            .replace("..", "_")
            .replace("\\", "/")
            .trimStart('/')
    }

    private fun sanitizeFileName(value: String): String {
        return value
            .replace("/", "_")
            .replace("\\", "_")
            .replace("..", "_")
    }

    private fun copyUriToFile(uri: Uri, destination: File) {
        destination.parentFile?.let { parent ->
            ensureDirectoryExists(parent, "copy destination parent")
        }
        contentResolver.openInputStream(uri).use { inputStream ->
            FileOutputStream(destination).use { outputStream ->
                copyStream(inputStream, outputStream)
            }
        }
    }

    private fun ensureDirectoryExists(directory: File, label: String) {
        if (directory.exists()) {
            require(directory.isDirectory) {
                "$label exists but is not a directory: ${directory.absolutePath}"
            }
            return
        }
        check(directory.mkdirs()) {
            "failed to create $label: ${directory.absolutePath}"
        }
    }

    private fun copyStream(inputStream: InputStream?, outputStream: OutputStream) {
        requireNotNull(inputStream)
        val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
        while (true) {
            val count = inputStream.read(buffer)
            if (count < 0) {
                break
            }
            outputStream.write(buffer, 0, count)
        }
        outputStream.flush()
    }

    private fun postResult(result: MethodChannel.Result, value: Any?) {
        Handler(Looper.getMainLooper()).post {
            result.success(value)
        }
    }

    private fun postError(result: MethodChannel.Result, throwable: Throwable) {
        Handler(Looper.getMainLooper()).post {
            result.error("import_picker_failed", throwable.message, null)
        }
    }

    private fun handleNativeTtsSpeak(call: MethodCall, result: MethodChannel.Result) {
        val text = call.argument<String>("text")?.trim()
        if (text.isNullOrEmpty()) {
            result.success(true)
            return
        }

        mainHandler.post {
            pendingTtsRequests.addLast(
                NativeTtsRequest(
                    text = text,
                    renderPath = call.argument<String>("renderPath"),
                    language = call.argument<String>("language") ?: "en-US",
                    engine = call.argument<String>("engine")?.trim().orEmpty(),
                    voice = call.argument<String>("voice")?.trim().orEmpty(),
                    rate = call.argument<Double>("rate")?.toFloat() ?: 0.75f,
                    result = result,
                ),
            )
            drainNativeTtsRequests()
        }
    }

    private fun handleNativeTtsStop(result: MethodChannel.Result) {
        mainHandler.post {
            activeTtsResult?.success(true)
            activeTtsResult = null
            activeTtsUtteranceId = null
            while (pendingTtsRequests.isNotEmpty()) {
                pendingTtsRequests.removeFirst().result.success(true)
            }
            nativeTts?.stop()
            result.success(true)
        }
    }

    private fun handleNativeTtsGetEngines(result: MethodChannel.Result) {
        val defaultEngine = systemDefaultTtsEngine().orEmpty()
        val engines = installedTtsEngines().map { engine ->
            mapOf(
                "id" to engine.serviceInfo.packageName,
                "label" to engine.loadLabel(packageManager).toString(),
                "isDefault" to (engine.serviceInfo.packageName == defaultEngine),
            )
        }
        result.success(
            mapOf(
                "defaultEngine" to defaultEngine,
                "engines" to engines,
            ),
        )
    }

    private fun handleNativeTtsGetVoices(call: MethodCall, result: MethodChannel.Result) {
        val engine = resolveTtsEngine(call.argument<String>("engine")?.trim().orEmpty())
        if (engine == null) {
            result.success(mapOf("voices" to emptyList<Map<String, String>>()))
            return
        }
        var tts: TextToSpeech? = null
        tts = TextToSpeech(this, { status ->
            val voices = if (status == TextToSpeech.SUCCESS) {
                tts?.voices
                    ?.asSequence()
                    ?.filter { it.locale.language == "en" }
                    ?.filter { !it.features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) }
                    ?.sortedWith(
                        compareByDescending<android.speech.tts.Voice> { it.quality }
                            .thenBy { it.latency },
                    )
                    ?.map { voice ->
                        mapOf(
                            "id" to voice.name,
                            "label" to "${voice.locale.getDisplayName(Locale.SIMPLIFIED_CHINESE)} · ${voiceQualityLabel(voice.quality)} · ${voice.name}",
                        )
                    }
                    ?.toList()
                    ?: emptyList()
            } else {
                emptyList()
            }
            tts?.shutdown()
            result.success(mapOf("voices" to voices))
        }, engine)
    }

    private fun handleSplitAudio(call: MethodCall, result: MethodChannel.Result) {
        val sourcePath = call.argument<String>("sourcePath")
        val chunkMs = call.argument<Int>("chunkMs") ?: 58000
        if (sourcePath.isNullOrEmpty()) {
            result.error("bad_args", "sourcePath is required.", null)
            return
        }
        Thread {
            try {
                postResult(result, splitAudio(sourcePath, chunkMs))
            } catch (exception: Exception) {
                postError(result, exception)
            }
        }.start()
    }

    private fun handleCaptureFrameAt(call: MethodCall, result: MethodChannel.Result) {
        val sourcePath = call.argument<String>("sourcePath")
        val positionMs = call.argument<Number>("positionMs")?.toLong() ?: 0L
        if (sourcePath.isNullOrEmpty()) {
            result.error("bad_args", "sourcePath is required.", null)
            return
        }
        Thread {
            val retriever = MediaMetadataRetriever()
            try {
                val source = File(sourcePath)
                require(source.exists()) { "video file not found" }
                retriever.setDataSource(source.absolutePath)
                val frame = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                    retriever.getFrameAtTime(
                        positionMs * 1000L,
                        MediaMetadataRetriever.OPTION_CLOSEST,
                    )
                } else {
                    @Suppress("DEPRECATION")
                    retriever.getFrameAtTime(
                        positionMs * 1000L,
                        MediaMetadataRetriever.OPTION_CLOSEST,
                    )
                }
                require(frame != null) { "unable to capture frame" }
                val stream = ByteArrayOutputStream()
                frame.compress(Bitmap.CompressFormat.JPEG, 85, stream)
                frame.recycle()
                postResult(result, stream.toByteArray())
            } catch (exception: Exception) {
                postError(result, exception)
            } finally {
                try {
                    retriever.release()
                } catch (_: Exception) {
                }
            }
        }.start()
    }

    private fun handlePronunciationAudioExtraction(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val requestId = call.argument<String>("requestId")
        val sourcePath = call.argument<String>("sourcePath")
        val startMs = call.argument<Int>("startMs")
        val endMs = call.argument<Int>("endMs")
        if (requestId.isNullOrBlank() || sourcePath.isNullOrBlank() ||
            startMs == null || endMs == null || startMs < 0 || endMs <= startMs ||
            endMs - startMs > MAX_PRONUNCIATION_SEGMENT_MS
        ) {
            result.error("bad_args", "Invalid pronunciation audio range.", null)
            return
        }
        val cancelled = AtomicBoolean(false)
        pronunciationExtractionRequests[requestId] = cancelled
        Thread {
            val outputDir = File(cacheDir, "pronunciation_$requestId")
            try {
                val path = extractPronunciationAudio(
                    sourcePath = sourcePath,
                    startMs = startMs,
                    endMs = endMs,
                    outputDir = outputDir,
                    cancelled = cancelled,
                )
                if (cancelled.get()) {
                    outputDir.deleteRecursively()
                    postResult(result, null)
                } else {
                    postResult(result, path)
                }
            } catch (exception: Exception) {
                outputDir.deleteRecursively()
                if (cancelled.get()) {
                    postResult(result, null)
                } else {
                    Handler(Looper.getMainLooper()).post {
                        result.error(
                            "pronunciation_extract_failed",
                            "Unable to extract this video segment.",
                            null,
                        )
                    }
                }
            } finally {
                pronunciationExtractionRequests.remove(requestId, cancelled)
            }
        }.start()
    }

    private fun handleCancelPronunciationAudioExtraction(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val requestId = call.argument<String>("requestId")
        val cancelled = requestId?.let(pronunciationExtractionRequests::get)
        cancelled?.set(true)
        postResult(result, cancelled != null)
    }

    private fun handleShareVideoToMoments(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")?.trim().orEmpty()
        val title = call.argument<String>("title")?.trim().orEmpty().ifEmpty { "我的配音练习" }
        if (path.isEmpty()) {
            result.error("bad_args", "path is required", null)
            return
        }
        val file = File(path)
        if (!file.exists()) {
            result.error("missing_file", "share file not found", null)
            return
        }
        try {
            val uri = FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.fileprovider",
                file,
            )
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "video/*"
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_TEXT, title)
                putExtra("Kdescription", title)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                component = ComponentName(
                    "com.tencent.mm",
                    "com.tencent.mm.ui.tools.ShareToTimeLineUI",
                )
            }
            // Grant WeChat read access explicitly.
            grantUriPermission(
                "com.tencent.mm",
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION,
            )
            startActivity(intent)
            result.success(true)
        } catch (exception: Exception) {
            try {
                val uri = FileProvider.getUriForFile(
                    this,
                    "${applicationContext.packageName}.fileprovider",
                    file,
                )
                val fallback = Intent(Intent.ACTION_SEND).apply {
                    type = "video/*"
                    putExtra(Intent.EXTRA_STREAM, uri)
                    putExtra(Intent.EXTRA_TEXT, title)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    setPackage("com.tencent.mm")
                }
                startActivity(Intent.createChooser(fallback, title))
                result.success(true)
            } catch (inner: Exception) {
                postError(result, inner)
            }
        }
    }

    private fun handleExportDubbedVideo(call: MethodCall, result: MethodChannel.Result) {
        val sourcePath = call.argument<String>("sourcePath")
        val outputPath = call.argument<String>("outputPath")
        val startMs = call.argument<Int>("startMs")
        val endMs = call.argument<Int>("endMs")
        val accompanimentPath = call.argument<String>("accompanimentPath")
        val rawTakes = call.argument<List<Map<String, Any?>>>("takes")
        if (sourcePath.isNullOrBlank() || outputPath.isNullOrBlank() ||
            startMs == null || endMs == null || endMs <= startMs || rawTakes == null
        ) {
            result.error("bad_args", "Invalid dubbed export args.", null)
            return
        }
        Thread {
            try {
                val takes = rawTakes.mapNotNull { row ->
                    val s = (row["startMs"] as? Number)?.toInt() ?: return@mapNotNull null
                    val e = (row["endMs"] as? Number)?.toInt() ?: return@mapNotNull null
                    val wav = row["wavPath"] as? String ?: return@mapNotNull null
                    DubVideoExporter.Take(startMs = s, endMs = e, wavPath = wav)
                }
                val path = DubVideoExporter.export(
                    sourcePath = sourcePath,
                    outputPath = outputPath,
                    startMs = startMs,
                    endMs = endMs,
                    takes = takes,
                    accompanimentPath = accompanimentPath,
                )
                postResult(result, path)
            } catch (exception: Exception) {
                postError(result, exception)
            }
        }.start()
    }

    private fun extractPronunciationAudio(
        sourcePath: String,
        startMs: Int,
        endMs: Int,
        outputDir: File,
        cancelled: AtomicBoolean,
    ): String {
        val source = File(sourcePath)
        require(source.exists())
        ensureDirectoryExists(outputDir, "pronunciation audio output directory")
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        val output = File(outputDir, "reference.wav")
        var writer: WavChunkWriter? = null
        try {
            extractor.setDataSource(source.absolutePath)
            val audioTrackIndex = (0 until extractor.trackCount).firstOrNull { index ->
                extractor.getTrackFormat(index).getString(MediaFormat.KEY_MIME)
                    ?.startsWith("audio/") == true
            } ?: error("no audio track found")
            val sourceFormat = extractor.getTrackFormat(audioTrackIndex)
            val mime = sourceFormat.getString(MediaFormat.KEY_MIME)
                ?: error("missing audio mime")
            extractor.selectTrack(audioTrackIndex)
            val startUs = startMs.toLong() * 1000L
            val endUs = endMs.toLong() * 1000L
            extractor.seekTo(maxOf(0L, startUs - MAX_PRONUNCIATION_PREROLL_US), MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            if (extractor.sampleTime >= 0L && startUs - extractor.sampleTime > MAX_PRONUNCIATION_PREROLL_US) {
                error("no nearby key frame")
            }
            val decoder = MediaCodec.createDecoderByType(mime)
            codec = decoder
            decoder.configure(sourceFormat, null, null, 0)
            decoder.start()

            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var pcm16OutputVerified = Build.VERSION.SDK_INT < Build.VERSION_CODES.N
            val extractionDeadlineMs =
                SystemClock.elapsedRealtime() + MAX_PRONUNCIATION_EXTRACTION_TIMEOUT_MS
            var sampleRate = sourceFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channelCount = if (sourceFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                sourceFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            } else {
                1
            }.coerceAtLeast(1)
            writer = WavChunkWriter(output)

            while (!outputDone && !cancelled.get()) {
                check(SystemClock.elapsedRealtime() < extractionDeadlineMs) {
                    "pronunciation extraction timed out"
                }
                if (!inputDone) {
                    val inputIndex = decoder.dequeueInputBuffer(10_000)
                    if (inputIndex >= 0) {
                        val inputBuffer = decoder.getInputBuffer(inputIndex)!!
                        inputBuffer.clear()
                        val sampleTimeUs = extractor.sampleTime
                        val sampleSize = if (sampleTimeUs >= 0L && sampleTimeUs <= endUs) {
                            extractor.readSampleData(inputBuffer, 0)
                        } else {
                            -1
                        }
                        if (sampleSize < 0) {
                            decoder.queueInputBuffer(
                                inputIndex,
                                0,
                                0,
                                endUs,
                                MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                            )
                            inputDone = true
                        } else {
                            decoder.queueInputBuffer(inputIndex, 0, sampleSize, sampleTimeUs, 0)
                            extractor.advance()
                        }
                    }
                }

                val outputIndex = decoder.dequeueOutputBuffer(info, 10_000)
                when {
                    outputIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val format = decoder.outputFormat
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                            val encoding = format.getInteger(MediaFormat.KEY_PCM_ENCODING)
                            require(encoding == AudioFormat.ENCODING_PCM_16BIT) {
                                "unsupported decoder PCM encoding"
                            }
                            pcm16OutputVerified = true
                        }
                        sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        channelCount = if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        } else {
                            channelCount
                        }.coerceAtLeast(1)
                    }
                    outputIndex >= 0 -> {
                        check(pcm16OutputVerified) {
                            "decoder PCM encoding was not verified"
                        }
                        val outputBuffer = decoder.getOutputBuffer(outputIndex)!!
                        if (info.size > 0 && info.presentationTimeUs < endUs) {
                            outputBuffer.position(info.offset)
                            outputBuffer.limit(info.offset + info.size)
                            val bytesPerFrame = 2 * channelCount
                            val pcm = outputBuffer.slice().order(ByteOrder.LITTLE_ENDIAN)
                            val frames = pcm.remaining() / bytesPerFrame
                            val startFrame = ceil(
                                ((startUs - info.presentationTimeUs).toDouble() * sampleRate) / 1_000_000.0,
                            ).toInt().coerceIn(0, frames)
                            val endFrame = ceil(
                                ((endUs - info.presentationTimeUs).toDouble() * sampleRate) / 1_000_000.0,
                            ).toInt().coerceIn(0, frames)
                            if (endFrame > startFrame) {
                                val bounded = pcm.duplicate().order(ByteOrder.LITTLE_ENDIAN)
                                bounded.position(startFrame * bytesPerFrame)
                                bounded.limit(endFrame * bytesPerFrame)
                                writer.writePcm(
                                    pcm = bounded.slice().order(ByteOrder.LITTLE_ENDIAN),
                                    inputSampleRate = sampleRate,
                                    inputChannelCount = channelCount,
                                )
                            }
                        }
                        if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0 ||
                            info.presentationTimeUs >= endUs
                        ) {
                            outputDone = true
                        }
                        decoder.releaseOutputBuffer(outputIndex, false)
                    }
                }
            }
            if (cancelled.get()) {
                outputDir.deleteRecursively()
                error("cancelled")
            }
            writer.close()
            writer = null
            require(output.exists() && output.length() > WAV_HEADER_BYTES) {
                "empty pronunciation audio segment"
            }
            return output.absolutePath
        } catch (exception: Exception) {
            try {
                writer?.close()
            } catch (_: Exception) {}
            writer = null
            outputDir.deleteRecursively()
            throw exception
        } finally {
            try {
                writer?.close()
            } catch (_: Exception) {}
            try {
                codec?.stop()
            } catch (_: Exception) {}
            codec?.release()
            extractor.release()
        }
    }

    private fun splitAudio(sourcePath: String, chunkMs: Int): List<Map<String, Any>> {
        val source = File(sourcePath)
        require(source.exists()) { "source file does not exist: $sourcePath" }
        val extractor = MediaExtractor()
        extractor.setDataSource(source.absolutePath)
        val audioTrackIndex = (0 until extractor.trackCount).firstOrNull { index ->
            extractor.getTrackFormat(index).getString(MediaFormat.KEY_MIME)
                ?.startsWith("audio/") == true
        } ?: error("no audio track found")
        val sourceFormat = extractor.getTrackFormat(audioTrackIndex)
        extractor.selectTrack(audioTrackIndex)
        val mime = sourceFormat.getString(MediaFormat.KEY_MIME) ?: error("missing audio mime")
        val codec = MediaCodec.createDecoderByType(mime)
        codec.configure(sourceFormat, null, null, 0)
        codec.start()

        val outputDir = File(cacheDir, "cle_asr_${UUID.randomUUID()}")
        ensureDirectoryExists(outputDir, "ASR audio chunk directory")
        val chunkUs = chunkMs.toLong() * 1000L
        val info = MediaCodec.BufferInfo()
        val chunks = mutableListOf<Map<String, Any>>()

        var inputDone = false
        var outputDone = false
        var sampleRate = sourceFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var channelCount = if (sourceFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
            sourceFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        } else {
            1
        }.coerceAtLeast(1)
        var chunkIndex = 0
        var chunkStartUs = 0L
        var writer: WavChunkWriter? = null

        fun openWriter() {
            val output = File(outputDir, "chunk_${chunkIndex.toString().padStart(5, '0')}.wav")
            writer = WavChunkWriter(output)
            chunks.add(
                mapOf(
                    "path" to output.absolutePath,
                    "offsetMs" to (chunkStartUs / 1000L).toInt(),
                ),
            )
        }

        fun closeWriter() {
            writer?.close()
            writer = null
        }

        try {
            openWriter()
            while (!outputDone) {
                if (!inputDone) {
                    val inputIndex = codec.dequeueInputBuffer(10_000)
                    if (inputIndex >= 0) {
                        val inputBuffer = codec.getInputBuffer(inputIndex)!!
                        inputBuffer.clear()
                        val sampleSize = extractor.readSampleData(inputBuffer, 0)
                        if (sampleSize < 0) {
                            codec.queueInputBuffer(
                                inputIndex,
                                0,
                                0,
                                0L,
                                MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                            )
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(
                                inputIndex,
                                0,
                                sampleSize,
                                extractor.sampleTime.coerceAtLeast(0L),
                                0,
                            )
                            extractor.advance()
                        }
                    }
                }

                val outputIndex = codec.dequeueOutputBuffer(info, 10_000)
                when {
                    outputIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val outputFormat = codec.outputFormat
                        sampleRate = outputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        channelCount = if (outputFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            outputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        } else {
                            channelCount
                        }.coerceAtLeast(1)
                    }
                    outputIndex >= 0 -> {
                        val outputBuffer = codec.getOutputBuffer(outputIndex)!!
                        if (info.size > 0) {
                            outputBuffer.position(info.offset)
                            outputBuffer.limit(info.offset + info.size)
                            if (info.presentationTimeUs >= chunkStartUs + chunkUs) {
                                closeWriter()
                                chunkIndex += 1
                                chunkStartUs = (info.presentationTimeUs / chunkUs) * chunkUs
                                openWriter()
                            }
                            writer!!.writePcm(
                                pcm = outputBuffer.slice(),
                                inputSampleRate = sampleRate,
                                inputChannelCount = channelCount,
                            )
                        }
                        if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            outputDone = true
                        }
                        codec.releaseOutputBuffer(outputIndex, false)
                    }
                }
            }
        } catch (exception: Exception) {
            outputDir.deleteRecursively()
            throw exception
        } finally {
            closeWriter()
            codec.stop()
            codec.release()
            extractor.release()
        }

        val existingChunks = chunks.filter { chunk ->
            File(chunk["path"] as String).length() > 0L
        }
        if (existingChunks.isEmpty()) {
            outputDir.deleteRecursively()
            error("no audio chunks were created")
        }
        return existingChunks
    }

    private class WavChunkWriter(private val file: File) {
        private val stream = FileOutputStream(file)
        private var dataBytes = 0

        init {
            stream.write(ByteArray(WAV_HEADER_BYTES))
        }

        fun writePcm(pcm: ByteBuffer, inputSampleRate: Int, inputChannelCount: Int) {
            pcm.order(ByteOrder.LITTLE_ENDIAN)
            val inputFrames = pcm.remaining() / (2 * inputChannelCount)
            if (inputFrames <= 0) {
                return
            }
            val outputFrames = (inputFrames * WAV_SAMPLE_RATE) / inputSampleRate
            val output = ByteBuffer.allocate(outputFrames * 2).order(ByteOrder.LITTLE_ENDIAN)
            for (frame in 0 until outputFrames) {
                val sourceFrame = (frame * inputSampleRate) / WAV_SAMPLE_RATE
                var mixed = 0
                for (channel in 0 until inputChannelCount) {
                    mixed += pcm.getShort((sourceFrame * inputChannelCount + channel) * 2).toInt()
                }
                output.putShort((mixed / inputChannelCount).toShort())
            }
            val bytes = output.array()
            stream.write(bytes)
            dataBytes += bytes.size
        }

        fun close() {
            stream.close()
            RandomAccessFile(file, "rw").use { wav ->
                wav.seek(0)
                wav.write(wavHeader(dataBytes))
            }
        }

        private fun wavHeader(dataBytes: Int): ByteArray {
            val buffer = ByteBuffer.allocate(WAV_HEADER_BYTES).order(ByteOrder.LITTLE_ENDIAN)
            buffer.put("RIFF".toByteArray(Charsets.US_ASCII))
            buffer.putInt(36 + dataBytes)
            buffer.put("WAVE".toByteArray(Charsets.US_ASCII))
            buffer.put("fmt ".toByteArray(Charsets.US_ASCII))
            buffer.putInt(16)
            buffer.putShort(1)
            buffer.putShort(1)
            buffer.putInt(WAV_SAMPLE_RATE)
            buffer.putInt(WAV_SAMPLE_RATE * 2)
            buffer.putShort(2)
            buffer.putShort(16)
            buffer.put("data".toByteArray(Charsets.US_ASCII))
            buffer.putInt(dataBytes)
            return buffer.array()
        }
    }

    private fun ensureNativeTts() {
        if (nativeTts != null || nativeTtsInitializing) {
            return
        }
        val engine = resolveTtsEngine(pendingTtsRequests.firstOrNull()?.engine.orEmpty())
        if (engine == null) {
            failPendingTts("tts_unavailable", "No Android TTS engine is installed.")
            return
        }
        nativeTtsInitializing = true
        nativeTtsEngine = engine
        nativeTts = TextToSpeech(
            this,
            { status ->
                mainHandler.post {
                    nativeTtsInitializing = false
                    nativeTtsReady = status == TextToSpeech.SUCCESS
                    if (nativeTtsReady) {
                        nativeTts?.setOnUtteranceProgressListener(nativeTtsListener)
                        drainNativeTtsRequests()
                    } else {
                        nativeTts?.shutdown()
                        nativeTts = null
                        nativeTtsEngine = ""
                        failPendingTts(
                            "tts_init_failed",
                            "Failed to initialize Android TTS.",
                        )
                    }
                }
            },
            engine,
        )
    }

    private fun installedTtsEngines() = packageManager.queryIntentServices(
        Intent(TextToSpeech.Engine.INTENT_ACTION_TTS_SERVICE),
        0,
    )

    private fun systemDefaultTtsEngine(): String? {
        return Settings.Secure.getString(contentResolver, "tts_default_synth")
    }

    private fun resolveTtsEngine(preferredEngine: String): String? {
        val services = installedTtsEngines()
        val systemDefault = systemDefaultTtsEngine()
        val engine = preferredEngine.ifEmpty { systemDefault.orEmpty() }
        if (engine.isNotEmpty() && services.any { it.serviceInfo.packageName == engine }) {
            return engine
        }
        return services.firstOrNull()?.serviceInfo?.packageName
    }

    private fun recreateNativeTtsIfNeeded(engine: String) {
        val selectedEngine = resolveTtsEngine(engine) ?: return
        if (nativeTtsEngine == selectedEngine) {
            return
        }
        nativeTtsReady = false
        nativeTtsInitializing = false
        nativeTts?.shutdown()
        nativeTts = null
        nativeTtsEngine = ""
    }

    private fun drainNativeTtsRequests() {
        val firstRequest = pendingTtsRequests.firstOrNull()
        if (firstRequest != null && !nativeTtsInitializing) {
            recreateNativeTtsIfNeeded(firstRequest.engine)
            ensureNativeTts()
        }
        val tts = nativeTts
        if (!nativeTtsReady || tts == null || pendingTtsRequests.isEmpty()) {
            return
        }

        activeTtsResult?.success(false)
        activeTtsResult = null
        tts.stop()

        val request = pendingTtsRequests.removeFirst()
        val locale = Locale.forLanguageTag(request.language)
        // ponytail: Xiaomi TTS can report language unavailable but still speak with its default voice.
        tts.setLanguage(locale)
        selectVoice(tts, locale, request.voice)

        tts.setSpeechRate(request.rate)
        val utteranceId = UUID.randomUUID().toString()
        activeTtsUtteranceId = utteranceId
        activeTtsResult = request.result
        val params = Bundle()
        params.putString(TextToSpeech.Engine.KEY_PARAM_UTTERANCE_ID, utteranceId)
        // Only the app's private, per-turn cache can receive rendered speech.
        val status = try {
            if (request.renderPath == null) {
                tts.speak(request.text, TextToSpeech.QUEUE_FLUSH, params, utteranceId)
            } else {
                val target = java.io.File(request.renderPath).canonicalFile
                require(target.parentFile == cacheDir.canonicalFile &&
                    target.name.matches(Regex("mia-[0-9]+[.]wav")))
                tts.synthesizeToFile(request.text, params, target, utteranceId)
            }
        } catch (_: Exception) { TextToSpeech.ERROR }
        if (status == TextToSpeech.ERROR) {
            activeTtsResult = null
            activeTtsUtteranceId = null
            request.result.error("tts_speak_failed", "Android TTS failed to speak.", null)
        }
    }

    private fun selectVoice(tts: TextToSpeech, locale: Locale, selectedVoice: String) {
        val voices = tts.voices
            .asSequence()
            .filter { it.locale.language == locale.language }
            .filter { !it.features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) }
            .sortedWith(
                compareByDescending<android.speech.tts.Voice> { it.quality }
                    .thenBy { it.latency },
            )
            .toList()
        val voice = voices.firstOrNull { it.name == selectedVoice } ?: voices.firstOrNull()
        if (voice != null) {
            tts.voice = voice
        }
    }

    private fun voiceQualityLabel(quality: Int): String = when {
        quality >= 500 -> "极高质量"
        quality >= 400 -> "高质量"
        quality >= 300 -> "标准质量"
        else -> "基础质量"
    }

    private val nativeTtsListener = object : UtteranceProgressListener() {
        override fun onStart(utteranceId: String?) = Unit

        override fun onDone(utteranceId: String?) {
            completeNativeTts(utteranceId, null)
        }

        @Deprecated("Deprecated in Android SDK")
        override fun onError(utteranceId: String?) {
            completeNativeTts(utteranceId, "Android TTS playback failed.")
        }

        override fun onError(utteranceId: String?, errorCode: Int) {
            completeNativeTts(utteranceId, "Android TTS playback failed: $errorCode")
        }
    }

    private fun completeNativeTts(utteranceId: String?, errorMessage: String?) {
        mainHandler.post {
            if (utteranceId != activeTtsUtteranceId) {
                return@post
            }
            val result = activeTtsResult ?: return@post
            activeTtsResult = null
            activeTtsUtteranceId = null
            if (errorMessage == null) {
                result.success(true)
            } else {
                result.error("tts_speak_failed", errorMessage, null)
            }
            drainNativeTtsRequests()
        }
    }

    private fun failPendingTts(code: String, message: String) {
        while (pendingTtsRequests.isNotEmpty()) {
            pendingTtsRequests.removeFirst().result.error(code, message, null)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        miaPcmAudio?.dispose()
        miaPcmAudio = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        battleSounds?.dispose()
        battleSounds = null
        pronunciationExtractionRequests.values.forEach { it.set(true) }
        pronunciationExtractionRequests.clear()
        nativeTts?.shutdown()
        nativeTts = null
        nativeTtsEngine = ""
        super.onDestroy()
    }

    companion object {
        @JvmField
        @Volatile
        var isActivityResumed: Boolean = false

        private const val REQUEST_PICK_DIRECTORY = 28061
        private const val WAV_HEADER_BYTES = 44
        private const val WAV_SAMPLE_RATE = 16000
        private const val MAX_PRONUNCIATION_SEGMENT_MS = 60000
        private const val MAX_PRONUNCIATION_PREROLL_US = 10_000_000L
        private const val MAX_PRONUNCIATION_EXTRACTION_TIMEOUT_MS = 30_000L
    }

    private data class NativeTtsRequest(
        val text: String,
        val renderPath: String?,
        val language: String,
        val engine: String,
        val voice: String,
        val rate: Float,
        val result: MethodChannel.Result,
    )
}

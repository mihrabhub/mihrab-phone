package org.mihrab.mihrab_native

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.TimeZone

// What Dart cannot do by itself: the app's private folder and IANA zone, the device name, system alarms and
// notifications (with the adhan sound), the home-screen widget, and the pinned local-sync transport.
class MainActivity : FlutterActivity() {
    private val main = Handler(Looper.getMainLooper())
    private var channel: MethodChannel? = null
    private var qrCamera: MihrabQrCamera? = null
    private var nabraVault: NabraVault? = null
    private var pendingCamera: MethodChannel.Result? = null
    private var pendingNotifications: MethodChannel.Result? = null
    private val recitation by lazy { MihrabRecitation(this) }
    private val stream by lazy { MihrabStream(applicationContext) }
    private val pdfRenderer by lazy { MihrabPdfRenderer(applicationContext) }
    private val pdfText by lazy { MihrabPdfText(applicationContext, pdfRenderer) }
    private var pendingPdfPick: MethodChannel.Result? = null
    private var pendingSave: Pair<String, MethodChannel.Result>? = null
    private var pendingOpen: MethodChannel.Result? = null
    private var pendingConfirm: MethodChannel.Result? = null

    private fun notificationsAllowed(): Boolean {
        val nm = getSystemService(NOTIFICATION_SERVICE) as android.app.NotificationManager
        val systemEnabled = nm.areNotificationsEnabled()
        val runtimeGranted = Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        return systemEnabled && runtimeGranted
    }

    private fun json(o: JSONObject): Map<String, Any?> = o.keys().asSequence().associateWith { k -> o.opt(k).takeIf { it != JSONObject.NULL } }

    @Suppress("UNCHECKED_CAST")
    private fun nonNull(args: Map<String, Any?>?): Map<String, Any> = (args ?: emptyMap()).filterValues { it != null } as Map<String, Any>

    private fun done(result: MethodChannel.Result) = object : MihrabLocalSync.Done {
        override fun ok(value: JSONObject) { main.post { result.success(json(value)) } }
        override fun fail(code: String, message: String) { main.post { result.error(code, message, null) } }
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        enableHighestRefreshRate()
    }

    private fun enableHighestRefreshRate() {
        runCatching {
            val disp = if (Build.VERSION.SDK_INT >= 30) display else @Suppress("DEPRECATION") windowManager.defaultDisplay
            val modes = disp?.supportedModes ?: return
            val best = modes.maxWithOrNull(
                compareBy<android.view.Display.Mode> { it.refreshRate }
                    .thenBy { it.physicalWidth * it.physicalHeight },
            ) ?: return
            val lp = window.attributes
            if (lp.preferredDisplayModeId != best.modeId) {
                lp.preferredDisplayModeId = best.modeId
                window.attributes = lp
            }
        }
    }

    override fun onDestroy() {
        nabraVault?.dispose()   // session keys live only while the app runs
        nabraVault = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        qrCamera = MihrabQrCamera(this, flutterEngine.renderer)
        nabraVault = NabraVault(applicationContext).also {
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.mihrab/nabra").setMethodCallHandler(it)
        }
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mihrab/platform").apply {
            stream.onCommand = { cmd -> main.post { invokeMethod("streamCommand", cmd) } }
            setMethodCallHandler { call, result ->
                @Suppress("UNCHECKED_CAST")
                val args = call.arguments as? Map<String, Any?>
                try {
                    when (call.method) {
                        "filesDir" -> result.success(filesDir.absolutePath)
                        "cacheDirPath" -> result.success(cacheDir.absolutePath)
                        "timeZone" -> result.success(TimeZone.getDefault().id)
                        "deviceName" -> result.success(
                            Settings.Global.getString(contentResolver, "device_name")?.takeIf { it.isNotBlank() } ?: Build.MODEL,
                        )
                        "notificationsAllowed" -> result.success(notificationsAllowed())
                        "locationAllowed" -> result.success(locationAllowed())
                        // After a refusal: true when Android will no longer show the dialog (only settings can grant it).
                        "permissionBlocked" -> {
                            val perm = when (call.argument<String>("kind")) {
                                "camera" -> Manifest.permission.CAMERA
                                "location" -> Manifest.permission.ACCESS_FINE_LOCATION
                                else -> if (Build.VERSION.SDK_INT >= 33) Manifest.permission.POST_NOTIFICATIONS else null
                            }
                            result.success(perm == null || !shouldShowRequestPermissionRationale(perm))
                        }
                        "requestNotifications" -> {
                            if (notificationsAllowed()) {
                                result.success(true)
                            } else if (Build.VERSION.SDK_INT >= 33 &&
                                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                            ) {
                                pendingNotifications?.success(false)
                                pendingNotifications = result
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7101)
                            } else {
                                result.success(false)
                            }
                        }
                        // The closest settings page Android allows for what is missing, else this app's info page.
                        // (Android has no public page for a single runtime permission such as location or camera.)
                        "openAppSettings", "openSettings" -> {
                            val appInfo = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:$packageName"))
                            val intent = when (call.argument<String>("kind")) {
                                "locationServices" -> Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
                                "notifications" -> Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                "exactAlarms" -> if (Build.VERSION.SDK_INT >= 31)
                                    Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, android.net.Uri.parse("package:$packageName"))
                                    else appInfo
                                else -> appInfo
                            }.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            runCatching { startActivity(intent) }
                                .onFailure { runCatching { startActivity(appInfo.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } }
                            result.success(null)
                        }
                        "openNotificationSettings" -> {
                            val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                            }
                            runCatching { startActivity(intent) }.onFailure {
                                startActivity(
                                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:$packageName")),
                                )
                            }
                            result.success(null)
                        }
                        "exactAlarmsAllowed" -> result.success(
                            Build.VERSION.SDK_INT < 31 || (getSystemService(ALARM_SERVICE) as android.app.AlarmManager).canScheduleExactAlarms(),
                        )
                        "requestExactAlarms" -> {
                            // Android 12+: the user grants "Alarms & reminders" in the system page for this app.
                            if (Build.VERSION.SDK_INT >= 31) startActivity(
                                android.content.Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, android.net.Uri.parse("package:$packageName")),
                            )
                            result.success(null)
                        }
                        "clearNotifications" -> {
                            @Suppress("UNCHECKED_CAST")
                            MihrabAlarms.clearSlots(this@MainActivity, (args?.get("slots") as? List<String>) ?: emptyList())
                            result.success(null)
                        }
                        "scheduleAlarms" -> result.success(MihrabAlarms.schedule(this@MainActivity, args?.get("plan") as String))
                        "updateWidget" -> {
                            getSharedPreferences("mihrab_widget", MODE_PRIVATE).edit().putString("schedule", args?.get("schedule") as String).apply()
                            result.success(MihrabPrayerWidget.refreshAll(this@MainActivity))
                        }
                        "openUrl" -> {
                            val url = android.net.Uri.parse(args?.get("url") as String)
                            val hosts = setOf(
                                "mihrabhub.github.io",
                                "mihrabhub.com",
                                "qurancomplex.gov.sa",
                                "tanzil.net",
                                "hadeethenc.com",
                                "www.geonames.org",
                                "geonames.org",
                                "quranenc.com",
                                "islamhouse.com",
                                "www.islamhouse.com",
                                "paypal.me",
                                "www.paypal.com",
                            )
                            val path = url.path ?: ""
                            val githubAllowed = url.host == "github.com" && (
                                path.startsWith("/mihrabhub/") ||
                                    path.startsWith("/smartmaker-devs/") ||
                                    path.startsWith("/quran-ws/")
                            )
                            val feedback = githubAllowed ||
                                (url.host == "gist.github.com" && path.startsWith("/mihrabhub/")) ||
                                (url.host == "docs.google.com" && path.startsWith("/forms/"))
                            // Report deletion request: a draft to our address only; the user sends it from their mail app.
                            if (url.scheme == "mailto" && url.schemeSpecificPart.substringBefore('?') in setOf("privacy@mihrabhub.com", "contact@mihrabhub.com")) {
                                result.success(
                                    runCatching {
                                        startActivity(Intent(Intent.ACTION_SENDTO, url).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                                    }.isSuccess,
                                )
                            } else if (url.scheme == "https" && (url.host in hosts || feedback)) {
                                startActivity(Intent(Intent.ACTION_VIEW, url).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                                result.success(true)
                            } else result.success(false)
                        }
                        "currentLocation" -> currentLocation(result)
                        "pickImage" -> pickImage(result)
                        "compassStart" -> result.success(compassStart())
                        "compassHeading" -> result.success(compassHeading)
                        "compassAccuracy" -> result.success(effectiveCompassAccuracy())
                        "compassStop" -> {
                            compassStop()
                            result.success(null)
                        }
                        "encryptReport" -> result.success(
                            runCatching { MihrabReportCrypto.encrypt(call.argument<String>("text") ?: "") }.getOrNull(),
                        )
                        "appInfo" -> result.success(
                            mapOf(
                                "version" to (runCatching { packageManager.getPackageInfo(packageName, 0).versionName }.getOrNull() ?: ""),
                                "os" to "Android ${Build.VERSION.RELEASE}",
                            ),
                        )
                        "netStatus" -> {
                            // metered: Android's own flag; Data Saver or an unknown network count as metered.
                            val cm = getSystemService(android.net.ConnectivityManager::class.java)
                            val caps = cm?.activeNetwork?.let { cm.getNetworkCapabilities(it) }
                            val connected = caps?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
                            val saver = cm?.restrictBackgroundStatus == android.net.ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED
                            val unmetered = caps?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_NOT_METERED) == true
                            result.success(mapOf("connected" to connected, "metered" to (connected && (saver || !unmetered))))
                        }
                        "trafficBytes" -> {
                            val uid = android.os.Process.myUid()
                            val rx = android.net.TrafficStats.getUidRxBytes(uid)
                            val tx = android.net.TrafficStats.getUidTxBytes(uid)
                            result.success(if (rx < 0 || tx < 0) 0L else rx + tx)
                        }
                        "diskInfo" -> {
                            fun dirBytes(f: java.io.File?): Long {
                                if (f == null || !f.exists()) return 0L
                                if (f.isFile) return f.length()
                                var sum = 0L
                                f.listFiles()?.forEach { sum += dirBytes(it) }
                                return sum
                            }
                            val ai = applicationInfo
                            var apk = runCatching { java.io.File(ai.sourceDir).length() }.getOrDefault(0L)
                            ai.splitSourceDirs?.forEach { p -> apk += runCatching { java.io.File(p).length() }.getOrDefault(0L) }
                            val nativeDir = ai.nativeLibraryDir?.let { java.io.File(it) }
                            if (nativeDir != null && nativeDir.exists()) apk += dirBytes(nativeDir)
                            val cacheBytes = dirBytes(cacheDir) + dirBytes(codeCacheDir)
                            val filesBytes = dirBytes(filesDir)
                            result.success(
                                mapOf(
                                    "apkBytes" to apk,
                                    "cacheBytes" to cacheBytes,
                                    "filesBytes" to filesBytes,
                                ),
                            )
                        }
                        "devicePerfInfo" -> {
                            val am = getSystemService(android.content.Context.ACTIVITY_SERVICE) as? android.app.ActivityManager
                            val mem = android.app.ActivityManager.MemoryInfo()
                            am?.getMemoryInfo(mem)
                            val totalRamMb = (mem.totalMem / (1024L * 1024L)).toInt()
                            val availRamMb = (mem.availMem / (1024L * 1024L)).toInt()
                            val isLowRam = am?.isLowRamDevice == true
                            val pm = getSystemService(android.content.Context.POWER_SERVICE) as? android.os.PowerManager
                            val powerSave = pm?.isPowerSaveMode == true
                            val thermalStatus = if (Build.VERSION.SDK_INT >= 29) {
                                runCatching { pm?.currentThermalStatus ?: 0 }.getOrDefault(0)
                            } else 0
                            val mediaPerfClass = if (Build.VERSION.SDK_INT >= 31) {
                                runCatching { Build.VERSION.MEDIA_PERFORMANCE_CLASS }.getOrDefault(0)
                            } else 0
                            val animScale = runCatching {
                                android.provider.Settings.Global.getFloat(
                                    contentResolver,
                                    android.provider.Settings.Global.ANIMATOR_DURATION_SCALE,
                                    1.0f,
                                )
                            }.getOrDefault(1.0f)
                            @Suppress("DEPRECATION")
                            val disp = if (Build.VERSION.SDK_INT >= 30) {
                                runCatching { display }.getOrNull() ?: windowManager.defaultDisplay
                            } else {
                                windowManager.defaultDisplay
                            }
                            val curHz = runCatching { disp?.refreshRate?.toDouble() ?: 60.0 }.getOrDefault(60.0)
                            val maxHz = runCatching {
                                if (Build.VERSION.SDK_INT >= 23 && disp != null) {
                                    disp.supportedModes.maxOfOrNull { it.refreshRate.toDouble() } ?: curHz
                                } else curHz
                            }.getOrDefault(curHz)
                            result.success(
                                mapOf(
                                    "totalRamMb" to totalRamMb,
                                    "availRamMb" to availRamMb,
                                    "isLowRam" to isLowRam,
                                    "cpuCores" to Runtime.getRuntime().availableProcessors(),
                                    "sdkInt" to Build.VERSION.SDK_INT,
                                    "mediaPerfClass" to mediaPerfClass,
                                    "refreshRate" to curHz,
                                    "maxRefreshRate" to maxHz,
                                    "powerSaveMode" to powerSave,
                                    "thermalStatus" to thermalStatus,
                                    "animatorScale" to animScale.toDouble(),
                                ),
                            )
                        }
                        "clearCacheDir" -> {
                            fun clearDir(d: java.io.File?) {
                                d?.listFiles()?.forEach { runCatching { it.deleteRecursively() } }
                            }
                            // Every temporary file goes. The audio cache is emptied through its own index
                            // (deleting its folder under it would corrupt it); a lesson playing now stays.
                            runCatching { MihrabAudioCache.clear(applicationContext) }
                            val audioDir = MihrabAudioCache.dir(applicationContext)
                            cacheDir.listFiles()?.forEach { f ->
                                if (f.absolutePath != audioDir.absolutePath) runCatching { f.deleteRecursively() }
                            }
                            clearDir(codeCacheDir)
                            result.success(null)
                        }
                        "audioCacheList" -> result.success(runCatching { MihrabAudioCache.list(applicationContext) }.getOrDefault(emptyList()))
                        "audioCacheBytes" -> result.success(MihrabAudioCache.totalBytes(applicationContext))
                        "audioCacheRemove" -> result.success(MihrabAudioCache.remove(applicationContext, args?.get("key") as String))
                        "audioCacheClear" -> { runCatching { MihrabAudioCache.clear(applicationContext) }; result.success(null) }
                        "audioCacheProgress" -> result.success(MihrabAudioCache.progressOf(args?.get("url") as String))
                        "audioCacheExport" -> {
                            val url = args?.get("url") as String
                            val target = java.io.File(args!!["path"] as String)
                            MihrabAudioCache.export(applicationContext, url, target) { bytes, err ->
                                if (bytes != null) result.success(bytes) else result.error("download", err, null)
                            }
                        }
                        "saveImageToGallery" -> {
                            val bytes = args?.get("bytes") as? ByteArray
                            val name = (args?.get("filename") as? String)?.ifBlank { "mihrab-hadith.png" } ?: "mihrab-hadith.png"
                            if (bytes == null || bytes.isEmpty()) {
                                result.success(false)
                            } else {
                                val saved = runCatching {
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                        val values = android.content.ContentValues().apply {
                                            put(android.provider.MediaStore.Images.Media.DISPLAY_NAME, name)
                                            put(android.provider.MediaStore.Images.Media.MIME_TYPE, "image/png")
                                            put(android.provider.MediaStore.Images.Media.RELATIVE_PATH, "${android.os.Environment.DIRECTORY_PICTURES}/Mihrab")
                                            put(android.provider.MediaStore.Images.Media.IS_PENDING, 1)
                                        }
                                        val uri = contentResolver.insert(android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                                            ?: return@runCatching false
                                        contentResolver.openOutputStream(uri)?.use { it.write(bytes) } ?: return@runCatching false
                                        values.clear()
                                        values.put(android.provider.MediaStore.Images.Media.IS_PENDING, 0)
                                        contentResolver.update(uri, values, null, null)
                                        true
                                    } else {
                                        @Suppress("DEPRECATION")
                                        val dir = java.io.File(android.os.Environment.getExternalStoragePublicDirectory(android.os.Environment.DIRECTORY_PICTURES), "Mihrab")
                                        dir.mkdirs()
                                        val outFile = java.io.File(dir, name)
                                        outFile.writeBytes(bytes)
                                        android.media.MediaScannerConnection.scanFile(this@MainActivity, arrayOf(outFile.absolutePath), arrayOf("image/png"), null)
                                        true
                                    }
                                }.getOrDefault(false)
                                result.success(saved)
                            }
                        }
                        // Exported files: straight to Downloads/Mihrab, then opened or shared from the app.
                        "saveDownload" -> {
                            val bytes = args?.get("bytes") as? ByteArray ?: ByteArray(0)
                            val name = args?.get("name") as? String ?: "mihrab"
                            Thread {
                                val uri = MihrabFiles.saveDownload(applicationContext, name, bytes)
                                main.post { result.success(uri) }
                            }.start()
                        }
                        "openDownload" -> result.success(MihrabFiles.open(this@MainActivity, args?.get("uri") as String, args["name"] as String))
                        "shareFile" -> result.success(MihrabFiles.share(this@MainActivity, args?.get("name") as String, args["bytes"] as ByteArray))
                        "pdfFromImages" -> {
                            @Suppress("UNCHECKED_CAST")
                            val pages = (args?.get("pages") as? List<ByteArray>) ?: emptyList()
                            Thread {
                                val pdf = runCatching { MihrabFiles.pdfOf(pages) }.getOrNull()
                                main.post { result.success(pdf) }
                            }.start()
                        }
                        "copyImageToClipboard" -> {
                            val bytes = args?.get("bytes") as? ByteArray
                            val name = (args?.get("filename") as? String)?.ifBlank { "mihrab-hadith.png" } ?: "mihrab-hadith.png"
                            if (bytes == null || bytes.isEmpty()) {
                                result.success(false)
                            } else {
                                val copied = runCatching {
                                    val dir = java.io.File(cacheDir, "shared").apply { mkdirs() }
                                    // Keep only the latest clipboard image to avoid cache growth
                                    dir.listFiles()?.forEach { runCatching { it.delete() } }
                                    val f = java.io.File(dir, name)
                                    f.writeBytes(bytes)
                                    val uri = android.net.Uri.parse("content://$packageName.share/$name")
                                    val cm = getSystemService(CLIPBOARD_SERVICE) as android.content.ClipboardManager
                                    cm.setPrimaryClip(android.content.ClipData.newUri(contentResolver, "Mihrab Hadith", uri))
                                    true
                                }.getOrDefault(false)
                                result.success(copied)
                            }
                        }
                        "qrCameraStart" -> qrCameraStart(result)
                        "qrCameraFrame" -> result.success(qrCamera?.takeFrame())
                        "qrCameraStop" -> {
                            qrCamera?.stop()
                            result.success(null)
                        }
                        "launchTab" -> result.success(intent?.getStringExtra("tabId"))
                        "syncLoadState" -> MihrabLocalSync.loadState(this@MainActivity, done(result))
                        "syncSaveState" -> MihrabLocalSync.saveState(this@MainActivity, nonNull(args), done(result))
                        "syncExchange" -> MihrabLocalSync.exchange(nonNull(args), done(result))
                        // Recitation (recitation.js audio + fetchPackage/verifiedPackage).
                        "recitationCached" -> result.success(recitation.cached(args?.get("name") as String))
                        "recitationCacheList" -> result.success(recitation.cacheList())
                        "recitationRemove" -> result.success(recitation.remove(args?.get("name") as String))
                        "recitationFetch" -> Thread {
                            try {
                                val path = recitation.fetch(
                                    args?.get("base") as String, args["name"] as String,
                                    (args["bytes"] as Number).toLong(), args["sha256"] as String?,
                                )
                                main.post { result.success(path) }
                            } catch (e: Exception) {
                                main.post { result.error("recitation_fetch", e.message, null) }
                            }
                        }.start()
                        "audioLoad" -> result.success(recitation.load(args?.get("path") as String))
                        "audioPlay" -> { recitation.play(); result.success(null) }
                        "audioPause" -> { recitation.pause(); result.success(null) }
                        "audioSeek" -> { recitation.seek((args?.get("ms") as Number).toInt()); result.success(null) }
                        "audioRate" -> { recitation.setRate((args?.get("rate") as Number).toDouble()); result.success(null) }
                        "audioVolume" -> { recitation.setVolume((args?.get("volume") as Number).toDouble()); result.success(null) }
                        "audioState" -> result.success(recitation.state())
                        // Lessons library: streaming + offline MP3 player with MediaSession lock-screen controls.
                        "streamLoad" -> {
                            stream.load(
                                source = args?.get("url") as String,
                                startMs = (args["startMs"] as Number?)?.toInt() ?: 0,
                                play = args["play"] as Boolean? ?: true,
                                title = args["title"] as String? ?: "",
                                series = args["series"] as String? ?: "",
                                author = args["author"] as String? ?: "",
                            )
                            result.success(null)
                        }
                        "streamPlay" -> { stream.play(); result.success(null) }
                        "streamPause" -> { stream.pause(); result.success(null) }
                        "streamSeek" -> { stream.seek((args?.get("ms") as Number).toInt()); result.success(null) }
                        "streamRate" -> { stream.setRate((args?.get("rate") as Number).toDouble()); result.success(null) }
                        "streamState" -> result.success(stream.state())
                        "streamRelease" -> { stream.release(); result.success(null) }
                        "audioRelease" -> { recitation.release(); result.success(null) }
                        // Native direct PDF reader (Android PdfRenderer, zero third-party deps).
                        "pdfProgress" -> result.success(mapOf("done" to pdfRenderer.progressDone, "total" to pdfRenderer.progressTotal))
                        "pdfOpen" -> {
                            val source = (args?.get("source") as? String)?.trim() ?: ""
                            val cacheKey = args?.get("cacheKey") as? String
                            if (source.isEmpty()) {
                                result.error("pdf_open", "Empty PDF source", null)
                            } else {
                                Thread {
                                    try {
                                        val info = pdfRenderer.open(source, cacheKey)
                                        main.post { result.success(info) }
                                    } catch (e: Exception) {
                                        main.post { result.error("pdf_open", e.message, null) }
                                    }
                                }.start()
                            }
                        }
                        "pdfRenderPage" -> {
                            val path = (args?.get("path") as? String) ?: ""
                            val pageIndex = (args?.get("pageIndex") as? Number)?.toInt() ?: 0
                            val widthPx = (args?.get("widthPx") as? Number)?.toInt() ?: 1080
                            Thread {
                                try {
                                    val png = pdfRenderer.renderPage(path, pageIndex, widthPx)
                                    main.post { result.success(png) }
                                } catch (e: Exception) {
                                    main.post { result.error("pdf_render", e.message, null) }
                                }
                            }.start()
                        }
                        "pdfExtractText" -> {
                            val path = (args?.get("path") as? String) ?: ""
                            val pageIndex = (args?.get("pageIndex") as? Number)?.toInt() ?: 0
                            fun f(k: String, d: Float) = (args?.get(k) as? Number)?.toFloat() ?: d
                            val force = args?.get("forceOcr") == true
                            Thread {
                                try {
                                    val out = pdfText.extract(path, pageIndex, f("l", 0f), f("t", 0f), f("r", 1f), f("b", 1f), force)
                                    main.post { result.success(out) }
                                } catch (e: Exception) {
                                    main.post { result.error("pdf_text", e.message, null) }
                                }
                            }.start()
                        }
                        "pdfOcrReady" -> result.success(pdfText.ocrReady())
                        "pdfPageWords" -> {
                            val path = (args?.get("path") as? String) ?: ""
                            val pageIndex = (args?.get("pageIndex") as? Number)?.toInt() ?: 0
                            val force = args?.get("forceOcr") == true
                            Thread {
                                try {
                                    val out = pdfText.pageWords(path, pageIndex, force)
                                    main.post { result.success(out) }
                                } catch (e: Exception) {
                                    main.post { result.error("pdf_words", e.message, null) }
                                }
                            }.start()
                        }
                        "pdfPrefetch" -> {
                            val source = (args?.get("source") as? String)?.trim() ?: ""
                            val cacheKey = args?.get("cacheKey") as? String
                            Thread {
                                runCatching { pdfRenderer.prefetch(source, cacheKey) }
                            }.start()
                            result.success(null)
                        }
                        "pdfClose" -> {
                            Thread {
                                pdfRenderer.close()
                                main.post { result.success(null) }
                            }.start()
                        }
                        "pickPdfFile" -> pickPdfFile(result)
                        // A file the user saves or opens through the system picker; nothing else is touched.
                        "saveDocument" -> saveDocument(args?.get("name") as? String ?: "mihrab.json", args?.get("text") as? String ?: "", result, args?.get("mime") as? String ?: "application/json")
                        "shareText" -> {
                            val send = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, args?.get("text") as? String ?: "")
                            }
                            startActivity(Intent.createChooser(send, null))
                            result.success(true)
                        }
                        "openDocument" -> openDocument(result)
                        "vaultSeal" -> Thread {
                            val out = runCatching { MihrabVault.seal(args?.get("text") as String, args["password"] as String) }.getOrNull()
                            main.post { result.success(out) }
                        }.start()
                        "vaultOpen" -> Thread {
                            val out = MihrabVault.open(args?.get("sealed") as String, args["password"] as String)
                            main.post { result.success(out) }
                        }.start()
                        "vaultPut" -> result.success(MihrabVault.put(applicationContext, args?.get("name") as String, args["value"] as String?))
                        "vaultGet" -> result.success(MihrabVault.get(applicationContext, args?.get("name") as String))
                        "setSecure" -> {
                            // No screenshots or recents preview while a private page is open.
                            if (args?.get("on") == true) window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
                            else window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
                            result.success(null)
                        }
                        "confirmDevice" -> confirmDevice(args?.get("title") as? String ?: "", result)
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("platform_error", error.message, null)
                }
            }
        }
    }

    // The device's position for the precise-location button (Capacitor: Geolocation plugin). Asks for the
    // permission first; the answer arrives in onRequestPermissionsResult.
    private var pendingLocation: MethodChannel.Result? = null

    private fun locationAllowed() =
        checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    private fun currentLocation(result: MethodChannel.Result) {
        if (locationAllowed()) return readLocation(result)
        pendingLocation?.success(mapOf("error" to "busy"))
        pendingLocation = result
        requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION), 7102)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 7101) {
            val pending = pendingNotifications ?: return
            pendingNotifications = null
            pending.success(notificationsAllowed())
            return
        }
        if (requestCode == 7104) {
            val pending = pendingCamera ?: return
            pendingCamera = null
            if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) qrCameraStart(pending)
            else if (!shouldShowRequestPermissionRationale(Manifest.permission.CAMERA)) pending.success(mapOf("error" to "blocked"))
            else pending.success(mapOf("error" to "denied"))
            return
        }
        if (requestCode != 7102) return
        val result = pendingLocation ?: return
        pendingLocation = null
        if (locationAllowed()) readLocation(result)
        // No rationale after a denial means Android now refuses without asking ("don't ask again" / denied twice).
        else if (!shouldShowRequestPermissionRationale(Manifest.permission.ACCESS_FINE_LOCATION)) result.success(mapOf("error" to "blocked"))
        else result.success(mapOf("error" to "denied"))
    }

    @Suppress("MissingPermission", "DEPRECATION")
    private fun readLocation(result: MethodChannel.Result) {
        val manager = getSystemService(LOCATION_SERVICE) as android.location.LocationManager
        val providers = listOf(android.location.LocationManager.GPS_PROVIDER, android.location.LocationManager.NETWORK_PROVIDER)
            .filter { runCatching { manager.isProviderEnabled(it) }.getOrDefault(false) }
        if (providers.isEmpty()) return result.success(mapOf("error" to "disabled"))
        var answered = false
        fun answer(l: android.location.Location?) {
            if (answered) return
            answered = true
            val best = l ?: providers.mapNotNull { runCatching { manager.getLastKnownLocation(it) }.getOrNull() }.maxByOrNull { it.time }
            main.post {
                result.success(
                    if (best == null) mapOf("error" to "unavailable")
                    else mapOf("lat" to best.latitude, "lng" to best.longitude, "accuracy" to best.accuracy.toDouble()),
                )
            }
        }
        main.postDelayed({ answer(null) }, 20000)
        val provider = providers.first()
        if (Build.VERSION.SDK_INT >= 30) {
            manager.getCurrentLocation(provider, null, mainExecutor) { answer(it) }
        } else {
            manager.requestSingleUpdate(provider, object : android.location.LocationListener {
                override fun onLocationChanged(location: android.location.Location) = answer(location)
                override fun onProviderDisabled(p: String) = answer(null)
                override fun onProviderEnabled(p: String) {}
                @Deprecated("") override fun onStatusChanged(p: String?, s: Int, e: android.os.Bundle?) {}
            }, Looper.getMainLooper())
        }
    }

    private fun qrCameraStart(result: MethodChannel.Result) {
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            pendingCamera?.success(mapOf("error" to "busy"))
            pendingCamera = result
            requestPermissions(arrayOf(Manifest.permission.CAMERA), 7104)
            return
        }
        val camera = qrCamera ?: return result.success(mapOf("error" to "no-camera"))
        try {
            camera.start(object : MihrabQrCamera.Done {
                override fun ok(value: Map<String, Any>) { main.post { result.success(value) } }
                override fun fail(message: String) { main.post { result.success(mapOf("error" to message)) } }
            })
        } catch (e: Exception) {
            result.success(mapOf("error" to (e.message ?: "camera")))
        }
    }

    // Compass for Qibla: azimuth (degrees from north) from rotation-vector sensor,
    // remapped dynamically to the current display rotation (0° / 90° / 180° / 270°).
    @Volatile private var compassHeading: Double? = null
    private var compassListener: android.hardware.SensorEventListener? = null
    // Magnetometer accuracy (SENSOR_STATUS_*: 0 unreliable … 3 high), -1 when unknown.
    @Volatile private var compassAccuracy: Int = -1
    private var magnetListener: android.hardware.SensorEventListener? = null
    // Last time the raw field strength left Earth's range (interference seen at once, before Android lowers accuracy).
    // Only interference lasting 0.5 s counts: brief spikes near metal are normal and ignored.
    @Volatile private var lastFieldAnomalyMs: Long = 0L
    private var fieldAnomalyStartMs: Long = 0L

    /** Android's accuracy, forced to 0 while a sustained field anomaly is present (the app adds the 3 s hold). */
    private fun effectiveCompassAccuracy(): Int {
        if (android.os.SystemClock.elapsedRealtime() - lastFieldAnomalyMs < 250L) return 0
        return compassAccuracy
    }

    private fun currentDisplayRotation(): Int {
        return if (Build.VERSION.SDK_INT >= 30) {
            display?.rotation ?: android.view.Surface.ROTATION_0
        } else {
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay?.rotation ?: android.view.Surface.ROTATION_0
        }
    }

    private fun compassStart(): Boolean {
        val sensors = getSystemService(SENSOR_SERVICE) as android.hardware.SensorManager
        val sensor = sensors.getDefaultSensor(android.hardware.Sensor.TYPE_ROTATION_VECTOR) ?: return false
        compassStop()
        val rotation = FloatArray(9)
        val remapped = FloatArray(9)
        val angles = FloatArray(3)
        val listener = object : android.hardware.SensorEventListener {
            override fun onSensorChanged(e: android.hardware.SensorEvent) {
                android.hardware.SensorManager.getRotationMatrixFromVector(rotation, e.values)
                val (axisX, axisY) = when (currentDisplayRotation()) {
                    android.view.Surface.ROTATION_90 ->
                        android.hardware.SensorManager.AXIS_Y to android.hardware.SensorManager.AXIS_MINUS_X
                    android.view.Surface.ROTATION_180 ->
                        android.hardware.SensorManager.AXIS_MINUS_X to android.hardware.SensorManager.AXIS_MINUS_Y
                    android.view.Surface.ROTATION_270 ->
                        android.hardware.SensorManager.AXIS_MINUS_Y to android.hardware.SensorManager.AXIS_X
                    else ->
                        android.hardware.SensorManager.AXIS_X to android.hardware.SensorManager.AXIS_Y
                }
                android.hardware.SensorManager.remapCoordinateSystem(rotation, axisX, axisY, remapped)
                android.hardware.SensorManager.getOrientation(remapped, angles)
                compassHeading = (Math.toDegrees(angles[0].toDouble()) + 360.0) % 360.0
            }
            override fun onAccuracyChanged(s: android.hardware.Sensor?, a: Int) {}
        }
        compassListener = listener
        sensors.getDefaultSensor(android.hardware.Sensor.TYPE_MAGNETIC_FIELD)?.let { mag ->
            val m = object : android.hardware.SensorEventListener {
                override fun onSensorChanged(e: android.hardware.SensorEvent) {
                    compassAccuracy = e.accuracy
                    val x = e.values[0]; val y = e.values[1]; val z = e.values[2]
                    val microTesla = Math.sqrt((x * x + y * y + z * z).toDouble())
                    // Earth's field is ~25–65 µT; well outside that means a nearby magnet or metal.
                    val now = android.os.SystemClock.elapsedRealtime()
                    if (microTesla < 20.0 || microTesla > 70.0) {
                        if (fieldAnomalyStartMs == 0L) fieldAnomalyStartMs = now
                        if (now - fieldAnomalyStartMs >= 500L) lastFieldAnomalyMs = now
                    } else {
                        fieldAnomalyStartMs = 0L
                    }
                }
                override fun onAccuracyChanged(s: android.hardware.Sensor?, a: Int) { compassAccuracy = a }
            }
            magnetListener = m
            sensors.registerListener(m, mag, android.hardware.SensorManager.SENSOR_DELAY_UI)
        }
        return sensors.registerListener(listener, sensor, android.hardware.SensorManager.SENSOR_DELAY_UI)
    }

    private fun compassStop() {
        compassListener?.let { (getSystemService(SENSOR_SERVICE) as android.hardware.SensorManager).unregisterListener(it) }
        magnetListener?.let { (getSystemService(SENSOR_SERVICE) as android.hardware.SensorManager).unregisterListener(it) }
        compassListener = null
        magnetListener = null
        compassHeading = null
        compassAccuracy = -1
        lastFieldAnomalyMs = 0L
        fieldAnomalyStartMs = 0L
    }

    override fun onPause() {
        super.onPause()
        qrCamera?.stop()
    }

    // One image from the system photo picker, as bytes, for reading a pairing QR code (no storage permission).
    private var pendingImage: MethodChannel.Result? = null

    private fun pickImage(result: MethodChannel.Result) {
        pendingImage?.success(null)
        pendingImage = result
        val intent = if (Build.VERSION.SDK_INT >= 33) Intent(android.provider.MediaStore.ACTION_PICK_IMAGES)
        else Intent(Intent.ACTION_GET_CONTENT).setType("image/*").addCategory(Intent.CATEGORY_OPENABLE)
        @Suppress("DEPRECATION")
        startActivityForResult(intent, 7103)
    }

    private fun saveDocument(name: String, text: String, result: MethodChannel.Result, mime: String = "application/json") {
        pendingSave?.second?.success(false)
        pendingSave = text to result
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mime
            putExtra(Intent.EXTRA_TITLE, name)
        }
        @Suppress("DEPRECATION")
        startActivityForResult(intent, 7106)
    }

    /** The phone's own lock screen (fingerprint, face, PIN or pattern). "none" when the phone has no lock. */
    private fun confirmDevice(title: String, result: MethodChannel.Result) {
        val km = getSystemService(KEYGUARD_SERVICE) as android.app.KeyguardManager
        if (!km.isDeviceSecure) return result.success("none")
        @Suppress("DEPRECATION")
        val intent = km.createConfirmDeviceCredentialIntent(title, null) ?: return result.success("none")
        pendingConfirm?.success("cancel")
        pendingConfirm = result
        @Suppress("DEPRECATION")
        startActivityForResult(intent, 7108)
    }

    private fun openDocument(result: MethodChannel.Result) {
        pendingOpen?.success(null)
        pendingOpen = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        @Suppress("DEPRECATION")
        startActivityForResult(intent, 7107)
    }

    private fun pickPdfFile(result: MethodChannel.Result) {
        pendingPdfPick?.success(null)
        pendingPdfPick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/pdf"
        }
        @Suppress("DEPRECATION")
        startActivityForResult(intent, 7105)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 7108) {
            val result = pendingConfirm ?: return
            pendingConfirm = null
            return result.success(if (resultCode == RESULT_OK) "ok" else "cancel")
        }
        if (requestCode == 7106) {
            val (text, result) = pendingSave ?: return
            pendingSave = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) return result.success(false)
            Thread {
                val ok = runCatching { contentResolver.openOutputStream(uri, "wt")?.use { it.write(text.toByteArray()) } != null }.getOrDefault(false)
                main.post { result.success(ok) }
            }.start()
            return
        }
        if (requestCode == 7107) {
            val result = pendingOpen ?: return
            pendingOpen = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) return result.success(null)
            Thread {
                val text = runCatching { contentResolver.openInputStream(uri)?.use { String(it.readBytes()) } }.getOrNull()
                main.post { result.success(text) }
            }.start()
            return
        }
        if (requestCode == 7105) {
            val result = pendingPdfPick ?: return
            pendingPdfPick = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) return result.success(null)
            Thread {
                val copiedPath = runCatching {
                    val dir = java.io.File(cacheDir, "books_pdf").apply { mkdirs() }
                    val target = java.io.File(dir, "local_${System.currentTimeMillis()}.pdf")
                    contentResolver.openInputStream(uri)?.use { input ->
                        target.outputStream().use { output -> input.copyTo(output, 16 * 1024) }
                    } ?: return@runCatching null
                    target.absolutePath
                }.getOrNull()
                main.post { result.success(copiedPath) }
            }.start()
            return
        }
        if (requestCode != 7103) return
        val result = pendingImage ?: return
        pendingImage = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) return result.success(null)
        Thread {
            val bytes = runCatching { contentResolver.openInputStream(uri)?.use { it.readBytes() } }.getOrNull()
            main.post { result.success(bytes) }
        }.start()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.getStringExtra("tabId")?.let { channel?.invokeMethod("openTab", it) }
    }
}

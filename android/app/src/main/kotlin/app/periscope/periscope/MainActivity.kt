package app.periscope.periscope

import android.Manifest
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.content.IntentFilter
import android.graphics.drawable.Icon
import android.util.Rational
import androidx.core.content.ContextCompat
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.ComponentName
import android.content.pm.PackageManager
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.os.Bundle
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException

// A FragmentActivity because the app lock's fingerprint prompt (local_auth)
// is a fragment.
class MainActivity : FlutterFragmentActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null

    /** Keeps Wi-Fi out of power saving while a session is open. */
    private var wifiLock: WifiManager.WifiLock? = null

    /** A file opened with Periscope before Dart asked for it. */
    private var pendingOpen: Map<String, Any>? = null

    /** Whether Dart has asked for [pendingOpen]; later arrivals go straight to it. */
    private var pendingTaken = false
    private var intents: MethodChannel? = null

    /** Tells Dart when a hardware keyboard comes or goes. */
    private var device: MethodChannel? = null

    /** Get Help's channel, and the screen capture prompt waiting on an answer
     *  with the notification's words for when it's given. */
    private var help: MethodChannel? = null
    private var chatChannel: MethodChannel? = null
    private var pendingCapture: Pair<MethodChannel.Result, Map<*, *>>? = null
    /** Storage asked for (before Android 11, its prompt): the answer. */
    private var pendingStorage: MethodChannel.Result? = null
    private var pendingNotifications: MethodChannel.Result? = null
    /** Files the person is picking to share: the answer, and where they go. */
    private var pendingPick: Pair<MethodChannel.Result, java.io.File>? = null

    /** A microphone permission request waiting on the user's answer. */
    private var pendingMicrophone: MethodChannel.Result? = null

    /** A save waiting on the system's file picker: the file, and who to tell. */
    private var pendingSave: Pair<File, MethodChannel.Result>? = null
    private var pendingFolder: MethodChannel.Result? = null

    /** Picture-in-picture for the session in front: Dart says when leaving
     *  should shrink it, and hears when it has (lib/core/platform/picture_in_picture.dart). */
    private var pip: MethodChannel? = null
    private var pipWanted = false
    private var pipAspect = Rational(16, 9)

    /** The small window's Disconnect button. */
    private val pipDisconnect = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            pip?.invokeMethod("disconnect", null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pip = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/pip")
            .apply {
                setMethodCallHandler { call, result ->
                    when (call.method) {
                        "supported" -> result.success(pipSupported())
                        "setAuto" -> {
                            pipWanted = call.argument<Boolean>("enabled") == true
                            pipAspect = pipRational(
                                call.argument<Int>("width") ?: 16,
                                call.argument<Int>("height") ?: 9,
                            )
                            if (pipSupported()) setPictureInPictureParams(pipParams())
                            result.success(null)
                        }
                        "enter" -> result.success(enterPip())
                        else -> result.notImplemented()
                    }
                }
            }
        ContextCompat.registerReceiver(
            this,
            pipDisconnect,
            IntentFilter(PIP_DISCONNECT),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        pads = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/gamepads")
        pads?.setMethodCallHandler { call, result ->
            // Watched for any agent session in front, taken by it or not:
            // the first touch of each controller is said ("seen").
            if (call.method == "watch") {
                padsWatch = call.arguments == true
                if (!padsWatch) padsSeen.clear()
                result.success(null)
                return@setMethodCallHandler
            }
            if (call.method != "enable") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            padsOn = call.arguments == true
            // Controllers unplugged here, unplugged there; while it's on.
            val input = getSystemService(android.hardware.input.InputManager::class.java)
            if (padsOn) {
                input.registerInputDeviceListener(padListener, null)
            } else {
                input.unregisterInputDeviceListener(padListener)
                // Off: every controller unplugged there.
                for (pad in padsByDevice.values) pads?.invokeMethod("gone", pad.index)
                padsByDevice.clear()
            }
            result.success(null)
        }
        // The mouse captured for games (Android's pointer capture): "capture"
        // true asks for it and answers whether there's a mouse to capture;
        // Dart hears "move" (how far, in pixels), "buttons" (the mask held,
        // RFB's bits), "wheel" (steps) and "released" when it's let go.
        mouse = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/mouse")
        mouse?.setMethodCallHandler { call, result ->
            if (call.method != "capture") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            result.success(captureMouse(call.arguments == true))
        }
        // Pictures on the clipboard, either way, for a remote computer's
        // clipboard (files aren't copied on a phone): "image" is the one
        // copied here as PNG, or null; "putImage" copies a PNG, as a file
        // in the app's cache shared with whoever pastes it; "stamp" counts
        // the copies made, to tell a new one.
        val clipboard = getSystemService(ClipboardManager::class.java)
        var clipChanges = 0L
        clipboard.addPrimaryClipChangedListener { clipChanges++ }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/clipboard")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "stamp" -> result.success(clipChanges)
                    "image" -> {
                        val uri = clipboard.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.uri
                        val type = uri?.let { contentResolver.getType(it) }
                        if (uri == null || type == null || !type.startsWith("image/")) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            val png = try {
                                contentResolver.openInputStream(uri)?.use { input ->
                                    if (type == "image/png") {
                                        input.readBytes()
                                    } else {
                                        BitmapFactory.decodeStream(input)?.let { bitmap ->
                                            ByteArrayOutputStream().also {
                                                bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
                                            }.toByteArray()
                                        }
                                    }
                                }
                            } catch (e: Exception) {
                                null
                            }
                            runOnUiThread { result.success(png) }
                        }.start()
                    }
                    "putImage" -> {
                        val png = call.arguments as? ByteArray
                        if (png == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val dir = File(cacheDir, "clipboard").apply { mkdirs() }
                            dir.listFiles()?.forEach { it.delete() }
                            val file = File(dir, "copied-${System.currentTimeMillis()}.png")
                            file.writeBytes(png)
                            val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
                            clipboard.setPrimaryClip(ClipData.newUri(contentResolver, "Picture", uri))
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        // Android discards multicast unless an app holds this lock, so mDNS
        // discovery finds nothing without it. Held only while scanning.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/multicast")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "acquire" -> {
                        if (multicastLock == null) {
                            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                            multicastLock = wifi.createMulticastLock("periscope-discovery").apply {
                                setReferenceCounted(false)
                                acquire()
                            }
                        }
                        result.success(null)
                    }
                    "release" -> {
                        multicastLock?.release()
                        multicastLock = null
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // Phones doze their Wi-Fi between packets, which adds tens to
        // hundreds of milliseconds to a round trip, and RDP servers pace
        // their frames by round trips. A low-latency lock (Android 10+)
        // keeps the radio awake, and does so only while Periscope is on
        // screen; before Android 10, the closest is high-performance mode.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/network")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "lowLatency" -> {
                        setLowLatency(call.arguments as? Boolean ?: false)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // In-app update: hands the downloaded APK to the system installer, which
        // asks the user to confirm. Shared through a FileProvider scoped to the
        // folder the updater downloads into, and nothing else.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/updates")
            .setMethodCallHandler { call, result ->
                if (call.method != "installApk") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val file = File(call.arguments as String)
                    val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
                    val intent = Intent(Intent.ACTION_VIEW)
                        .setDataAndType(uri, "application/vnd.android.package-archive")
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("install", e.toString(), null)
                }
            }
        // Open sessions keep the process in the foreground; see SessionService.
        val keepAlive = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/keepalive")
        SessionService.onDisconnectAll = {
            runOnUiThread { keepAlive.invokeMethod("disconnectAll", null) }
        }
        keepAlive.setMethodCallHandler { call, result ->
            when (call.method) {
                "askNotifications" -> {
                    askForNotificationsOnce()
                    result.success(null)
                }
                "show" -> {
                    try {
                        SessionService.show(
                            this,
                            call.argument<String>("title") ?: "Periscope",
                            call.argument<String>("text") ?: "",
                            call.argument<String>("action") ?: "Disconnect All",
                            call.argument<String>("channel") ?: "Open Sessions",
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        // Android refuses a foreground service started from
                        // the background; sessions still work while visible.
                        result.success(false)
                    }
                }
                "hide" -> {
                    SessionService.hide(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // The app lock hides Periscope's picture in Recents (Android 13+),
        // which would otherwise show whatever was on screen.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/privacy")
            .setMethodCallHandler { call, result ->
                if (call.method != "setHidden") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    setRecentsScreenshotEnabled(call.arguments != true)
                }
                result.success(null)
            }
        // Whether a hardware keyboard is attached, so the on-screen key bars
        // can step aside for it.
        device = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/device")
            .apply {
                setMethodCallHandler { call, result ->
                    when (call.method) {
                        "hasKeyboard" -> result.success(hasKeyboard(resources.configuration))
                        // What the phone is called in its settings ("Jay's
                        // Pixel"), else its model, for a computer to show
                        // when it asks about this device.
                        "name" -> result.success(
                            android.provider.Settings.Global.getString(
                                contentResolver,
                                android.provider.Settings.Global.DEVICE_NAME,
                            )?.takeIf { it.isNotBlank() } ?: Build.MODEL,
                        )
                        else -> result.notImplemented()
                    }
                }
            }
        // The microphone, for a session that sends it to the remote.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/permissions")
            .setMethodCallHandler { call, result ->
                if (call.method != "microphone") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                    result.success(true)
                    return@setMethodCallHandler
                }
                pendingMicrophone?.success(false)
                pendingMicrophone = result
                requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 73)
            }
        // Get Help: this device shared with someone helping (lib/features/help).
        help = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/help").apply {
            setMethodCallHandler { call, result -> onHelp(call.method, call.arguments, result) }
        }
        HelpCaptureService.onStopped = { runOnUiThread { help?.invokeMethod("captureStopped", null) } }
        HelpAlerts.onReply = { text -> runOnUiThread { help?.invokeMethod("chatReply", text) } }
        // A session's chat while in the background (ChatAlerts.kt).
        val chat = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/chat")
        chatChannel = chat
        chat.setMethodCallHandler { call, result ->
            val a = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
            when (call.method) {
                "show" -> {
                    ChatAlerts.show(
                        this,
                        a["key"] as? String ?: "",
                        a["title"] as? String ?: "",
                        a["text"] as? String ?: "",
                        (a["unread"] as? Number)?.toInt() ?: 1,
                        a["channel"] as? String ?: "",
                        a["reply"] as? String ?: "",
                        a["summary"] as? String ?: "",
                    )
                    result.success(null)
                }
                "clear" -> {
                    val key = call.arguments as? String
                    if (key != null) ChatAlerts.clearOne(this, key) else ChatAlerts.clear(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        ChatAlerts.onReply = { key, text -> runOnUiThread { chat.invokeMethod("reply", mapOf("key" to key, "text" to text)) } }
        // Launcher shortcuts and the Wake-on-LAN tile, managed from Dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/shortcuts")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "setDynamic" -> {
                            val items = (call.arguments as? List<*>).orEmpty()
                                .mapNotNull { (it as? Map<*, *>)?.let(::shortcutInfo) }
                            ShortcutManagerCompat.setDynamicShortcuts(this, items)
                            result.success(null)
                        }
                        "pin" -> {
                            val info = (call.arguments as? Map<*, *>)?.let(::shortcutInfo)
                            if (info == null || !ShortcutManagerCompat.isRequestPinShortcutSupported(this)) {
                                result.success(false)
                            } else {
                                result.success(ShortcutManagerCompat.requestPinShortcut(this, info, null))
                            }
                        }
                        "setWidget" -> {
                            WidgetData.save(this, call.arguments as? Map<*, *>)
                            result.success(null)
                        }
                        "setTile" -> {
                            @Suppress("UNCHECKED_CAST")
                            TileHost.save(this, call.arguments as? Map<String, Any?>)
                            result.success(null)
                        }
                        "canAddTile" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
                        "addTile" -> {
                            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                                result.success(false)
                                return@setMethodCallHandler
                            }
                            val bar = getSystemService(android.app.StatusBarManager::class.java)
                            bar.requestAddTileService(
                                ComponentName(this, WakeTileService::class.java),
                                call.argument<String>("label") ?: "Wake-on-LAN",
                                android.graphics.drawable.Icon.createWithResource(this, R.drawable.ic_tile_wake),
                                mainExecutor,
                            ) { code -> result.success(code == android.app.StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED || code == android.app.StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED) }
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("shortcuts", e.message, null)
                }
            }
        // Files opened or shared with Periscope (.rdp), for import, and the
        // shortcut or tile that started the app.
        pendingOpen = readShortcut(intent)
        intents = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/intents")
            .apply {
                setMethodCallHandler { call, result ->
                    if (call.method == "takePending") {
                        result.success(pendingOpen)
                        pendingOpen = null
                        pendingTaken = true
                    } else {
                        result.notImplemented()
                    }
                }
            }
        if (pendingOpen == null) readOpenedFileInBackground(intent)
        // Saving a file where the user chooses (Drive, Downloads, a USB
        // stick): Android's own picker, which needs no storage permission.
        // And a folder picked once (Settings, Files Folder), which Android lets
        // the app keep saving into: "pickFolder" asks for it, "saveToFolder"
        // saves a file there (in a folder inside it, for files that came in
        // one).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/documents")
            .setMethodCallHandler { call, result ->
                if (call.method == "pickFolder") {
                    pendingFolder?.success(null)
                    pendingFolder = result
                    try {
                        @Suppress("DEPRECATION")
                        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), FOLDER_REQUEST)
                    } catch (e: Exception) {
                        pendingFolder = null
                        result.error("no_picker", e.message, null)
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "saveToFolder") {
                    val path = call.argument<String>("path")
                    val name = call.argument<String>("name")
                    val tree = call.argument<String>("tree")
                    if (path == null || name == null || tree == null) {
                        result.error("bad_args", "path, name and tree are required", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val saved = saveToFolder(File(path), name, Uri.parse(tree), call.argument<String>("folder"))
                            runOnUiThread { result.success(saved) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("save_failed", e.message, null) }
                        }
                    }.start()
                    return@setMethodCallHandler
                }
                if (call.method != "create") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                val name = call.argument<String>("name")
                if (path == null || name == null) {
                    result.error("bad_args", "path and name are required", null)
                    return@setMethodCallHandler
                }
                pendingSave?.second?.success(null)
                pendingSave = File(path) to result
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(call.argument<String>("mime") ?: "application/octet-stream")
                    .putExtra(Intent.EXTRA_TITLE, name)
                try {
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, SAVE_REQUEST)
                } catch (e: Exception) {
                    pendingSave = null
                    result.error("no_picker", e.message, null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.periscope/downloads")
            .setMethodCallHandler { call, result ->
                // A printout (Remote Printing) printed with Android's own
                // print system: its bytes handed over as they are, never
                // drawn here (PdfPrintAdapter). From the cache's printed
                // folder alone.
                if (call.method == "printPdf") {
                    try {
                        val file = File(call.argument<String>("path") ?: "").canonicalFile
                        val printed = File(cacheDir, "printed").canonicalFile
                        if (!file.path.startsWith(printed.path + File.separator) || !file.isFile) {
                            throw IOException("not a printout")
                        }
                        val name = call.argument<String>("name") ?: file.name
                        val manager = getSystemService(Context.PRINT_SERVICE) as PrintManager
                        manager.print(name, PdfPrintAdapter(file, name), PrintAttributes.Builder().build())
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("print_failed", e.message, null)
                    }
                    return@setMethodCallHandler
                }
                // A printout (Remote Printing) opened in the phone's PDF
                // app, from the cache's printed folder alone (update_paths.xml).
                if (call.method == "openPdf") {
                    try {
                        val file = File(call.argument<String>("path") ?: "")
                        val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
                        val intent = Intent(Intent.ACTION_VIEW)
                            .setDataAndType(uri, "application/pdf")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("open_failed", e.message, null)
                    }
                    return@setMethodCallHandler
                }
                if (call.method != "save") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                val name = call.argument<String>("name")
                // A folder inside Downloads, for files that came in one.
                val folder = call.argument<String>("folder")
                if (path == null || name == null) {
                    result.error("bad_args", "path and name are required", null)
                    return@setMethodCallHandler
                }
                // Copying a large download must not block the UI thread.
                Thread {
                    try {
                        val saved = saveToDownloads(File(path), name, folder)
                        runOnUiThread { result.success(saved) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("save_failed", e.message, null) }
                    }
                }.start()
            }
    }

    private fun pipSupported(): Boolean =
        packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    /** Android takes shapes between 1:2.39 and 2.39:1; a wider desktop is
     *  shown letterboxed inside the widest it allows. */
    private fun pipRational(width: Int, height: Int): Rational {
        if (width <= 0 || height <= 0) return Rational(16, 9)
        val ratio = width.toDouble() / height
        return when {
            ratio > 2.39 -> Rational(239, 100)
            ratio < 1 / 2.39 -> Rational(100, 239)
            else -> Rational(width, height)
        }
    }

    private fun pipParams(): PictureInPictureParams {
        val disconnect = RemoteAction(
            Icon.createWithResource(this, android.R.drawable.ic_menu_close_clear_cancel),
            getString(R.string.pip_disconnect),
            getString(R.string.pip_disconnect),
            PendingIntent.getBroadcast(
                this,
                0,
                Intent(PIP_DISCONNECT).setPackage(packageName),
                PendingIntent.FLAG_IMMUTABLE,
            ),
        )
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(pipAspect)
            .setActions(listOf(disconnect))
        // Android 12 and later shrink it themselves, smoothly, on the way out.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(pipWanted)
        }
        return builder.build()
    }

    private fun enterPip(): Boolean = pipSupported() &&
        try {
            enterPictureInPictureMode(pipParams())
        } catch (_: IllegalStateException) {
            false
        }

    /** Before Android 12 there is no auto-enter: leaving is the cue. */
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (pipWanted && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) enterPip()
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: android.content.res.Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pip?.invokeMethod("changed", isInPictureInPictureMode)
    }

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        device?.invokeMethod("keyboard", hasKeyboard(newConfig))
    }

    private fun hasKeyboard(config: android.content.res.Configuration): Boolean =
        config.keyboard == android.content.res.Configuration.KEYBOARD_QWERTY &&
            config.hardKeyboardHidden == android.content.res.Configuration.HARDKEYBOARDHIDDEN_NO

    /**
     * A mouse's right button, when nothing claims it, reaches apps as Back,
     * which would close a remote session in the middle of a right-click.
     * The session has the button itself, so a Back from a mouse is dropped.
     */
    override fun dispatchKeyEvent(event: android.view.KeyEvent): Boolean {
        if (event.keyCode == android.view.KeyEvent.KEYCODE_BACK &&
            event.isFromSource(android.view.InputDevice.SOURCE_MOUSE)
        ) {
            return true
        }
        if (padsWatch) notePad(event.device, event.isFromSource(android.view.InputDevice.SOURCE_GAMEPAD) || event.isFromSource(android.view.InputDevice.SOURCE_JOYSTICK))
        if (padsOn && padKey(event)) return true
        return super.dispatchKeyEvent(event)
    }

    override fun dispatchGenericMotionEvent(event: android.view.MotionEvent): Boolean {
        if (padsWatch) notePad(event.device, event.isFromSource(android.view.InputDevice.SOURCE_JOYSTICK))
        if (padsOn && padMotion(event)) return true
        return asMouse(event) { super.dispatchGenericMotionEvent(it) }
    }

    override fun dispatchTouchEvent(event: android.view.MotionEvent): Boolean =
        asMouse(event) { super.dispatchTouchEvent(it) }

    private val fingerMouse = FingerMouse()

    /**
     * A pointing device that Android reports as a mouse whose pointer is a
     * finger (a keyboard cover's touchpad, such as Samsung's Book Cover
     * Keyboard, and some Bluetooth mice) reached Flutter as touch: its
     * hover moved the computer's pointer while its clicks went where the
     * trackpad cursor was, and its right button was lost. Its gestures go
     * to [send] as a mouse's where FingerMouse says so (a click, Android
     * 14's two-finger swipe, which Flutter then scrolls with as a
     * trackpad's pan), buttons and batched moves kept; the rest as they
     * came.
     */
    private inline fun asMouse(e: android.view.MotionEvent, send: (android.view.MotionEvent) -> Boolean): Boolean {
        val action = when (e.actionMasked) {
            android.view.MotionEvent.ACTION_DOWN -> FingerMouse.Action.DOWN
            android.view.MotionEvent.ACTION_MOVE -> FingerMouse.Action.MOVE
            android.view.MotionEvent.ACTION_UP -> FingerMouse.Action.UP
            android.view.MotionEvent.ACTION_CANCEL -> FingerMouse.Action.CANCEL
            android.view.MotionEvent.ACTION_POINTER_DOWN -> FingerMouse.Action.POINTER_DOWN
            android.view.MotionEvent.ACTION_POINTER_UP -> FingerMouse.Action.POINTER_UP
            android.view.MotionEvent.ACTION_HOVER_ENTER, android.view.MotionEvent.ACTION_HOVER_MOVE,
            android.view.MotionEvent.ACTION_HOVER_EXIT -> FingerMouse.Action.HOVER
            android.view.MotionEvent.ACTION_SCROLL -> FingerMouse.Action.SCROLL
            else -> FingerMouse.Action.OTHER
        }
        val classification = if (android.os.Build.VERSION.SDK_INT >= 29) e.classification else 0
        val verdict = fingerMouse.decide(
            action = action,
            fingerMouse = e.isFromSource(android.view.InputDevice.SOURCE_MOUSE) &&
                !e.isFromSource(android.view.InputDevice.SOURCE_TOUCHSCREEN),
            pointers = e.pointerCount,
            finger = e.getToolType(0) == android.view.MotionEvent.TOOL_TYPE_FINGER,
            buttons = e.buttonState,
            // MotionEvent.CLASSIFICATION_TWO_FINGER_SWIPE (Android 14).
            swipe = classification == 3,
            classified = classification != 0 && classification != 3,
            deviceId = e.deviceId,
            downTime = e.downTime,
        )
        return when (verdict) {
            FingerMouse.Verdict.PASS -> send(e)
            FingerMouse.Verdict.DROP -> true
            FingerMouse.Verdict.MOUSE -> mouseCopy(e, e.action).let { try { send(it) } finally { it.recycle() } }
            FingerMouse.Verdict.CANCEL_MOUSE ->
                mouseCopy(e, android.view.MotionEvent.ACTION_CANCEL).let { try { send(it) } finally { it.recycle() } }
        }
    }

    /** [e]'s first pointer as a mouse's, with [action], buttons and every
     * batched sample kept. */
    private fun mouseCopy(e: android.view.MotionEvent, action: Int): android.view.MotionEvent {
        val props = android.view.MotionEvent.PointerProperties()
        e.getPointerProperties(0, props)
        props.toolType = android.view.MotionEvent.TOOL_TYPE_MOUSE
        val history = if (action == android.view.MotionEvent.ACTION_CANCEL) 0 else e.historySize
        fun at(h: Int) = android.view.MotionEvent.PointerCoords().also {
            if (h < history) e.getHistoricalPointerCoords(0, h, it) else e.getPointerCoords(0, it)
        }
        val copy = android.view.MotionEvent.obtain(
            e.downTime, if (history > 0) e.getHistoricalEventTime(0) else e.eventTime, action, 1,
            arrayOf(props), arrayOf(at(0)), e.metaState, e.buttonState, e.xPrecision, e.yPrecision,
            e.deviceId, e.edgeFlags, e.source, e.flags,
        )
        for (h in 1..history) {
            copy.addBatch(if (h < history) e.getHistoricalEventTime(h) else e.eventTime, arrayOf(at(h)), e.metaState)
        }
        return copy
    }

    private var mouse: MethodChannel? = null
    private var mouseButtons = 0
    private var mouseDx = 0f
    private var mouseDy = 0f
    private var mouseFlushing = false

    /** The view the session's in, which gets the captured mouse. */
    private fun sessionView(): android.view.View? {
        fun find(v: android.view.View): android.view.View? {
            if (v is io.flutter.embedding.android.FlutterView) return v
            if (v is android.view.ViewGroup) {
                for (i in 0 until v.childCount) find(v.getChildAt(i))?.let { return it }
            }
            return null
        }
        return find(window.decorView)
    }

    private fun captureMouse(on: Boolean): Boolean {
        val view = sessionView() ?: return false
        if (!on) {
            view.releasePointerCapture()
            return false
        }
        val mice = android.view.InputDevice.getDeviceIds().any { id ->
            val d = android.view.InputDevice.getDevice(id)
            d != null && !d.isVirtual && d.supportsSource(android.view.InputDevice.SOURCE_MOUSE)
        }
        if (!mice) return false
        view.setOnCapturedPointerListener { _, event -> capturedMouse(event) }
        view.requestFocus()
        view.requestPointerCapture()
        return true
    }

    override fun onPointerCaptureChanged(hasCapture: Boolean) {
        super.onPointerCaptureChanged(hasCapture)
        if (!hasCapture) {
            flushMouse()
            if (mouseButtons != 0) {
                mouseButtons = 0
                mouse?.invokeMethod("buttons", 0)
            }
            mouse?.invokeMethod("released", null)
        }
    }

    /** A captured mouse's event: moves add up until the next turn of the
     * loop (Android already batches them per frame), buttons and the wheel
     * go at once, after the moves before them. */
    private fun capturedMouse(event: android.view.MotionEvent): Boolean {
        if (!event.isFromSource(android.view.InputDevice.SOURCE_MOUSE_RELATIVE)) return false
        when (event.actionMasked) {
            android.view.MotionEvent.ACTION_SCROLL -> {
                flushMouse()
                val dy = event.getAxisValue(android.view.MotionEvent.AXIS_VSCROLL)
                val dx = event.getAxisValue(android.view.MotionEvent.AXIS_HSCROLL)
                if (dx != 0f || dy != 0f) mouse?.invokeMethod("wheel", listOf(dx.toDouble(), dy.toDouble()))
            }
            else -> {
                for (i in 0 until event.historySize) {
                    mouseDx += event.getHistoricalX(i)
                    mouseDy += event.getHistoricalY(i)
                }
                mouseDx += event.x
                mouseDy += event.y
                // Android's buttons as RFB's bits: left, middle, right, back,
                // forward.
                var mask = 0
                val held = event.buttonState
                if (held and android.view.MotionEvent.BUTTON_PRIMARY != 0) mask = mask or 1
                if (held and android.view.MotionEvent.BUTTON_TERTIARY != 0) mask = mask or 2
                if (held and android.view.MotionEvent.BUTTON_SECONDARY != 0) mask = mask or 4
                if (held and android.view.MotionEvent.BUTTON_BACK != 0) mask = mask or (1 shl 7)
                if (held and android.view.MotionEvent.BUTTON_FORWARD != 0) mask = mask or (1 shl 8)
                if (mask != mouseButtons) {
                    flushMouse()
                    mouseButtons = mask
                    mouse?.invokeMethod("buttons", mask)
                } else if (!mouseFlushing && (mouseDx != 0f || mouseDy != 0f)) {
                    mouseFlushing = true
                    window.decorView.post { flushMouse() }
                }
            }
        }
        return true
    }

    private fun flushMouse() {
        mouseFlushing = false
        if (mouseDx == 0f && mouseDy == 0f) return
        mouse?.invokeMethod("move", listOf(mouseDx.toDouble(), mouseDy.toDouble()))
        mouseDx = 0f
        mouseDy = 0f
    }

    // Game controllers, while an agent session is in front (Dart turns this
    // on): each one's whole state goes to Dart when it changes, in the web's
    // standard layout (buttons as bits; sticks -32767 to 32767, down and
    // right positive; triggers 0 to 255), for the computer to play as a
    // controller plugged into it.
    private var padsOn = false
    private var pads: MethodChannel? = null
    /** Whether a controller's first touch is said, and which were. */
    private var padsWatch = false
    private val padsSeen = HashSet<Int>()

    /** A controller touched for the first time this session: Dart says
     *  whether it plays on the computer. */
    private fun notePad(device: android.view.InputDevice?, fromPad: Boolean) {
        if (!fromPad || device == null || !padsSeen.add(device.id)) return
        pads?.invokeMethod("seen", "${device.name} (${device.motionRanges.size} axes)")
    }

    /** A controller disconnected (Bluetooth off, out of range): gone there
     * too, rather than left plugged in with what it last held. */
    private val padListener = object : android.hardware.input.InputManager.InputDeviceListener {
        override fun onInputDeviceAdded(deviceId: Int) {}
        override fun onInputDeviceChanged(deviceId: Int) {}
        override fun onInputDeviceRemoved(deviceId: Int) {
            val pad = padsByDevice.remove(deviceId) ?: return
            pads?.invokeMethod("gone", pad.index)
        }
    }

    /** A controller's state: its buttons, its D-pad from a hat, its axes. */
    private class Pad(val index: Int) {
        var buttons = 0
        var hat = 0
        val sticks = IntArray(4)
        val triggers = IntArray(2)
        var sent: List<Any>? = null
    }
    private val padsByDevice = HashMap<Int, Pad>()

    private fun padFor(deviceId: Int): Pad =
        padsByDevice.getOrPut(deviceId) {
            Pad((0..15).first { i -> padsByDevice.values.none { it.index == i } })
        }

    private fun sendPad(pad: Pad) {
        val state = listOf(pad.index, pad.buttons or pad.hat, pad.sticks.toList(), pad.triggers.toList())
        if (state == pad.sent) return
        pad.sent = state
        pads?.invokeMethod(
            "pad",
            mapOf(
                "pad" to pad.index,
                "buttons" to (pad.buttons or pad.hat),
                "sticks" to pad.sticks.toList(),
                "triggers" to pad.triggers.toList(),
            ),
        )
    }

    private fun padKey(event: android.view.KeyEvent): Boolean {
        val fromPad = event.isFromSource(android.view.InputDevice.SOURCE_GAMEPAD) ||
            event.isFromSource(android.view.InputDevice.SOURCE_JOYSTICK)
        if (!fromPad) return false
        val bit = when (event.keyCode) {
            android.view.KeyEvent.KEYCODE_BUTTON_A -> 0
            android.view.KeyEvent.KEYCODE_BUTTON_B -> 1
            android.view.KeyEvent.KEYCODE_BUTTON_X -> 2
            android.view.KeyEvent.KEYCODE_BUTTON_Y -> 3
            android.view.KeyEvent.KEYCODE_BUTTON_L1 -> 4
            android.view.KeyEvent.KEYCODE_BUTTON_R1 -> 5
            android.view.KeyEvent.KEYCODE_BUTTON_L2 -> 6
            android.view.KeyEvent.KEYCODE_BUTTON_R2 -> 7
            android.view.KeyEvent.KEYCODE_BUTTON_SELECT -> 8
            android.view.KeyEvent.KEYCODE_BUTTON_START -> 9
            android.view.KeyEvent.KEYCODE_BUTTON_THUMBL -> 10
            android.view.KeyEvent.KEYCODE_BUTTON_THUMBR -> 11
            android.view.KeyEvent.KEYCODE_DPAD_UP -> 12
            android.view.KeyEvent.KEYCODE_DPAD_DOWN -> 13
            android.view.KeyEvent.KEYCODE_DPAD_LEFT -> 14
            android.view.KeyEvent.KEYCODE_DPAD_RIGHT -> 15
            android.view.KeyEvent.KEYCODE_BUTTON_MODE -> 16
            // Back on a controller (some send it for Select).
            android.view.KeyEvent.KEYCODE_BACK -> 8
            else -> return false
        }
        val pad = padFor(event.deviceId)
        pad.buttons = when (event.action) {
            android.view.KeyEvent.ACTION_DOWN -> pad.buttons or (1 shl bit)
            android.view.KeyEvent.ACTION_UP -> pad.buttons and (1 shl bit).inv()
            else -> pad.buttons
        }
        sendPad(pad)
        return true
    }

    private fun padMotion(event: android.view.MotionEvent): Boolean {
        if (!event.isFromSource(android.view.InputDevice.SOURCE_JOYSTICK) ||
            event.action != android.view.MotionEvent.ACTION_MOVE
        ) {
            return false
        }
        val pad = padFor(event.deviceId)
        val axis = { a: Int -> event.getAxisValue(a) }
        val stick = { a: Int -> (axis(a).coerceIn(-1f, 1f) * 32767).toInt() }
        pad.sticks[0] = stick(android.view.MotionEvent.AXIS_X)
        pad.sticks[1] = stick(android.view.MotionEvent.AXIS_Y)
        pad.sticks[2] = stick(android.view.MotionEvent.AXIS_Z)
        pad.sticks[3] = stick(android.view.MotionEvent.AXIS_RZ)
        val trigger = { a: Int, b: Int -> (maxOf(axis(a), axis(b)).coerceIn(0f, 1f) * 255).toInt() }
        pad.triggers[0] = trigger(android.view.MotionEvent.AXIS_LTRIGGER, android.view.MotionEvent.AXIS_BRAKE)
        pad.triggers[1] = trigger(android.view.MotionEvent.AXIS_RTRIGGER, android.view.MotionEvent.AXIS_GAS)
        // A D-pad reported as a hat, as most are.
        val hx = axis(android.view.MotionEvent.AXIS_HAT_X)
        val hy = axis(android.view.MotionEvent.AXIS_HAT_Y)
        pad.hat = (if (hy < -0.5f) 1 shl 12 else 0) or (if (hy > 0.5f) 1 shl 13 else 0) or
            (if (hx < -0.5f) 1 shl 14 else 0) or (if (hx > 0.5f) 1 shl 15 else 0)
        sendPad(pad)
        return true
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // A chat notification's Open: that session's chat.
        intent.getStringExtra(ChatAlerts.OPEN_KEY)?.let {
            chatChannel?.invokeMethod("open", it)
            return
        }
        val shortcut = readShortcut(intent)
        if (shortcut != null) {
            intents?.invokeMethod("opened", shortcut)
        } else {
            readOpenedFileInBackground(intent)
        }
    }

    /**
     * Reads an opened or shared file off the main thread (a file from a cloud
     * provider can take a while), then hands it to Dart: held for its first
     * ask, or sent straight over once it has asked.
     */
    private fun readOpenedFileInBackground(intent: Intent?) {
        if (intent?.action != Intent.ACTION_VIEW && intent?.action != Intent.ACTION_SEND) return
        Thread {
            val opened = readOpenedFile(intent) ?: return@Thread
            runOnUiThread {
                if (pendingTaken) {
                    intents?.invokeMethod("opened", opened)
                } else {
                    pendingOpen = opened
                }
            }
        }.start()
    }

    /**
     * The name and contents of a file opened (VIEW) or shared (SEND) with
     * Periscope, or null for any other intent. Import files are tiny; one
     * over a megabyte is not one of them and is left alone.
     */
    private fun readOpenedFile(intent: Intent?): Map<String, Any>? {
        // A link to a machine rather than a file: Dart reads it.
        val link = intent?.data
        val scheme = link?.scheme?.lowercase()
        if (intent?.action == Intent.ACTION_VIEW && link != null &&
            (scheme == "ssh" || scheme == "vnc" || scheme == "rdp" || scheme == "periscope")
        ) {
            return mapOf("link" to link.toString())
        }
        val uri: Uri = when (intent?.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
            }
            else -> null
        } ?: return null
        // A file:// link into Periscope's own storage would have it read its
        // private files on another app's say-so.
        if (uri.scheme == "file") {
            val path = uri.path?.let { File(it).canonicalPath } ?: return null
            val own = listOfNotNull(
                File(applicationInfo.dataDir),
                getExternalFilesDir(null)?.parentFile,
            ).map { it.canonicalPath }
            if (own.any { path == it || path.startsWith("$it/") }) return null
        }
        return try {
            val bytes = contentResolver.openInputStream(uri)?.use { input ->
                val out = java.io.ByteArrayOutputStream()
                val buffer = ByteArray(8192)
                var total = 0
                while (true) {
                    val n = input.read(buffer)
                    if (n < 0) break
                    total += n
                    if (total > 1_000_000) return null
                    out.write(buffer, 0, n)
                }
                out.toByteArray()
            } ?: return null
            val name = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null }
                ?: uri.lastPathSegment ?: "file.rdp"
            mapOf("name" to name, "bytes" to bytes)
        } catch (e: Exception) {
            null
        }
    }

    @Suppress("DEPRECATION")
    private fun setLowLatency(on: Boolean) {
        if (!on) {
            wifiLock?.release()
            wifiLock = null
            return
        }
        if (wifiLock != null) return
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            WifiManager.WIFI_MODE_FULL_LOW_LATENCY
        } else {
            WifiManager.WIFI_MODE_FULL_HIGH_PERF
        }
        wifiLock = wifi.createWifiLock(mode, "periscope-session").apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    override fun onDestroy() {
        // The engine goes with it: a chat reply typed after can't reach it.
        HelpAlerts.onReply = null
        setLowLatency(false)
        try {
            unregisterReceiver(pipDisconnect)
        } catch (_: IllegalArgumentException) {
        }
        // The engine, and every session in it, goes with a finishing activity.
        if (isFinishing) {
            SessionService.onDisconnectAll = null
            SessionService.hide(this)
        }
        super.onDestroy()
    }

    /** Saves [file] as [name] in the picked folder [tree] (in [folder]
     *  inside it, `/`-separated, made as needed); where it went, shown. */
    private fun saveToFolder(file: File, name: String, tree: Uri, folder: String?): String {
        var parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        for (part in folder?.split('/')?.filter { it.isNotEmpty() } ?: emptyList()) {
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(
                tree, DocumentsContract.getDocumentId(parent),
            )
            val found = contentResolver.query(
                children,
                arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_MIME_TYPE,
                ),
                null, null, null,
            )?.use { c ->
                var id: String? = null
                while (id == null && c.moveToNext()) {
                    if (c.getString(1) == part && c.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) {
                        id = c.getString(0)
                    }
                }
                id
            }
            parent = if (found != null) {
                DocumentsContract.buildDocumentUriUsingTree(tree, found)
            } else {
                DocumentsContract.createDocument(contentResolver, parent, DocumentsContract.Document.MIME_TYPE_DIR, part)
                    ?: throw IOException("could not make the folder $part")
            }
        }
        val made = DocumentsContract.createDocument(contentResolver, parent, "application/octet-stream", name)
            ?: throw IOException("could not make the file")
        contentResolver.openOutputStream(made, "wt")?.use { out ->
            file.inputStream().use { it.copyTo(out) }
        } ?: throw IOException("could not open the file")
        val shown = contentResolver.query(made, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }
        return listOfNotNull(folder?.takeIf { it.isNotEmpty() }, shown ?: name).joinToString("/")
    }

    /** Get Help's calls from Dart (lib/core/platform/help_device.dart). */
    private fun storageAccess(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            android.os.Environment.isExternalStorageManager()
        } else {
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
        }

    private fun onHelp(method: String, args: Any?, result: MethodChannel.Result) {
        val a = args as? Map<*, *> ?: emptyMap<String, Any>()
        fun d(key: String) = (a[key] as? Number)?.toDouble() ?: 0.0
        fun i(key: String) = (a[key] as? Number)?.toInt() ?: 0
        when (method) {
            "device" -> {
                val (w, h) = HelpCapture.realSize(this)
                result.success(mapOf(
                    "model" to Build.MODEL,
                    "manufacturer" to Build.MANUFACTURER,
                    "release" to Build.VERSION.RELEASE,
                    "sdk" to Build.VERSION.SDK_INT,
                    "width" to w,
                    "height" to h,
                ))
            }
            "controlEnabled" -> result.success(HelpControl.enabled(this))
            // On a call (a phone or app call) on Android 16 or later, which
            // won't let an accessibility service be turned on during one.
            "callBlocksControl" -> {
                val mode = getSystemService(android.media.AudioManager::class.java).mode
                val onCall = mode == android.media.AudioManager.MODE_IN_CALL || mode == android.media.AudioManager.MODE_IN_COMMUNICATION
                result.success(onCall && Build.VERSION.SDK_INT >= 36)
            }
            "openControlSettings" -> {
                startActivity(Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                result.success(null)
            }
            "startCapture" -> {
                if (HelpCapture.running) {
                    result.success(true)
                    return
                }
                pendingCapture?.first?.success(false)
                pendingCapture = Pair(result, a)
                val manager = getSystemService(android.media.projection.MediaProjectionManager::class.java)
                // The whole screen, not "a single app": the helper follows
                // the person from app to app (Android 14 offers both).
                val ask = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
                    manager.createScreenCaptureIntent(android.media.projection.MediaProjectionConfig.createConfigForDefaultDisplay())
                else manager.createScreenCaptureIntent()
                @Suppress("DEPRECATION")
                startActivityForResult(ask, HELP_CAPTURE_REQUEST)
            }
            "stopCapture" -> {
                // Asked while Android still asks the person: the share is
                // off before it starts (Start Now then does nothing).
                pendingCapture?.first?.success(false)
                pendingCapture = null
                HelpPointer.remove()
                HelpDraw.remove()
                HelpCaptureService.stop(this)
                result.success(null)
            }
            // Get Help on: kept in the foreground, with its notification,
            // until it ends (see HelpCaptureService).
            "keepSession" -> {
                HelpCaptureService.keep(this, HelpCaptureService.Kept(
                    a["title"] as? String ?: "",
                    a["text"] as? String ?: "",
                    a["stop"] as? String ?: "",
                    a["channel"] as? String ?: "",
                ))
                result.success(null)
            }
            // The session's over: nothing shared or kept, nothing to say,
            // control turned off and its password forgotten; what Periscope
            // is still allowed that Android won't let it turn off itself.
            "endSession" -> {
                pendingCapture?.first?.success(false)
                pendingCapture = null
                HelpPointer.remove()
                HelpDraw.remove()
                HelpCaptureService.end(this)
                HelpAlerts.clear(this)
                HelpControl.instance?.done()
                result.success(mapOf(
                    "allFiles" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && android.os.Environment.isExternalStorageManager()),
                    "overlay" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && android.provider.Settings.canDrawOverlays(this)),
                ))
            }
            // What's still allowed, checked again (back from Settings).
            "stillAllowed" -> result.success(mapOf(
                "control" to HelpControl.enabled(this),
                "allFiles" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && android.os.Environment.isExternalStorageManager()),
                "overlay" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && android.provider.Settings.canDrawOverlays(this)),
            ))
            "openAllFilesSettings" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    try {
                        startActivity(Intent(android.provider.Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, android.net.Uri.parse("package:$packageName")))
                    } catch (e: android.content.ActivityNotFoundException) {
                        startActivity(Intent(android.provider.Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
                    }
                }
                result.success(null)
            }
            // Android 13 and later: asked on the way into Get Help, so its
            // notification (with Stop) shows. Whether it may.
            "askNotifications" -> {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                    checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
                    result.success(true)
                } else {
                    pendingNotifications?.success(false)
                    pendingNotifications = result
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 79)
                }
            }
            // While the person is in another app: the helper asking again,
            // or chat (answered from the notification).
            "alert" -> {
                (a["ended"] as? String)?.takeIf { it.isNotEmpty() }?.let { HelpAlerts.endedText = it }
                HelpAlerts.show(
                    this,
                    a["kind"] as? String ?: "chat",
                    a["title"] as? String ?: "",
                    a["text"] as? String ?: "",
                    a["channel"] as? String ?: "",
                    a["reply"] as? String ?: "",
                )
                result.success(null)
            }
            "clearAlerts" -> {
                HelpAlerts.clear(this)
                result.success(null)
            }
            "toBack" -> {
                moveTaskToBack(true)
                result.success(null)
            }
            // Copies off the main thread: a big file would freeze the app.
            "saveDownload" -> {
                val path = a["path"] as? String ?: ""
                Thread { HelpFiles.saveToDownloads(this, path).also { saved -> runOnUiThread { result.success(saved) } } }.start()
            }
            // The phone's storage, for a helper to browse (All files access
            // on Android 11 and later; the storage permission before).
            "storageAccess" -> result.success(storageAccess())
            "askStorage" -> {
                if (storageAccess()) {
                    result.success(true)
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    val app = Intent(android.provider.Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, android.net.Uri.parse("package:$packageName"))
                    try {
                        startActivity(app)
                    } catch (e: android.content.ActivityNotFoundException) {
                        startActivity(Intent(android.provider.Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
                    }
                    // Checked again on coming back.
                    result.success(false)
                } else {
                    pendingStorage?.success(false)
                    pendingStorage = result
                    requestPermissions(arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE, Manifest.permission.WRITE_EXTERNAL_STORAGE), 77)
                }
            }
            "storagePaths" -> {
                @Suppress("DEPRECATION")
                result.success(mapOf(
                    "root" to android.os.Environment.getExternalStorageDirectory().absolutePath,
                    "downloads" to android.os.Environment.getExternalStoragePublicDirectory(android.os.Environment.DIRECTORY_DOWNLOADS).absolutePath,
                ))
            }
            "scanFile" -> {
                val path = a["path"] as? String ?: ""
                android.media.MediaScannerConnection.scanFile(this, arrayOf(path), null) { _, uri ->
                    runOnUiThread { result.success(uri?.toString()) }
                }
            }
            "canPoint" -> result.success(HelpPointer.possible(this))
            "openPointSettings" -> {
                HelpPointer.openSettings(this)
                result.success(null)
            }
            "point" -> {
                HelpPointer.show(this, d("x"), d("y"))
                result.success(null)
            }
            // The helper's drawing, with who's drawing in the person's words.
            "draw" -> {
                HelpDraw.show(this, a["json"] as? String ?: "", a["pill"] as? String ?: "")
                result.success(null)
            }
            "startSound" -> result.success(HelpCapture.startSound())
            "stopSound" -> {
                HelpCapture.stopSound()
                result.success(null)
            }
            "openFile" -> result.success(HelpFiles.open(this, a["uri"] as? String ?: "", a["name"] as? String ?: ""))
            "pickFiles" -> {
                pendingPick?.first?.success(emptyList<String>())
                pendingPick = Pair(result, java.io.File(a["dest"] as? String ?: ""))
                val pick = Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("*/*")
                    .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                @Suppress("DEPRECATION")
                startActivityForResult(pick, HELP_PICK_REQUEST)
            }
            "gesture" -> {
                val c = HelpControl.instance
                if (c == null) {
                    result.success(false)
                    return
                }
                @Suppress("UNCHECKED_CAST")
                val done = when (a["kind"]) {
                    "tap" -> c.tap(d("x"), d("y"))
                    "longPress" -> c.longPress(d("x"), d("y"), i("ms"))
                    "swipe" -> c.swipe(
                        (a["xs"] as? List<Number>)?.map { it.toDouble() } ?: emptyList(),
                        (a["ys"] as? List<Number>)?.map { it.toDouble() } ?: emptyList(),
                        i("ms"),
                    )
                    "scroll" -> c.scroll(d("x"), d("y"), i("dx"), i("dy"))
                    "text" -> c.text(a["text"] as? String ?: "")
                    "key" -> c.key(a["key"] as? String ?: "")
                    else -> false
                }
                result.success(done)
            }
            else -> result.notImplemented()
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == HELP_PICK_REQUEST) {
            val (result, dest) = pendingPick ?: return
            pendingPick = null
            val uris = mutableListOf<android.net.Uri>()
            if (resultCode == RESULT_OK) {
                data?.clipData?.let { c -> for (i in 0 until c.itemCount) uris.add(c.getItemAt(i).uri) }
                if (uris.isEmpty()) data?.data?.let { uris.add(it) }
            }
            if (uris.isEmpty()) {
                result.success(emptyList<String>())
                return
            }
            Thread { HelpFiles.copyInto(this, uris, dest).also { names -> runOnUiThread { result.success(names) } } }.start()
            return
        }
        if (requestCode == HELP_CAPTURE_REQUEST) {
            val (result, words) = pendingCapture ?: return
            pendingCapture = null
            if (resultCode != RESULT_OK || data == null) {
                result.success(false)
                return
            }
            HelpCaptureService.start(
                this, resultCode, data,
                words["title"] as? String ?: "",
                words["text"] as? String ?: "",
                words["stop"] as? String ?: "",
                words["channel"] as? String ?: "Screen Sharing (Get Help)",
            )
            result.success(true)
            return
        }
        if (requestCode == FOLDER_REQUEST) {
            val result = pendingFolder ?: return
            pendingFolder = null
            val tree = data?.data
            if (resultCode != RESULT_OK || tree == null) {
                result.success(null)
                return
            }
            // Kept across restarts, for saving into it without asking.
            contentResolver.takePersistableUriPermission(
                tree,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
            val doc = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
            val name = contentResolver.query(doc, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null }
            result.success(mapOf("uri" to tree.toString(), "name" to (name ?: tree.lastPathSegment ?: "")))
            return
        }
        if (requestCode != SAVE_REQUEST) return
        val (file, result) = pendingSave ?: return
        pendingSave = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        Thread {
            try {
                contentResolver.openOutputStream(uri, "wt")?.use { out ->
                    file.inputStream().use { it.copyTo(out) }
                } ?: throw IOException("could not open the file")
                val shown = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                    ?.use { if (it.moveToFirst()) it.getString(0) else null }
                runOnUiThread { result.success(shown ?: uri.lastPathSegment ?: "") }
            } catch (e: Exception) {
                runOnUiThread { result.error("save_failed", e.message, null) }
            }
        }.start()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 71 && grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            SessionService.repost(this)
        }
        if (requestCode == 73) {
            pendingMicrophone?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pendingMicrophone = null
        }
        if (requestCode == 77) {
            pendingStorage?.success(storageAccess())
            pendingStorage = null
        }
        if (requestCode == 79) {
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) SessionService.repost(this)
            pendingNotifications?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pendingNotifications = null
        }
    }

    /**
     * Android 13 and later hide the sessions notification unless the app may
     * post notifications. Asked once, when a session is first up and running
     * (not while it is still asking about certificates); the service keeps
     * sessions alive either way.
     */
    private fun askForNotificationsOnce() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        val prefs = getSharedPreferences("periscope", Context.MODE_PRIVATE)
        if (prefs.getBoolean("askedNotifications", false)) return
        prefs.edit().putBoolean("askedNotifications", true).apply()
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 71)
    }

    /**
     * Puts a finished download where people look for downloads.
     *
     * Android 10 and later: the shared Downloads collection through MediaStore,
     * which needs no permission. Android 8 and 9 would need a storage
     * permission for that, so there the file goes to the app's own Downloads
     * folder instead and the returned path says so.
     */
    private fun saveToDownloads(source: File, name: String, folder: String? = null): String {
        // Only plain folder names: nothing that climbs out of Downloads.
        val sub = folder
            ?.split('/')
            ?.filter { it.isNotBlank() && it != "." && it != ".." }
            ?.joinToString("/")
            ?.takeIf { it.isNotEmpty() }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, name)
                put(MediaStore.Downloads.IS_PENDING, 1)
                if (sub != null) {
                    put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/$sub")
                }
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IOException("could not create the download")
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    source.inputStream().use { it.copyTo(out) }
                } ?: throw IOException("could not open the download")
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            return if (sub == null) "Downloads/$name" else "Downloads/$sub/$name"
        }
        val base = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: filesDir
        val dir = if (sub == null) base else File(base, sub).apply { mkdirs() }
        val target = File(dir, name)
        source.copyTo(target, overwrite = true)
        return target.absolutePath
    }

    companion object {
        private const val SAVE_REQUEST = 72
        private const val FOLDER_REQUEST = 74
        private const val HELP_CAPTURE_REQUEST = 75
        private const val HELP_PICK_REQUEST = 76
        /** A launcher shortcut or the tile: connect to, or wake, a host. */
        const val ACTION_CONNECT = "app.periscope.CONNECT"
        const val ACTION_WAKE = "app.periscope.WAKE"
        const val EXTRA_HOST = "host"
        /** The picture-in-picture window's Disconnect button. */
        private const val PIP_DISCONNECT = "app.periscope.PIP_DISCONNECT"
    }

    /** A shortcut's or the tile's request, for Dart. */
    private fun readShortcut(intent: Intent?): Map<String, Any>? {
        val action = when (intent?.action) {
            ACTION_CONNECT -> "connect"
            ACTION_WAKE -> "wake"
            else -> return null
        }
        val host = intent.getStringExtra(EXTRA_HOST) ?: return null
        return mapOf("shortcut" to action, "host" to host)
    }

    private fun shortcutIntent(action: String, hostId: String): Intent =
        Intent(this, MainActivity::class.java)
            .setAction(if (action == "wake") ACTION_WAKE else ACTION_CONNECT)
            .putExtra(EXTRA_HOST, hostId)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)

    private fun shortcutInfo(item: Map<*, *>): ShortcutInfoCompat? {
        val id = item["id"] as? String ?: return null
        val host = item["host"] as? String ?: return null
        val label = item["label"] as? String ?: return null
        val action = item["action"] as? String ?: "connect"
        val icon = when {
            action == "wake" -> R.drawable.ic_shortcut_wake
            item["terminal"] == true -> R.drawable.ic_shortcut_terminal
            else -> R.drawable.ic_shortcut_connect
        }
        return ShortcutInfoCompat.Builder(this, id)
            .setShortLabel(label)
            .setLongLabel((item["longLabel"] as? String) ?: label)
            .setIcon(IconCompat.createWithResource(this, icon))
            .setIntent(shortcutIntent(action, host))
            .build()
    }
}

/**
 * A printout (Remote Printing) for Android's print system: the PDF's bytes
 * copied to the print spooler as they are. Periscope never draws or reads
 * the PDF itself; the system's print service does, in its own process.
 */
private class PdfPrintAdapter(private val file: File, private val name: String) : PrintDocumentAdapter() {
    override fun onLayout(
        oldAttributes: PrintAttributes?,
        newAttributes: PrintAttributes,
        cancellationSignal: CancellationSignal?,
        callback: LayoutResultCallback,
        extras: Bundle?,
    ) {
        if (cancellationSignal?.isCanceled == true) {
            callback.onLayoutCancelled()
            return
        }
        val info = PrintDocumentInfo.Builder(name)
            .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT)
            .build()
        callback.onLayoutFinished(info, oldAttributes != newAttributes)
    }

    override fun onWrite(
        pages: Array<out PageRange>?,
        destination: ParcelFileDescriptor,
        cancellationSignal: CancellationSignal?,
        callback: WriteResultCallback,
    ) {
        // Up to 100 MB: copied off the main thread.
        Thread {
            try {
                FileInputStream(file).use { input ->
                    FileOutputStream(destination.fileDescriptor).use { output -> input.copyTo(output) }
                }
                if (cancellationSignal?.isCanceled == true) {
                    callback.onWriteCancelled()
                } else {
                    callback.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                }
            } catch (e: Exception) {
                callback.onWriteFailed(e.message)
            }
        }.start()
    }
}

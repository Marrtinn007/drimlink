package com.drimlink.ble

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.Application
import android.app.KeyguardManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.media.AudioAttributes
import android.media.ExifInterface
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.media.RingtoneManager
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.os.SystemClock
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.graphics.drawable.IconCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

private class AndroidBatchJob(
    val peripheralId: String,
    val chunks: List<ByteArray>,
    private val completion: (String?) -> Unit
) {
    var nextIndex: Int = 0
    var awaitingAck: Boolean = false
    val barrierInterval: Int = 12
    var timeoutRunnable: Runnable? = null
    private val finished = AtomicBoolean(false)

    fun finishOnce(err: String?) {
        if (finished.compareAndSet(false, true)) {
            completion(err)
        }
    }
}

/**
 * Full cross-platform Android Dual-Role BLE engine (iOS <-> Android and Android <-> Android),
 * Local Notifications, Custom MediaStore Photo Picker, Compression, Save & Share bridge.
 */
@SuppressLint("MissingPermission")
class DrimLinkBlePlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    ActivityAware,
    PluginRegistry.RequestPermissionsResultListener,
    PluginRegistry.ActivityResultListener,
    PluginRegistry.NewIntentListener,
    Application.ActivityLifecycleCallbacks {

    companion object {
        private const val MANUFACTURER_ID = 0xD71A
        private const val REQ_BLE_PERMS = 7401
        private const val REQ_PHOTO_PERMS = 7402
        private const val REQ_NOTIF_PERMS = 7403
        private const val REQ_AUDIO_PERMS = 7404
        private const val REQ_CAM_PERM = 7405
        private const val REQ_MIC_PERM = 7406
        private const val REQ_CONFIRM_CREDENTIAL = 7407
        // Android silently blocks an app that restarts scanning 5 times in 30 seconds.
        private const val SCAN_MODE_DELAY_MS = 8000L
        private const val FAST_SEARCH_MS = 15000L
        private const val CHANNEL_MESSAGES = "drimlink_messages"
        private const val CHANNEL_SOS = "drimlink_sos"
    }

    private lateinit var context: Context
    private lateinit var methodChannel: MethodChannel
    private lateinit var eventChannel: EventChannel
    private var eventSink: EventChannel.EventSink? = null
    private var activity: Activity? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var startedActivityCount: Int = 0
    private var lifecycleRegistered: Boolean = false

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newFixedThreadPool(2)

    // Bluetooth state
    private var bluetoothManager: BluetoothManager? = null
    private var bluetoothAdapter: BluetoothAdapter? = null
    private var scanner: BluetoothLeScanner? = null
    private var advertiser: BluetoothLeAdvertiser? = null
    private var gattServer: BluetoothGattServer? = null

    private var serviceUUID: UUID? = null
    private var ingressCharUUID: UUID? = null
    private var identityCharUUID: UUID? = null
    private var localUserId: String = ""
    private var shouldRunDualRole: Boolean = false
    private var isScanning: Boolean = false
    private var scanMode: Int = ScanSettings.SCAN_MODE_LOW_LATENCY
    private var runInBackground: Boolean = false
    private var fastUntil: Long = 0L
    private var isAdvertising: Boolean = false
    private var gattServiceAdded: Boolean = false

    // Peer caches
    private val devices = ConcurrentHashMap<String, BluetoothDevice>()
    private val gattClients = ConcurrentHashMap<String, BluetoothGatt>()
    private val ingressChars = ConcurrentHashMap<String, BluetoothGattCharacteristic>()
    private val peerUserIds = ConcurrentHashMap<String, String>()
    private val negotiatedWriteLen = ConcurrentHashMap<String, Int>()
    private val lastDiscoveryEmit = ConcurrentHashMap<String, Long>()

    // Pending async callbacks
    private val pendingPrepares = ConcurrentHashMap<String, MutableList<(Map<String, Any?>?, String?) -> Unit>>()
    private val prepareTimeouts = ConcurrentHashMap<String, Runnable>()
    private val activeBatchJobs = ConcurrentHashMap<String, AndroidBatchJob>()

    private var pendingBlePermResult: MethodChannel.Result? = null
    private var pendingPhotoPermResult: MethodChannel.Result? = null
    private var pendingNotifPermResult: MethodChannel.Result? = null
    private var pendingAudioPermResult: MethodChannel.Result? = null
    private var pendingCamPermResult: MethodChannel.Result? = null
    private var pendingMicPermResult: MethodChannel.Result? = null
    private var pendingBiometricResult: MethodChannel.Result? = null
    private var pendingNotificationTap: Map<String, Any>? = null
    private var pendingStartAfterBlePerm: (() -> Unit)? = null
    private val permPrefs by lazy {
        context.getSharedPreferences("drimlink_perm_prefs", Context.MODE_PRIVATE)
    }

    // Offline Voice Messages (MediaRecorder / MediaPlayer)
    private var mediaRecorder: MediaRecorder? = null
    private var voiceRecordFile: File? = null
    private var voiceRecordStartedAtMs: Long = 0L
    private var mediaPlayer: MediaPlayer? = null
    private var playingVoiceMsgId: String? = null
    private var playingTempFile: File? = null

    private var heartbeatRunnable: Runnable? = null

    // MARK: - FlutterPlugin

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methodChannel = MethodChannel(binding.binaryMessenger, "com.drimlink.ble/methods")
        methodChannel.setMethodCallHandler(this)
        eventChannel = EventChannel(binding.binaryMessenger, "com.drimlink.ble/events")
        eventChannel.setStreamHandler(this)

        bluetoothManager = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        bluetoothAdapter = bluetoothManager?.adapter
        ensureNotificationChannels()

        val app = context as? Application
        if (app != null && !lifecycleRegistered) {
            app.registerActivityLifecycleCallbacks(this)
            lifecycleRegistered = true
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stopHeartbeat()
        stopDualRoleInternal()
        cancelVoiceRecordInternal()
        stopVoicePlaybackInternal(emitEnded = false)
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        val app = context as? Application
        if (app != null && lifecycleRegistered) {
            app.unregisterActivityLifecycleCallbacks(this)
            lifecycleRegistered = false
        }
        ioExecutor.shutdownNow()
    }

    // MARK: - ActivityAware & Lifecycle

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        activityBinding = binding
        binding.addRequestPermissionsResultListener(this)
        binding.addActivityResultListener(this)
        binding.addOnNewIntentListener(this)
        handleNotificationIntent(binding.activity.intent)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activityBinding?.removeRequestPermissionsResultListener(this)
        activityBinding?.removeActivityResultListener(this)
        activityBinding?.removeOnNewIntentListener(this)
        activityBinding = null
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
        activityBinding = binding
        binding.addRequestPermissionsResultListener(this)
        binding.addActivityResultListener(this)
        binding.addOnNewIntentListener(this)
        handleNotificationIntent(binding.activity.intent)
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeRequestPermissionsResultListener(this)
        activityBinding?.removeActivityResultListener(this)
        activityBinding?.removeOnNewIntentListener(this)
        activityBinding = null
        activity = null
    }

    override fun onNewIntent(intent: Intent): Boolean {
        handleNotificationIntent(intent)
        return false
    }

    private fun handleNotificationIntent(intent: Intent?) {
        val convId = intent?.getStringExtra("drimlink_conv_id")?.trim()?.lowercase() ?: ""
        if (convId.isEmpty()) return
        val isGroup = intent?.getBooleanExtra("drimlink_is_group", false) ?: false
        intent?.removeExtra("drimlink_conv_id")
        intent?.removeExtra("drimlink_is_group")
        val payload: Map<String, Any> = mapOf(
            "type" to "notificationTapped",
            "conversationId" to convId,
            "isGroup" to isGroup
        )
        if (eventSink != null) {
            emitEvent(payload)
        } else {
            pendingNotificationTap = payload
        }
    }

    override fun onActivityCreated(a: Activity, savedInstanceState: Bundle?) {}
    override fun onActivityStarted(a: Activity) {
        startedActivityCount++
        mainHandler.removeCallbacks(applyScanMode)
        mainHandler.postDelayed(applyScanMode, SCAN_MODE_DELAY_MS)
    }
    override fun onActivityResumed(a: Activity) {}
    override fun onActivityPaused(a: Activity) {}
    override fun onActivityStopped(a: Activity) {
        startedActivityCount = max(0, startedActivityCount - 1)
        mainHandler.removeCallbacks(applyScanMode)
        mainHandler.postDelayed(applyScanMode, SCAN_MODE_DELAY_MS)
    }
    override fun onActivitySaveInstanceState(a: Activity, outState: Bundle) {}
    override fun onActivityDestroyed(a: Activity) {}

    // MARK: - EventChannel

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        emitAdapterState()
        pendingNotificationTap?.let { tap ->
            pendingNotificationTap = null
            emitEvent(tap)
        }
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        mainHandler.post {
            try {
                eventSink?.success(payload)
            } catch (_: Exception) {
            }
        }
    }

    private fun emitAdapterState() {
        val adapter = bluetoothAdapter
        val stateStr = when {
            adapter == null -> "unsupported"
            !hasBlePermissions() -> "unauthorized"
            adapter.isEnabled -> "poweredOn"
            else -> "poweredOff"
        }
        emitEvent(
            mapOf(
                "type" to "stateChanged",
                "centralState" to stateStr,
                "peripheralState" to stateStr,
                "isScanning" to isScanning,
                "isAdvertising" to isAdvertising
            )
        )
    }

    // MARK: - MethodChannel

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startDualRole" -> {
                val userId = call.argument<String>("userId")
                val serviceStr = call.argument<String>("serviceUuid")
                val ingressStr = call.argument<String>("ingressCharUuid")
                val identityStr = call.argument<String>("identityCharUuid")
                if (userId.isNullOrEmpty() || serviceStr.isNullOrEmpty() ||
                    ingressStr.isNullOrEmpty() || identityStr.isNullOrEmpty()
                ) {
                    result.error("INVALID_ARGS", "Missing startDualRole parameters", null)
                    return
                }
                localUserId = userId.lowercase()
                serviceUUID = UUID.fromString(serviceStr)
                ingressCharUUID = UUID.fromString(ingressStr)
                identityCharUUID = UUID.fromString(identityStr)
                runInBackground = call.argument<Boolean>("inBackground") ?: false
                shouldRunDualRole = true

                if (hasBlePermissions()) {
                    startDualRoleInternal()
                } else {
                    pendingStartAfterBlePerm = { startDualRoleInternal() }
                    requestBlePermissions()
                }
                emitAdapterState()
                result.success(true)
            }

            "stopDualRole" -> {
                shouldRunDualRole = false
                stopHeartbeat()
                stopDualRoleInternal()
                emitAdapterState()
                result.success(true)
            }

            "refreshScan" -> {
                if (shouldRunDualRole && hasBlePermissions() && bluetoothAdapter?.isEnabled == true) {
                    // A search that is already fast only needs more time, not a restart.
                    val alreadyFast = isScanning && scanMode == ScanSettings.SCAN_MODE_LOW_LATENCY
                    searchFast()
                    if (!alreadyFast) {
                        stopScanning()
                        startScanning()
                    }
                    if (!isAdvertising) startAdvertising()
                    syncConnectedPeersInternal()
                }
                emitAdapterState()
                result.success(true)
            }

            "syncConnectedPeers" -> {
                syncConnectedPeersInternal()
                result.success(true)
            }

            "connectAndPrepare" -> {
                val peripheralId = call.argument<String>("peripheralId")
                if (peripheralId.isNullOrEmpty()) {
                    result.error("INVALID_ARGS", "Missing peripheralId", null)
                    return
                }
                connectAndPreparePeripheral(peripheralId) { info, err ->
                    mainHandler.post {
                        if (err != null || info == null) {
                            result.error("CONNECT_FAILED", err ?: "Connect failed", null)
                        } else {
                            result.success(info)
                        }
                    }
                }
            }

            "writeChunk" -> {
                val peripheralId = call.argument<String>("peripheralId")
                val bytes = call.argument<ByteArray>("bytes")
                if (peripheralId.isNullOrEmpty() || bytes == null) {
                    result.error("INVALID_ARGS", "Missing peripheralId or bytes", null)
                    return
                }
                writeChunksBatch(peripheralId, listOf(bytes)) { err ->
                    mainHandler.post {
                        if (err != null) {
                            result.error("WRITE_FAILED", err, null)
                        } else {
                            result.success(true)
                        }
                    }
                }
            }

            "writeChunksBatch" -> {
                val peripheralId = call.argument<String>("peripheralId")
                val rawChunks = call.argument<List<ByteArray>>("chunks")
                if (peripheralId.isNullOrEmpty() || rawChunks.isNullOrEmpty()) {
                    result.error("INVALID_ARGS", "Missing peripheralId or chunks", null)
                    return
                }
                writeChunksBatch(peripheralId, rawChunks) { err ->
                    mainHandler.post {
                        if (err != null) {
                            result.error("BATCH_WRITE_FAILED", err, null)
                        } else {
                            result.success(true)
                        }
                    }
                }
            }

            // Notifications & Lifecycle
            "requestNotificationPermission" -> handleRequestNotificationPermission(result)
            "showLocalNotification" -> handleShowLocalNotification(call, result)
            "previewNotificationSound" -> handlePreviewNotificationSound(call, result)
            "getBatteryLevel" -> {
                val bm = context.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
                val level = bm?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1
                result.success(if (level in 0..100) level else null)
            }
            "isAppInForeground" -> result.success(startedActivityCount > 0)

            // Custom Photo Library Picker & Media Utilities
            "requestPhotoPermission" -> handleRequestPhotoPermission(result)
            "listPhotos" -> handleListPhotos(call, result)
            "getPhotoThumbnail" -> handleGetPhotoThumbnail(call, result)
            "getPhotoCompressed" -> handleGetPhotoCompressed(call, result)
            "compressImageBytes" -> handleCompressImageBytes(call, result)
            "saveImageToGallery" -> handleSaveImageToGallery(call, result)
            "shareImage" -> handleShareImage(call, result)
            "scanQrFromImageBytes" -> result.success(null) // Dart uses MobileScannerController.analyzeImage

            "getUiPreferences" -> result.success(
                mapOf(
                    "reduceTransparency" to false,
                    "reduceMotion" to false
                )
            )

            // P2P Wi-Fi Burst safe stubs on Android (seamlessly falls back to BLE)
            "startWifiBurst" -> result.success(true)
            "stopWifiBurst" -> result.success(true)
            "sendWifiBurst" -> result.success(false)

            // Offline Voice Messages (MediaRecorder / MediaPlayer)
            "startVoiceRecord" -> handleStartVoiceRecord(result)
            "stopVoiceRecord" -> handleStopVoiceRecord(result)
            "cancelVoiceRecord" -> {
                cancelVoiceRecordInternal()
                result.success(true)
            }
            "playVoiceBytes" -> handlePlayVoiceBytes(call, result)
            "stopVoicePlayback" -> {
                stopVoicePlaybackInternal(emitEnded = true)
                result.success(true)
            }

            // Native Biometrics / Device Credential Lock & Offline Backup Share
            "canAuthenticateBiometrics" -> {
                val km = context.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                result.success(km?.isDeviceSecure == true)
            }
            "authenticateBiometrics" -> handleAuthenticateBiometrics(call, result)
            "shareTextFile" -> handleShareTextFile(call, result)

            // First-Launch Permissions Status & Requests
            "getPermissionsStatus" -> handleGetPermissionsStatus(result)
            "requestBluetoothPermission" -> {
                if (hasBlePermissions()) {
                    result.success("granted")
                } else if (activity == null) {
                    result.success("denied")
                } else {
                    pendingBlePermResult?.success("notDetermined")
                    pendingBlePermResult = result
                    markPermAsked("bt")
                    requestBlePermissions()
                }
            }
            "requestCameraPermission" -> handleRequestSinglePermission(
                Manifest.permission.CAMERA,
                REQ_CAM_PERM,
                result
            )
            "requestMicrophonePermission" -> handleRequestSinglePermission(
                Manifest.permission.RECORD_AUDIO,
                REQ_MIC_PERM,
                result
            )
            "openAppSettings" -> handleOpenAppSettings(result)

            else -> result.notImplemented()
        }
    }

    // MARK: - Permissions

    private fun requiredBlePermissions(): Array<String> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_ADVERTISE,
                Manifest.permission.BLUETOOTH_CONNECT
            )
        } else {
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }
    }

    private fun hasBlePermissions(): Boolean {
        return requiredBlePermissions().all {
            ContextCompat.checkSelfPermission(context, it) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun markPermAsked(key: String) {
        try {
            permPrefs.edit().putBoolean("asked_$key", true).apply()
        } catch (_: Exception) {
        }
    }

    private fun resolveDeniedOrPending(perms: Array<out String>): String {
        val act = activity ?: return "denied"
        val permanentlyDenied = perms.any {
            ContextCompat.checkSelfPermission(context, it) != PackageManager.PERMISSION_GRANTED &&
                !ActivityCompat.shouldShowRequestPermissionRationale(act, it)
        }
        return if (permanentlyDenied) "denied" else "notDetermined"
    }

    private fun requestBlePermissions() {
        val act = activity ?: return
        markPermAsked("bt")
        ActivityCompat.requestPermissions(act, requiredBlePermissions(), REQ_BLE_PERMS)
    }

    private fun photoReadPermission(): String {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_IMAGES
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ): Boolean {
        when (requestCode) {
            REQ_BLE_PERMS -> {
                val granted = grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }
                if (granted && shouldRunDualRole) {
                    pendingStartAfterBlePerm?.invoke()
                }
                pendingStartAfterBlePerm = null
                pendingBlePermResult?.success(if (granted) "granted" else resolveDeniedOrPending(permissions))
                pendingBlePermResult = null
                emitAdapterState()
                return true
            }

            REQ_PHOTO_PERMS -> {
                val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
                val status = if (granted) "authorized" else if (resolveDeniedOrPending(permissions) == "denied") "denied" else "notDetermined"
                pendingPhotoPermResult?.success(status)
                pendingPhotoPermResult = null
                return true
            }

            REQ_NOTIF_PERMS -> {
                val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
                pendingNotifPermResult?.success(granted)
                pendingNotifPermResult = null
                return true
            }

            REQ_AUDIO_PERMS -> {
                val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
                val cb = pendingAudioPermResult
                pendingAudioPermResult = null
                if (cb != null) {
                    if (granted) {
                        cb.success(startVoiceRecordNow())
                    } else {
                        cb.success(false)
                    }
                }
                return true
            }

            REQ_CAM_PERM -> {
                val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
                pendingCamPermResult?.success(if (granted) "granted" else resolveDeniedOrPending(permissions))
                pendingCamPermResult = null
                return true
            }

            REQ_MIC_PERM -> {
                val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
                pendingMicPermResult?.success(if (granted) "granted" else resolveDeniedOrPending(permissions))
                pendingMicPermResult = null
                return true
            }
        }
        return false
    }

    // MARK: - Dual-Role Start / Stop & Heartbeat

    private fun startDualRoleInternal() {
        if (bluetoothAdapter?.isEnabled != true) {
            emitAdapterState()
            return
        }
        if (runInBackground) DrimMeshService.start(context) else DrimMeshService.stop(context)
        searchFast()
        setupGattServer()
        startAdvertising()
        startScanning()
        startHeartbeat()
        syncConnectedPeersInternal()
        emitAdapterState()
    }

    private fun stopDualRoleInternal() {
        DrimMeshService.stop(context)
        mainHandler.removeCallbacks(applyScanMode)
        stopScanning()
        stopAdvertising()
        try {
            gattServer?.close()
        } catch (_: Exception) {
        }
        gattServer = null
        gattServiceAdded = false

        for ((_, gatt) in gattClients) {
            try {
                gatt.disconnect()
                gatt.close()
            } catch (_: Exception) {
            }
        }
        gattClients.clear()
        ingressChars.clear()
        negotiatedWriteLen.clear()
        val pendingJobs = activeBatchJobs.values.toList()
        activeBatchJobs.clear()
        for (job in pendingJobs) {
            job.timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
            job.timeoutRunnable = null
            job.finishOnce("BLE stopped")
        }
    }

    private fun startHeartbeat() {
        stopHeartbeat()
        val r = object : Runnable {
            override fun run() {
                if (!shouldRunDualRole) return
                syncConnectedPeersInternal()
                if (!isScanning && hasBlePermissions() && bluetoothAdapter?.isEnabled == true) {
                    startScanning()
                }
                if (!isAdvertising && hasBlePermissions() && bluetoothAdapter?.isEnabled == true) {
                    startAdvertising()
                }
                mainHandler.postDelayed(this, 6000L)
            }
        }
        heartbeatRunnable = r
        mainHandler.postDelayed(r, 6000L)
    }

    private fun stopHeartbeat() {
        heartbeatRunnable?.let { mainHandler.removeCallbacks(it) }
        heartbeatRunnable = null
    }

    private fun syncConnectedPeersInternal() {
        if (!shouldRunDualRole || !hasBlePermissions()) return
        val bm = bluetoothManager ?: return
        val connected = try {
            val a = bm.getConnectedDevices(BluetoothProfile.GATT)
            val b = bm.getConnectedDevices(BluetoothProfile.GATT_SERVER)
            (a + b).distinctBy { it.address }
        } catch (_: Exception) {
            emptyList()
        }
        for (dev in connected) {
            val addr = dev.address
            devices[addr] = dev
            val uid = peerUserIds[addr]
            if (uid != null) {
                emitEvent(
                    mapOf(
                        "type" to "peerDiscovered",
                        "peripheralId" to addr,
                        "userId" to uid,
                        "advName" to (dev.name ?: ""),
                        "rssi" to -55
                    )
                )
            }
        }
    }

    // MARK: - Peripheral Role (GATT Server + Advertising)

    private fun setupGattServer() {
        val bm = bluetoothManager ?: return
        val sUuid = serviceUUID ?: return
        val inUuid = ingressCharUUID ?: return
        val idUuid = identityCharUUID ?: return
        if (gattServer != null && gattServiceAdded) return

        try {
            gattServer?.close()
            val server = bm.openGattServer(context, gattServerCallback) ?: return
            gattServer = server

            val service = BluetoothGattService(sUuid, BluetoothGattService.SERVICE_TYPE_PRIMARY)
            val ingress = BluetoothGattCharacteristic(
                inUuid,
                BluetoothGattCharacteristic.PROPERTY_WRITE or
                    BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE,
                BluetoothGattCharacteristic.PERMISSION_WRITE
            )
            val identity = BluetoothGattCharacteristic(
                idUuid,
                BluetoothGattCharacteristic.PROPERTY_READ,
                BluetoothGattCharacteristic.PERMISSION_READ
            )
            service.addCharacteristic(ingress)
            service.addCharacteristic(identity)
            server.addService(service)
        } catch (e: Exception) {
            emitEvent(mapOf("type" to "error", "source" to "gattServer", "message" to (e.message ?: "GATT server error")))
        }
    }

    private val gattServerCallback = object : BluetoothGattServerCallback() {
        override fun onServiceAdded(status: Int, service: BluetoothGattService) {
            gattServiceAdded = (status == BluetoothGatt.GATT_SUCCESS)
            emitAdapterState()
        }

        override fun onCharacteristicReadRequest(
            device: BluetoothDevice,
            requestId: Int,
            offset: Int,
            characteristic: BluetoothGattCharacteristic
        ) {
            if (characteristic.uuid != identityCharUUID) {
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_FAILURE, offset, null)
                return
            }
            val data = "DL:$localUserId".toByteArray(Charsets.UTF_8)
            val sliced = if (offset >= data.size) ByteArray(0) else data.copyOfRange(offset, data.size)
            gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, sliced)
        }

        override fun onCharacteristicWriteRequest(
            device: BluetoothDevice,
            requestId: Int,
            characteristic: BluetoothGattCharacteristic,
            preparedWrite: Boolean,
            responseNeeded: Boolean,
            offset: Int,
            value: ByteArray?
        ) {
            if (characteristic.uuid == ingressCharUUID && value != null && value.isNotEmpty()) {
                devices[device.address] = device
                emitEvent(
                    mapOf(
                        "type" to "chunkReceived",
                        "peripheralId" to device.address,
                        "bytes" to value.copyOf()
                    )
                )
            }
            if (responseNeeded) {
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, offset, value)
            }
        }
    }

    private fun startAdvertising() {
        val adapter = bluetoothAdapter ?: return
        val sUuid = serviceUUID ?: return
        val adv = adapter.bluetoothLeAdvertiser ?: return
        advertiser = adv
        stopAdvertising()

        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(
                if (wantedScanMode() == ScanSettings.SCAN_MODE_LOW_LATENCY) AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY
                else AdvertiseSettings.ADVERTISE_MODE_BALANCED
            )
            .setConnectable(true)
            .setTimeout(0)
            .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
            .build()

        // Keep main AdvertiseData strictly within 31 bytes: 128-bit Service UUID only.
        val data = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .addServiceUuid(ParcelUuid(sUuid))
            .build()

        // Put compact "DL-<16hexUserId>" in ScanResponse manufacturer data so both iOS & Android read it.
        val scanResponse = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .addManufacturerData(MANUFACTURER_ID, "DL-$localUserId".toByteArray(Charsets.UTF_8))
            .build()

        try {
            adv.startAdvertising(settings, data, scanResponse, advertiseCallback)
        } catch (e: Exception) {
            isAdvertising = false
            emitEvent(mapOf("type" to "error", "source" to "advertise", "message" to (e.message ?: "Advertise failed")))
        }
    }

    private fun stopAdvertising() {
        try {
            advertiser?.stopAdvertising(advertiseCallback)
        } catch (_: Exception) {
        }
        isAdvertising = false
    }

    private val advertiseCallback = object : AdvertiseCallback() {
        override fun onStartSuccess(settingsInEffect: AdvertiseSettings) {
            isAdvertising = true
            emitAdapterState()
        }

        override fun onStartFailure(errorCode: Int) {
            isAdvertising = false
            emitEvent(mapOf("type" to "error", "source" to "advertise", "message" to "Advertise failed code=$errorCode"))
            emitAdapterState()
        }
    }

    // MARK: - Central Role (Scanning + GATT Client)

    /** Scanning is the main battery cost: full speed only for a moment after opening or refreshing. */
    private fun wantedScanMode(): Int = when {
        startedActivityCount == 0 -> ScanSettings.SCAN_MODE_LOW_POWER
        SystemClock.elapsedRealtime() < fastUntil -> ScanSettings.SCAN_MODE_LOW_LATENCY
        else -> ScanSettings.SCAN_MODE_BALANCED
    }

    private fun searchFast() {
        fastUntil = SystemClock.elapsedRealtime() + FAST_SEARCH_MS
        mainHandler.removeCallbacks(applyScanMode)
        mainHandler.postDelayed(applyScanMode, FAST_SEARCH_MS + 100L)
    }

    private val applyScanMode = Runnable {
        if (shouldRunDualRole && isScanning && scanMode != wantedScanMode()) {
            stopScanning()
            startScanning()
            startAdvertising()
        }
    }

    private fun startScanning() {
        val adapter = bluetoothAdapter ?: return
        val sUuid = serviceUUID ?: return
        val sc = adapter.bluetoothLeScanner ?: return
        scanner = sc

        val filter = ScanFilter.Builder()
            .setServiceUuid(ParcelUuid(sUuid))
            .build()
        val settings = ScanSettings.Builder()
            .setScanMode(wantedScanMode().also { scanMode = it })
            .build()

        try {
            sc.startScan(listOf(filter), settings, scanCallback)
            isScanning = true
            emitAdapterState()
        } catch (e: Exception) {
            isScanning = false
            emitEvent(mapOf("type" to "error", "source" to "scan", "message" to (e.message ?: "Scan failed")))
        }
    }

    private fun stopScanning() {
        try {
            scanner?.stopScan(scanCallback)
        } catch (_: Exception) {
        }
        isScanning = false
    }

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            val device = result.device ?: return
            val addr = device.address
            devices[addr] = device

            val record = result.scanRecord
            val localName = record?.deviceName ?: device.name ?: ""
            var parsedUid = parseUserId(localName)
            if (parsedUid == null) {
                val mfgBytes = record?.getManufacturerSpecificData(MANUFACTURER_ID)
                if (mfgBytes != null) {
                    parsedUid = parseUserId(String(mfgBytes, Charsets.UTF_8))
                }
            }
            if (parsedUid != null) {
                peerUserIds[addr] = parsedUid
            }

            val knownUid = peerUserIds[addr]
            val now = System.currentTimeMillis()
            val last = lastDiscoveryEmit[addr] ?: 0L
            if (now - last >= 1200L || knownUid == null) {
                lastDiscoveryEmit[addr] = now
                emitEvent(
                    mapOf(
                        "type" to "peerDiscovered",
                        "peripheralId" to addr,
                        "userId" to knownUid,
                        "advName" to localName,
                        "rssi" to result.rssi
                    )
                )
            }

            // If iOS stripped LocalName in background, connect briefly to read Identity Characteristic
            if (knownUid == null && !gattClients.containsKey(addr) && !pendingPrepares.containsKey(addr)) {
                connectAndPreparePeripheral(addr) { _, _ -> }
            }
        }
    }

    private fun parseUserId(raw: String?): String? {
        if (raw == null) return null
        val trimmed = raw.trim()
        return if ((trimmed.startsWith("DL-") || trimmed.startsWith("DL:")) && trimmed.length > 3) {
            trimmed.substring(3).lowercase()
        } else {
            null
        }
    }

    private fun connectAndPreparePeripheral(
        peripheralId: String,
        completion: (Map<String, Any?>?, String?) -> Unit
    ) {
        if (bluetoothAdapter?.isEnabled != true || !hasBlePermissions()) {
            completion(null, "Bluetooth is not ready")
            return
        }

        val existingGatt = gattClients[peripheralId]
        val existingChar = ingressChars[peripheralId]
        if (existingGatt != null && existingChar != null) {
            completion(buildPreparedPayload(peripheralId), null)
            return
        }

        val device = devices[peripheralId] ?: try {
            bluetoothAdapter?.getRemoteDevice(peripheralId)?.also { devices[peripheralId] = it }
        } catch (_: Exception) {
            null
        }

        if (device == null) {
            completion(null, "Peer $peripheralId not reachable")
            return
        }

        val list = pendingPrepares.getOrPut(peripheralId) { mutableListOf() }
        val isFirst = list.isEmpty()
        list.add(completion)

        if (isFirst) {
            val timeout = Runnable {
                finishPrepare(peripheralId, null, "BLE connection timed out")
                closeGattClient(peripheralId)
            }
            prepareTimeouts[peripheralId] = timeout
            mainHandler.postDelayed(timeout, 10000L)

            mainHandler.post {
                try {
                    val gatt = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        device.connectGatt(context, false, gattClientCallback, BluetoothDevice.TRANSPORT_LE)
                    } else {
                        device.connectGatt(context, false, gattClientCallback)
                    }
                    if (gatt != null) {
                        gattClients[peripheralId] = gatt
                    } else {
                        finishPrepare(peripheralId, null, "connectGatt returned null")
                    }
                } catch (e: Exception) {
                    finishPrepare(peripheralId, null, e.message ?: "connectGatt failed")
                }
            }
        }
    }

    private fun buildPreparedPayload(peripheralId: String): Map<String, Any?> {
        val safeMax = (negotiatedWriteLen[peripheralId] ?: 20).coerceIn(20, 248)
        return mapOf(
            "peripheralId" to peripheralId,
            "userId" to peerUserIds[peripheralId],
            "maxWriteLength" to safeMax
        )
    }

    private fun finishPrepare(peripheralId: String, info: Map<String, Any?>?, err: String?) {
        prepareTimeouts.remove(peripheralId)?.let { mainHandler.removeCallbacks(it) }
        val cbs = pendingPrepares.remove(peripheralId) ?: return
        for (cb in cbs) {
            cb(info, err)
        }
    }

    private fun closeGattClient(peripheralId: String) {
        ingressChars.remove(peripheralId)
        negotiatedWriteLen.remove(peripheralId)
        gattClients.remove(peripheralId)?.let { gatt ->
            try {
                gatt.disconnect()
                gatt.close()
            } catch (_: Exception) {
            }
        }
    }

    private val gattClientCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            val addr = gatt.device.address
            if (newState == BluetoothProfile.STATE_CONNECTED && status == BluetoothGatt.GATT_SUCCESS) {
                gattClients[addr] = gatt
                val requested = gatt.requestMtu(247)
                if (!requested) {
                    negotiatedWriteLen[addr] = 20
                    gatt.discoverServices()
                }
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                mainHandler.post {
                    activeBatchJobs.remove(addr)?.let { job ->
                        job.timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
                        job.timeoutRunnable = null
                        job.finishOnce("Disconnected during BLE transfer")
                    }
                }
                finishPrepare(addr, null, "Disconnected before GATT setup finished")
                emitEvent(
                    mapOf(
                        "type" to "peerLost",
                        "peripheralId" to addr,
                        "userId" to peerUserIds[addr]
                    )
                )
                closeGattClient(addr)
            }
        }

        override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
            val addr = gatt.device.address
            val payload = if (status == BluetoothGatt.GATT_SUCCESS) (mtu - 3).coerceIn(20, 248) else 20
            negotiatedWriteLen[addr] = payload
            gatt.discoverServices()
        }

        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            val addr = gatt.device.address
            if (status != BluetoothGatt.GATT_SUCCESS) {
                finishPrepare(addr, null, "Service discovery failed status=$status")
                return
            }
            val service = gatt.getService(serviceUUID)
            if (service == null) {
                finishPrepare(addr, null, "DrimLink service not found")
                return
            }
            val ingress = service.getCharacteristic(ingressCharUUID)
            val identity = service.getCharacteristic(identityCharUUID)
            if (ingress == null) {
                finishPrepare(addr, null, "Ingress characteristic missing")
                return
            }
            ingressChars[addr] = ingress
            if (peerUserIds[addr] == null && identity != null) {
                gatt.readCharacteristic(identity)
            } else {
                finishPrepare(addr, buildPreparedPayload(addr), null)
            }
        }

        @Deprecated("Deprecated in API 33")
        override fun onCharacteristicRead(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            status: Int
        ) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                handleIdentityRead(gatt.device.address, characteristic.uuid, characteristic.value, status)
            }
        }

        override fun onCharacteristicRead(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray,
            status: Int
        ) {
            handleIdentityRead(gatt.device.address, characteristic.uuid, value, status)
        }

        override fun onCharacteristicWrite(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            status: Int
        ) {
            val addr = gatt.device.address
            mainHandler.post {
                val job = activeBatchJobs[addr] ?: return@post
                job.timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
                job.timeoutRunnable = null

                if (status != BluetoothGatt.GATT_SUCCESS) {
                    activeBatchJobs.remove(addr)
                    job.finishOnce("BLE write failed status=$status")
                    return@post
                }
                job.awaitingAck = false
                if (job.nextIndex >= job.chunks.size) {
                    activeBatchJobs.remove(addr)
                    job.finishOnce(null)
                } else {
                    pumpBatchJob(addr)
                }
            }
        }
    }

    private fun handleIdentityRead(addr: String, uuid: UUID, value: ByteArray?, status: Int) {
        if (uuid == identityCharUUID && status == BluetoothGatt.GATT_SUCCESS && value != null) {
            val text = String(value, Charsets.UTF_8)
            val parsed = parseUserId(text)
            if (parsed != null) {
                peerUserIds[addr] = parsed
                emitEvent(
                    mapOf(
                        "type" to "peerDiscovered",
                        "peripheralId" to addr,
                        "userId" to parsed,
                        "advName" to text,
                        "rssi" to -55
                    )
                )
            }
        }
        if (pendingPrepares.containsKey(addr)) {
            finishPrepare(addr, buildPreparedPayload(addr), null)
        }
    }

    // MARK: - Pipelined Batch Writes

    private fun writeChunksBatch(
        peripheralId: String,
        chunks: List<ByteArray>,
        completion: (String?) -> Unit
    ) {
        connectAndPreparePeripheral(peripheralId) { _, err ->
            mainHandler.post {
                if (err != null) {
                    completion(err)
                    return@post
                }
                // Never orphan an active job for the same peripheral
                activeBatchJobs.remove(peripheralId)?.let { prev ->
                    prev.timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
                    prev.timeoutRunnable = null
                    prev.finishOnce("Replaced by newer BLE batch transfer")
                }
                val job = AndroidBatchJob(peripheralId, chunks, completion)
                activeBatchJobs[peripheralId] = job
                pumpBatchJob(peripheralId)
            }
        }
    }

    private fun pumpBatchJob(addr: String) {
        val job = activeBatchJobs[addr] ?: return
        val gatt = gattClients[addr]
        val char = ingressChars[addr]
        if (gatt == null || char == null) {
            activeBatchJobs.remove(addr)
            job.finishOnce("Peer disconnected")
            return
        }
        if (job.awaitingAck) return
        if (job.nextIndex >= job.chunks.size) {
            activeBatchJobs.remove(addr)
            job.finishOnce(null)
            return
        }

        val idx = job.nextIndex
        val chunk = job.chunks[idx]
        val isLast = (idx == job.chunks.size - 1)
        val useWithResponse = isLast || ((idx + 1) % job.barrierInterval == 0)
        val writeType = if (useWithResponse) {
            BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
        } else {
            BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
        }

        job.nextIndex++
        job.awaitingAck = true

        val initiated = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            gatt.writeCharacteristic(char, chunk, writeType) == BluetoothGatt.GATT_SUCCESS
        } else {
            @Suppress("DEPRECATION")
            char.writeType = writeType
            @Suppress("DEPRECATION")
            char.value = chunk
            @Suppress("DEPRECATION")
            gatt.writeCharacteristic(char)
        }

        if (!initiated) {
            activeBatchJobs.remove(addr)
            job.finishOnce("writeCharacteristic initiation failed")
            return
        }

        if (job.chunks.size > 4 && (job.nextIndex % 6 == 0 || isLast)) {
            emitEvent(
                mapOf(
                    "type" to "transferProgress",
                    "peripheralId" to addr,
                    "sentChunks" to job.nextIndex,
                    "totalChunks" to job.chunks.size
                )
            )
        }

        // Fallback timer for stacks that delay onCharacteristicWrite on WRITE_TYPE_NO_RESPONSE
        if (!useWithResponse) {
            val r = Runnable {
                val live = activeBatchJobs[addr] ?: return@Runnable
                if (live === job && live.awaitingAck) {
                    live.awaitingAck = false
                    pumpBatchJob(addr)
                }
            }
            job.timeoutRunnable = r
            mainHandler.postDelayed(r, 45L)
        }
    }

    // MARK: - Local Notifications

    private fun ensureNotificationChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val msgChannel = NotificationChannel(
            CHANNEL_MESSAGES,
            "DrimLink Messages",
            NotificationManager.IMPORTANCE_HIGH
        )
        msgChannel.enableVibration(true)
        nm.createNotificationChannel(msgChannel)

        val sosChannel = NotificationChannel(
            CHANNEL_SOS,
            "DrimLink SOS Alerts",
            NotificationManager.IMPORTANCE_HIGH
        )
        sosChannel.enableVibration(true)
        nm.createNotificationChannel(sosChannel)
    }

    private fun handleRequestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            result.success(true)
            return
        }
        val act = activity
        if (act == null) {
            result.success(false)
            return
        }
        pendingNotifPermResult = result
        markPermAsked("notif")
        ActivityCompat.requestPermissions(act, arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIF_PERMS)
    }

    private fun handleShowLocalNotification(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("id") ?: "msg"
        val title = call.argument<String>("title") ?: "DrimLink"
        val body = call.argument<String>("body") ?: ""
        val convId = call.argument<String>("conversationId") ?: ""
        val isGroup = call.argument<Boolean>("isGroup") ?: false
        val isSos = call.argument<Boolean>("isSos") ?: false
        val avatarPng = call.argument<ByteArray>("avatarPng")
        val senderName = call.argument<String>("senderName") ?: title
        val senderId = call.argument<String>("senderId") ?: convId
        val soundName = call.argument<String>("soundName") ?: "default"

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        if (nm == null) {
            result.success(false)
            return
        }
        ensureNotificationChannels()
        val channelId = if (isSos) {
            CHANNEL_SOS
        } else {
            ensureSoundChannel(nm, soundName)
        }
        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
            if (convId.isNotEmpty()) {
                putExtra("drimlink_conv_id", convId)
                putExtra("drimlink_is_group", isGroup)
            }
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val pending = launchIntent?.let {
            PendingIntent.getActivity(
                context,
                id.hashCode(),
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(context.applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(body)
            .setPriority(if (!isSos && soundName == "silent") NotificationCompat.PRIORITY_LOW else NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(pending)
        if (!isSos && soundName == "silent") {
            builder.setSilent(true)
        }

        if (avatarPng != null && avatarPng.isNotEmpty()) {
            val bmp = try {
                BitmapFactory.decodeByteArray(avatarPng, 0, avatarPng.size)
            } catch (_: Throwable) {
                null
            }
            if (bmp != null) {
                builder.setLargeIcon(bmp)
                val sender = Person.Builder()
                    .setKey(senderId.ifEmpty { id })
                    .setName(senderName)
                    .setIcon(IconCompat.createWithBitmap(bmp))
                    .build()
                val style = NotificationCompat.MessagingStyle(sender)
                    .addMessage(body, System.currentTimeMillis(), sender)
                if (isGroup) {
                    style.setConversationTitle(title)
                    style.setGroupConversation(true)
                }
                builder.setStyle(style)
            }
        }

        nm.notify(id.hashCode(), builder.build())
        result.success(true)
    }

    private fun ensureSoundChannel(nm: NotificationManager, soundName: String): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || soundName == "default") {
            return CHANNEL_MESSAGES
        }
        if (soundName == "silent") {
            val chId = "drimlink_msg_silent"
            if (nm.getNotificationChannel(chId) == null) {
                val ch = NotificationChannel(chId, "Silent Chats", NotificationManager.IMPORTANCE_LOW).apply {
                    setSound(null, null)
                    enableVibration(false)
                }
                nm.createNotificationChannel(ch)
            }
            return chId
        }
        val safeName = soundName.replace(Regex("[^a-z0-9_]"), "")
        if (safeName.isEmpty()) return CHANNEL_MESSAGES
        val resId = context.resources.getIdentifier(safeName, "raw", context.packageName)
        if (resId == 0) return CHANNEL_MESSAGES
        val chId = "drimlink_msg_$safeName"
        if (nm.getNotificationChannel(chId) == null) {
            val uri = Uri.parse("android.resource://${context.packageName}/$resId")
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val ch = NotificationChannel(chId, "Messages ($safeName)", NotificationManager.IMPORTANCE_HIGH).apply {
                setSound(uri, attrs)
                enableVibration(true)
            }
            nm.createNotificationChannel(ch)
        }
        return chId
    }

    private fun handlePreviewNotificationSound(call: MethodCall, result: MethodChannel.Result) {
        val soundName = call.argument<String>("soundName") ?: "default"
        if (soundName == "silent") {
            result.success(true)
            return
        }
        try {
            if (soundName == "default") {
                val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                RingtoneManager.getRingtone(context, uri)?.play()
                result.success(true)
                return
            }
            val safeName = soundName.replace(Regex("[^a-z0-9_]"), "")
            val resId = context.resources.getIdentifier(safeName, "raw", context.packageName)
            if (resId != 0) {
                val mp = MediaPlayer.create(context, resId)
                mp?.setOnCompletionListener { it.release() }
                mp?.start()
                result.success(true)
            } else {
                result.success(false)
            }
        } catch (_: Throwable) {
            result.success(false)
        }
    }

    // MARK: - Custom Photo Picker, Compression, Save & Share

    private fun handleRequestPhotoPermission(result: MethodChannel.Result) {
        val perm = photoReadPermission()
        val granted = ContextCompat.checkSelfPermission(context, perm) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            result.success("authorized")
            return
        }
        val act = activity
        if (act == null) {
            result.success("denied")
            return
        }
        pendingPhotoPermResult = result
        markPermAsked("photos")
        ActivityCompat.requestPermissions(act, arrayOf(perm), REQ_PHOTO_PERMS)
    }

    private fun handleListPhotos(call: MethodCall, result: MethodChannel.Result) {
        val offset = max(0, call.argument<Int>("offset") ?: 0)
        val limit = (call.argument<Int>("limit") ?: 60).coerceIn(1, 120)

        ioExecutor.execute {
            val out = mutableListOf<Map<String, Any>>()
            try {
                val projection = arrayOf(
                    MediaStore.Images.Media._ID,
                    MediaStore.Images.Media.WIDTH,
                    MediaStore.Images.Media.HEIGHT,
                    MediaStore.Images.Media.DATE_ADDED
                )
                val sort = "${MediaStore.Images.Media.DATE_ADDED} DESC"
                context.contentResolver.query(
                    MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                    projection,
                    null,
                    null,
                    sort
                )?.use { cursor ->
                    val idCol = cursor.getColumnIndexOrThrow(MediaStore.Images.Media._ID)
                    val wCol = cursor.getColumnIndex(MediaStore.Images.Media.WIDTH)
                    val hCol = cursor.getColumnIndex(MediaStore.Images.Media.HEIGHT)
                    val dCol = cursor.getColumnIndex(MediaStore.Images.Media.DATE_ADDED)

                    if (cursor.moveToPosition(offset)) {
                        var count = 0
                        do {
                            val id = cursor.getLong(idCol)
                            val w = if (wCol >= 0) cursor.getInt(wCol) else 0
                            val h = if (hCol >= 0) cursor.getInt(hCol) else 0
                            val addedSec = if (dCol >= 0) cursor.getLong(dCol) else 0L
                            out.add(
                                mapOf(
                                    "id" to id.toString(),
                                    "width" to w,
                                    "height" to h,
                                    "createdAtMs" to (addedSec * 1000L)
                                )
                            )
                            count++
                        } while (count < limit && cursor.moveToNext())
                    }
                }
            } catch (_: Exception) {
            }
            mainHandler.post { result.success(out) }
        }
    }

    private fun handleGetPhotoThumbnail(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("id")
        if (id.isNullOrEmpty()) {
            result.success(null)
            return
        }
        val width = max(64, call.argument<Int>("width") ?: 220)
        val height = max(64, call.argument<Int>("height") ?: 220)
        decodeMediaStorePhoto(id, max(width, height), 72, result)
    }

    private fun handleGetPhotoCompressed(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("id")
        if (id.isNullOrEmpty()) {
            result.success(null)
            return
        }
        val maxDim = max(120, call.argument<Int>("maxDimension") ?: 420)
        val quality = (call.argument<Int>("quality") ?: 48).coerceIn(15, 95)
        decodeMediaStorePhoto(id, maxDim, quality, result)
    }

    private fun decodeMediaStorePhoto(
        idStr: String,
        maxDimension: Int,
        quality: Int,
        result: MethodChannel.Result
    ) {
        ioExecutor.execute {
            val outBytes = try {
                val idLong = idStr.toLong()
                val uri = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, idLong)
                val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, opts) }

                var sample = 1
                while (opts.outWidth / sample > maxDimension * 2 || opts.outHeight / sample > maxDimension * 2) {
                    sample *= 2
                }
                val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sample }
                val rawBitmap = context.contentResolver.openInputStream(uri)?.use {
                    BitmapFactory.decodeStream(it, null, decodeOpts)
                }
                if (rawBitmap == null) {
                    null
                } else {
                    val rotated = applyExifRotation(uri, rawBitmap)
                    scaleAndCompressJpeg(rotated, maxDimension, quality)
                }
            } catch (_: Exception) {
                null
            }
            mainHandler.post { result.success(outBytes) }
        }
    }

    private fun applyExifRotation(uri: Uri, bitmap: Bitmap): Bitmap {
        return try {
            val orientation = context.contentResolver.openInputStream(uri)?.use { stream ->
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    ExifInterface(stream).getAttributeInt(
                        ExifInterface.TAG_ORIENTATION,
                        ExifInterface.ORIENTATION_NORMAL
                    )
                } else {
                    ExifInterface.ORIENTATION_NORMAL
                }
            } ?: ExifInterface.ORIENTATION_NORMAL

            val degrees = when (orientation) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
            if (degrees == 0f) return bitmap
            val matrix = Matrix().apply { postRotate(degrees) }
            Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
        } catch (_: Exception) {
            bitmap
        }
    }

    private fun handleCompressImageBytes(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        if (bytes == null) {
            result.success(null)
            return
        }
        val maxDim = max(64, call.argument<Int>("maxDimension") ?: 180)
        val quality = (call.argument<Int>("quality") ?: 68).coerceIn(15, 95)

        ioExecutor.execute {
            val out = try {
                val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                if (bmp == null) null else scaleAndCompressJpeg(bmp, maxDim, quality)
            } catch (_: Exception) {
                null
            }
            mainHandler.post { result.success(out) }
        }
    }

    private fun scaleAndCompressJpeg(source: Bitmap, maxDimension: Int, quality: Int): ByteArray {
        val longest = max(source.width, source.height)
        val scale = if (longest > maxDimension) maxDimension.toFloat() / longest.toFloat() else 1f
        val targetW = max(1, (source.width * scale).roundToInt())
        val targetH = max(1, (source.height * scale).roundToInt())
        val scaled = if (targetW != source.width || targetH != source.height) {
            Bitmap.createScaledBitmap(source, targetW, targetH, true)
        } else {
            source
        }
        val baos = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, quality, baos)
        return baos.toByteArray()
    }

    private fun handleSaveImageToGallery(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        if (bytes == null) {
            result.success(false)
            return
        }
        ioExecutor.execute {
            val ok = try {
                val filename = "DrimLink_${System.currentTimeMillis()}.png"
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val values = ContentValues().apply {
                        put(MediaStore.Images.Media.DISPLAY_NAME, filename)
                        put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                        put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/DrimLink")
                        put(MediaStore.Images.Media.IS_PENDING, 1)
                    }
                    val uri = context.contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    if (uri != null) {
                        context.contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                        values.clear()
                        values.put(MediaStore.Images.Media.IS_PENDING, 0)
                        context.contentResolver.update(uri, values, null, null)
                        true
                    } else {
                        false
                    }
                } else {
                    val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                    @Suppress("DEPRECATION")
                    val inserted = MediaStore.Images.Media.insertImage(context.contentResolver, bmp, filename, "DrimLink")
                    inserted != null
                }
            } catch (_: Exception) {
                false
            }
            mainHandler.post { result.success(ok) }
        }
    }

    private fun handleShareImage(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        val fileName = call.argument<String>("fileName") ?: "drimlink_qr.png"
        val text = call.argument<String>("text")
        if (bytes == null) {
            result.success(false)
            return
        }
        try {
            val sharedDir = File(context.cacheDir, "shared")
            if (!sharedDir.exists()) sharedDir.mkdirs()
            val outFile = File(sharedDir, fileName)
            FileOutputStream(outFile).use { it.write(bytes) }

            val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", outFile)
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "image/png"
                putExtra(Intent.EXTRA_STREAM, uri)
                if (!text.isNullOrEmpty()) putExtra(Intent.EXTRA_TEXT, text)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(intent, "Share QR").apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            val host = activity ?: context
            host.startActivity(chooser)
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun statusForPerms(perms: Array<String>, askedKey: String): String {
        if (perms.all { ContextCompat.checkSelfPermission(context, it) == PackageManager.PERMISSION_GRANTED }) {
            return "granted"
        }
        if (!permPrefs.getBoolean("asked_$askedKey", false)) {
            return "notDetermined"
        }
        return resolveDeniedOrPending(perms)
    }

    private fun handleGetPermissionsStatus(result: MethodChannel.Result) {
        val bt = statusForPerms(requiredBlePermissions(), "bt")
        val notif = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            statusForPerms(arrayOf(Manifest.permission.POST_NOTIFICATIONS), "notif")
        } else {
            "granted"
        }
        val photos = statusForPerms(arrayOf(photoReadPermission()), "photos")
        val cam = statusForPerms(arrayOf(Manifest.permission.CAMERA), "cam")
        val mic = statusForPerms(arrayOf(Manifest.permission.RECORD_AUDIO), "mic")
        result.success(
            mapOf(
                "bluetooth" to bt,
                "notifications" to notif,
                "photos" to photos,
                "camera" to cam,
                "microphone" to mic
            )
        )
    }

    private fun handleRequestSinglePermission(
        permission: String,
        reqCode: Int,
        result: MethodChannel.Result
    ) {
        if (ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED) {
            result.success("granted")
            return
        }
        val act = activity
        if (act == null) {
            result.success("denied")
            return
        }
        if (reqCode == REQ_CAM_PERM) {
            pendingCamPermResult = result
            markPermAsked("cam")
        }
        if (reqCode == REQ_MIC_PERM) {
            pendingMicPermResult = result
            markPermAsked("mic")
        }
        ActivityCompat.requestPermissions(act, arrayOf(permission), reqCode)
    }

    private fun handleAuthenticateBiometrics(call: MethodCall, result: MethodChannel.Result) {
        val km = context.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        val act = activity
        if (km == null || !km.isDeviceSecure || act == null) {
            result.success(false)
            return
        }
        val reason = call.argument<String>("reason") ?: "Unlock DrimLink"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val done = AtomicBoolean(false)
                val prompt = BiometricPrompt.Builder(act)
                    .setTitle("DrimLink")
                    .setDescription(reason)
                    .setAllowedAuthenticators(
                        BiometricManager.Authenticators.BIOMETRIC_STRONG or
                            BiometricManager.Authenticators.BIOMETRIC_WEAK or
                            BiometricManager.Authenticators.DEVICE_CREDENTIAL
                    )
                    .build()
                prompt.authenticate(
                    CancellationSignal(),
                    act.mainExecutor,
                    object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult?) {
                            if (done.compareAndSet(false, true)) {
                                mainHandler.post { result.success(true) }
                            }
                        }

                        override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                            if (done.compareAndSet(false, true)) {
                                mainHandler.post { result.success(false) }
                            }
                        }
                    }
                )
                return
            } catch (_: Exception) {
                // Fall back to KeyguardManager credential screen below
            }
        }
        launchConfirmCredentialIntent(km, act, reason, result)
    }

    private fun launchConfirmCredentialIntent(
        km: KeyguardManager,
        act: Activity,
        reason: String,
        result: MethodChannel.Result
    ) {
        try {
            @Suppress("DEPRECATION")
            val intent = km.createConfirmDeviceCredentialIntent("DrimLink", reason)
            if (intent == null) {
                result.success(false)
                return
            }
            pendingBiometricResult?.success(false)
            pendingBiometricResult = result
            act.startActivityForResult(intent, REQ_CONFIRM_CREDENTIAL)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == REQ_CONFIRM_CREDENTIAL) {
            val cb = pendingBiometricResult
            pendingBiometricResult = null
            cb?.success(resultCode == Activity.RESULT_OK)
            return true
        }
        return false
    }

    private fun handleOpenAppSettings(result: MethodChannel.Result) {
        try {
            val intent = Intent(
                android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", context.packageName, null)
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            (activity ?: context).startActivity(intent)
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun handleShareTextFile(call: MethodCall, result: MethodChannel.Result) {
        val content = call.argument<String>("content")
        val fileName = call.argument<String>("fileName") ?: "drimlink_backup.drim"
        if (content.isNullOrEmpty()) {
            result.success(false)
            return
        }
        try {
            val sharedDir = File(context.cacheDir, "shared")
            if (!sharedDir.exists()) sharedDir.mkdirs()
            val outFile = File(sharedDir, fileName)
            outFile.writeText(content, Charsets.UTF_8)

            val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", outFile)
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(intent, "Export DrimLink Backup").apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            val host = activity ?: context
            host.startActivity(chooser)
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    // MARK: - Offline Voice Messages (MediaRecorder / MediaPlayer)

    private fun handleStartVoiceRecord(result: MethodChannel.Result) {
        val granted = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            result.success(startVoiceRecordNow())
            return
        }
        val act = activity
        if (act == null) {
            result.success(false)
            return
        }
        pendingAudioPermResult = result
        markPermAsked("mic")
        ActivityCompat.requestPermissions(act, arrayOf(Manifest.permission.RECORD_AUDIO), REQ_AUDIO_PERMS)
    }

    private fun startVoiceRecordNow(): Boolean {
        stopVoicePlaybackInternal(emitEnded = true)
        cancelVoiceRecordInternal()
        return try {
            val outFile = File(context.cacheDir, "drim_voice_${System.currentTimeMillis()}.m4a")
            val recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                MediaRecorder(context)
            } else {
                @Suppress("DEPRECATION")
                MediaRecorder()
            }
            recorder.apply {
                setAudioSource(MediaRecorder.AudioSource.MIC)
                setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                setAudioSamplingRate(16000)
                setAudioEncodingBitRate(16000)
                setAudioChannels(1)
                setMaxDuration(20000)
                setOutputFile(outFile.absolutePath)
                prepare()
                start()
            }
            mediaRecorder = recorder
            voiceRecordFile = outFile
            voiceRecordStartedAtMs = System.currentTimeMillis()
            true
        } catch (_: Exception) {
            cancelVoiceRecordInternal()
            false
        }
    }

    private fun handleStopVoiceRecord(result: MethodChannel.Result) {
        val recorder = mediaRecorder
        val file = voiceRecordFile
        if (recorder == null || file == null) {
            result.success(null)
            return
        }
        val elapsedMs = (System.currentTimeMillis() - voiceRecordStartedAtMs).toInt()
        mediaRecorder = null
        voiceRecordFile = null
        voiceRecordStartedAtMs = 0L

        try {
            recorder.stop()
        } catch (_: Exception) {
        }
        try {
            recorder.release()
        } catch (_: Exception) {
        }

        val bytes = try {
            if (elapsedMs >= 350 && file.exists()) file.readBytes() else null
        } catch (_: Exception) {
            null
        }
        try {
            if (file.exists()) file.delete()
        } catch (_: Exception) {
        }

        if (bytes == null || bytes.isEmpty()) {
            result.success(null)
        } else {
            result.success(
                mapOf(
                    "bytes" to bytes,
                    "durationMs" to elapsedMs.coerceAtMost(20000)
                )
            )
        }
    }

    private fun cancelVoiceRecordInternal() {
        val recorder = mediaRecorder
        mediaRecorder = null
        if (recorder != null) {
            try {
                recorder.stop()
            } catch (_: Exception) {
            }
            try {
                recorder.release()
            } catch (_: Exception) {
            }
        }
        val file = voiceRecordFile
        voiceRecordFile = null
        voiceRecordStartedAtMs = 0L
        if (file != null) {
            try {
                if (file.exists()) file.delete()
            } catch (_: Exception) {
            }
        }
    }

    private fun handlePlayVoiceBytes(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        val msgId = call.argument<String>("msgId")?.lowercase() ?: ""
        if (bytes == null || bytes.isEmpty()) {
            result.success(false)
            return
        }
        stopVoicePlaybackInternal(emitEnded = true)
        try {
            val tmp = File(context.cacheDir, "drim_play_${System.currentTimeMillis()}.m4a")
            FileOutputStream(tmp).use { it.write(bytes) }
            val player = MediaPlayer().apply {
                setDataSource(tmp.absolutePath)
                setOnCompletionListener {
                    val finishedId = playingVoiceMsgId ?: ""
                    stopVoicePlaybackInternal(emitEnded = false)
                    emitEvent(
                        mapOf(
                            "type" to "voicePlaybackEnded",
                            "msgId" to finishedId
                        )
                    )
                }
                prepare()
                start()
            }
            mediaPlayer = player
            playingTempFile = tmp
            playingVoiceMsgId = msgId
            result.success(true)
        } catch (_: Exception) {
            stopVoicePlaybackInternal(emitEnded = false)
            result.success(false)
        }
    }

    private fun stopVoicePlaybackInternal(emitEnded: Boolean) {
        val prevId = playingVoiceMsgId
        playingVoiceMsgId = null
        val player = mediaPlayer
        mediaPlayer = null
        if (player != null) {
            try {
                player.setOnCompletionListener(null)
                if (player.isPlaying) player.stop()
            } catch (_: Exception) {
            }
            try {
                player.release()
            } catch (_: Exception) {
            }
        }
        val tmp = playingTempFile
        playingTempFile = null
        if (tmp != null) {
            try {
                if (tmp.exists()) tmp.delete()
            } catch (_: Exception) {
            }
        }
        if (emitEnded && !prevId.isNullOrEmpty()) {
            emitEvent(
                mapOf(
                    "type" to "voicePlaybackEnded",
                    "msgId" to prevId
                )
            )
        }
    }
}

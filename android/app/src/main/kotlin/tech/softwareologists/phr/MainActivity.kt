package tech.softwareologists.phr

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.app.AlertDialog
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.StatFs
import android.provider.OpenableColumns
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
import android.util.Base64
import android.view.View
import android.view.WindowManager
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import java.security.ProviderException
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val DEVICE_CAPABILITY_CHANNEL = "tech.softwareologists.phr/device_capability"
        private const val PDF_PICKER_CHANNEL = "tech.softwareologists.phr/pdf_picker"
        private const val BACKUP_FILES_CHANNEL = "tech.softwareologists.phr/backup_files"
        private const val BACKUP_SCOPE_CHANNEL = "tech.softwareologists.phr/backup_scope"
        private const val SHARE_CHANNEL = "tech.softwareologists.phr/share"
        private const val SECURE_STORAGE_CHANNEL = "tech.softwareologists.phr/secure_storage"
        private const val SCREEN_SECURITY_CHANNEL = "tech.softwareologists.phr/screen_security"
        private const val BIOMETRIC_AUTH_CHANNEL = "tech.softwareologists.phr/biometric_auth"
        private const val HEALTH_CONNECT_CHANNEL = "tech.softwareologists.phr/health_connect"
        private const val LOCAL_LLM_CHANNEL = "tech.softwareologists.phr/local_llm"
        private const val MODEL_DOWNLOAD_CHANNEL = "tech.softwareologists.phr/model_download"
        private const val BACKGROUND_PROCESSING_CHANNEL =
            "tech.softwareologists.phr/background_processing"
        private const val APP_PREFS_NAME = "phr_app_prefs"
        private const val KEY_BLOCK_SCREENSHOTS = "block_screenshots"
        private const val NOTIFICATION_PERMISSION_REQUEST_CODE = 10413
        private const val BYTES_PER_MIB = 1024L * 1024L
        private const val SHARED_CACHE_MAX_AGE_MS = 24L * 60L * 60L * 1000L
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val MASTER_KEY_ALIAS = "tech.softwareologists.phr.secure_storage.master_key"
        private const val SECURE_PREFS_NAME = "phr_secure_prefs"
        private const val GCM_IV_LENGTH_BYTES = 12
        private const val GCM_TAG_LENGTH_BITS = 128
    }

    private val activityScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val healthConnectBridge = HealthConnectBridge(this)
    private val localLlmBridge = LocalLlmBridge(this)
    private var modelDownloadBridge: ModelDownloadBridge? = null

    private var pendingPdfPickerResult: MethodChannel.Result? = null
    private var pendingFilePickerResult: MethodChannel.Result? = null
    private var pendingFileSaveResult: MethodChannel.Result? = null
    private var pendingSaveBytes: ByteArray? = null
    private var pendingNotificationPermissionResult: MethodChannel.Result? = null

    private val pdfPickerLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult(),
    ) { activityResult ->
        val callback = pendingPdfPickerResult ?: return@registerForActivityResult
        pendingPdfPickerResult = null
        deliverPickedFile(
            activityResult.resultCode,
            activityResult.data,
            callback,
            "PDF_PICK_ERROR",
            "PDF",
        )
    }

    private val backupPickerLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult(),
    ) { activityResult ->
        val callback = pendingFilePickerResult ?: return@registerForActivityResult
        pendingFilePickerResult = null
        deliverPickedFile(
            activityResult.resultCode,
            activityResult.data,
            callback,
            "FILE_PICK_ERROR",
            "file",
        )
    }

    private val backupSaveLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult(),
    ) { activityResult ->
        val callback = pendingFileSaveResult ?: return@registerForActivityResult
        val bytes = pendingSaveBytes
        pendingFileSaveResult = null
        pendingSaveBytes = null
        deliverSavedFile(activityResult.resultCode, activityResult.data, bytes, callback)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        val blockScreenshots = getSharedPreferences(APP_PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_BLOCK_SCREENSHOTS, true)
        applySecureFlag(blockScreenshots)
        activityScope.launch(Dispatchers.IO) {
            sweepStaleSharedCache()
        }
    }

    private fun sweepStaleSharedCache() {
        val sharedDir = File(cacheDir, "shared")
        if (!sharedDir.isDirectory) return
        val cutoff = System.currentTimeMillis() - SHARED_CACHE_MAX_AGE_MS
        sharedDir.listFiles()?.forEach { file ->
            if (file.isFile && file.lastModified() < cutoff) {
                file.delete()
            }
        }
    }

    private fun applySecureFlag(enabled: Boolean) {
        if (enabled) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            window.decorView.contentSensitivity = if (enabled) {
                View.CONTENT_SENSITIVITY_SENSITIVE
            } else {
                View.CONTENT_SENSITIVITY_NOT_SENSITIVE
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        modelDownloadBridge?.close()
        modelDownloadBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DEVICE_CAPABILITY_CHANNEL,
        ).setMethodCallHandler { call, result ->
            if (call.method == "getDeviceCapabilities") {
                activityScope.launch {
                    val caps = withContext(Dispatchers.IO) { readDeviceCapabilities() }
                    result.success(caps)
                }
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PDF_PICKER_CHANNEL,
        ).setMethodCallHandler { call, result ->
            if (call.method == "pickPdf") {
                launchPdfPicker(result)
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SECURE_STORAGE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            handleSecureStorageCall(call.method, call.arguments, result)
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SCREEN_SECURITY_CHANNEL,
        ).setMethodCallHandler { call, result ->
            if (call.method == "setSecureFlag") {
                val enabled = call.argument<Boolean>("enabled") ?: true
                getSharedPreferences(APP_PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean(KEY_BLOCK_SCREENSHOTS, enabled)
                    .apply()
                applySecureFlag(enabled)
                result.success(null)
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            BIOMETRIC_AUTH_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> result.success(isBiometricAvailable())
                "authenticate" -> {
                    val args = call.arguments as? Map<*, *>
                    val reason = (args?.get("reason") as? String) ?: "Unlock WellStrand"
                    authenticateWithBiometrics(reason, result)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            HEALTH_CONNECT_CHANNEL,
        ).setMethodCallHandler { call, result ->
            healthConnectBridge.handle(call, result)
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            LOCAL_LLM_CHANNEL,
        ).setMethodCallHandler { call, result ->
            localLlmBridge.handle(call, result)
        }

        val downloadBridge = ModelDownloadBridge(applicationContext)
        modelDownloadBridge = downloadBridge
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MODEL_DOWNLOAD_CHANNEL,
        ).setMethodCallHandler { call, result ->
            downloadBridge.handle(call, result)
        }
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "$MODEL_DOWNLOAD_CHANNEL/events",
        ).setStreamHandler(downloadBridge)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            BACKUP_FILES_CHANNEL,
        ).setMethodCallHandler { call, result ->
            handleBackupFilesCall(call, result)
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SHARE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            handleShareCall(call, result)
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            BACKUP_SCOPE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            handleBackupScopeCall(call, result)
        }

        NotificationChannels.ensureAll(this)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            BACKGROUND_PROCESSING_CHANNEL,
        ).setMethodCallHandler { call, result ->
            handleBackgroundProcessingCall(call, result)
        }
    }

    private fun handleBackgroundProcessingCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "requestNotificationPermission" -> requestNotificationPermission(result)
            "startImportForeground" -> {
                val title = call.argument<String>("title") ?: "Processing lab report"
                val body = call.argument<String>("body") ?: "Refining results on device..."
                val current = call.argument<Int>("current") ?: 0
                val total = call.argument<Int>("total") ?: 0
                ImportProcessingService.start(applicationContext, title, body, current, total)
                result.success(null)
            }
            "updateImportProgress" -> {
                val title = call.argument<String>("title") ?: "Processing lab report"
                val body = call.argument<String>("body") ?: "Refining results on device..."
                val current = call.argument<Int>("current") ?: 0
                val total = call.argument<Int>("total") ?: 0
                ImportProcessingService.update(applicationContext, title, body, current, total)
                result.success(null)
            }
            "stopImportForeground" -> {
                ImportProcessingService.stop(applicationContext)
                result.success(null)
            }
            "showImportReadyNotification" -> {
                val title = call.argument<String>("title") ?: "Lab report ready to review"
                val body =
                    call.argument<String>("body") ?: "Tap to review and save your results."
                showImportReadyNotification(title, body)
                result.success(null)
            }
            "cancelImportNotifications" -> {
                ImportProcessingService.stop(applicationContext)
                val manager =
                    getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                manager?.cancel(NotificationChannels.IMPORT_PROCESSING_NOTIFICATION_ID)
                manager?.cancel(NotificationChannels.IMPORT_READY_NOTIFICATION_ID)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        NotificationChannels.ensureAll(this)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            result.success(true)
            return
        }
        if (pendingNotificationPermissionResult != null) {
            result.success(false)
            return
        }
        if (!lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) {
            result.success(false)
            return
        }
        if (ActivityCompat.shouldShowRequestPermissionRationale(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            )
        ) {
            AlertDialog.Builder(this)
                .setTitle("Notifications for lab imports")
                .setMessage(
                    "WellStrand uses notifications to show progress while reading a lab report " +
                        "and tell you when it is ready to review. Notification text never " +
                        "includes lab names, test names, or values.",
                )
                .setNegativeButton("Not now") { _, _ -> result.success(false) }
                .setPositiveButton("Continue") { _, _ ->
                    launchNotificationPermissionRequest(result)
                }
                .setOnCancelListener { result.success(false) }
                .show()
            return
        }
        launchNotificationPermissionRequest(result)
    }

    private fun launchNotificationPermissionRequest(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        pendingNotificationPermissionResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            NOTIFICATION_PERMISSION_REQUEST_CODE,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (requestCode == NOTIFICATION_PERMISSION_REQUEST_CODE) {
            val callback = pendingNotificationPermissionResult
            pendingNotificationPermissionResult = null
            val granted =
                grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            callback?.success(granted)
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private fun showImportReadyNotification(title: String, body: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        NotificationChannels.ensureAll(this)
        val manager =
            getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            NotificationChannels.IMPORT_READY_NOTIFICATION_ID,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = NotificationCompat.Builder(this, NotificationChannels.REPORT_READY)
            .setSmallIcon(R.drawable.ic_stat_wellstrand)
            .setContentTitle(title)
            .setContentText(body)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
            .build()
        manager.notify(NotificationChannels.IMPORT_READY_NOTIFICATION_ID, notification)
    }

    /** The manifest backup rules already scope the backup, so only the settings screen needs native code. */
    private fun handleBackupScopeCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "excludeFromBackup" -> result.success(null)
            "openBackupSettings" -> result.success(openBackupSettings())
            else -> result.notImplemented()
        }
    }

    private fun openBackupSettings(): Boolean {
        val actions = listOf(
            "com.google.android.gms.backup.ACTION_BACKUP_SETTINGS",
            "android.settings.BACKUP_AND_RESET_SETTINGS",
            Settings.ACTION_SETTINGS,
        )
        for (action in actions) {
            try {
                startActivity(Intent(action).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            } catch (_: ActivityNotFoundException) {
            }
        }
        return false
    }

    private fun handleSecureStorageCall(
        method: String,
        arguments: Any?,
        result: MethodChannel.Result,
    ) {
        val args = arguments as? Map<*, *>
        val key = args?.get("key") as? String
        if (key.isNullOrEmpty()) {
            result.error("INVALID_ARGUMENTS", "Storage key is required.", null)
            return
        }
        val value = args["value"] as? String
        if (method == "write" && value == null) {
            result.error("INVALID_ARGUMENTS", "Storage value is required.", null)
            return
        }
        activityScope.launch {
            try {
                when (method) {
                    "read" -> {
                        val plain = withContext(Dispatchers.IO) {
                            val prefs = getSharedPreferences(SECURE_PREFS_NAME, Context.MODE_PRIVATE)
                            val encoded = prefs.getString(key, null)
                            encoded?.let { decryptString(it) }
                        }
                        result.success(plain)
                    }
                    "write" -> {
                        withContext(Dispatchers.IO) {
                            val prefs = getSharedPreferences(SECURE_PREFS_NAME, Context.MODE_PRIVATE)
                            val encrypted = encryptString(value!!)
                            prefs.edit().putString(key, encrypted).apply()
                        }
                        result.success(null)
                    }
                    "delete" -> {
                        withContext(Dispatchers.IO) {
                            getSharedPreferences(SECURE_PREFS_NAME, Context.MODE_PRIVATE)
                                .edit().remove(key).apply()
                        }
                        result.success(null)
                    }
                    "containsKey" -> {
                        val exists = withContext(Dispatchers.IO) {
                            getSharedPreferences(SECURE_PREFS_NAME, Context.MODE_PRIVATE)
                                .contains(key)
                        }
                        result.success(exists)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error(
                    "KEYSTORE_ERROR",
                    error.message ?: "Secure storage operation failed.",
                    null,
                )
            }
        }
    }

    private fun getOrCreateMasterKey(): SecretKey {
        val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val existing = keyStore.getKey(MASTER_KEY_ALIAS, null) as? SecretKey
        if (existing != null) {
            return existing
        }
        fun buildSpec(strongBox: Boolean): KeyGenParameterSpec {
            val builder = KeyGenParameterSpec.Builder(
                MASTER_KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                builder.setUnlockedDeviceRequired(true)
                if (strongBox) {
                    builder.setIsStrongBoxBacked(true)
                }
            }
            return builder.build()
        }

        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            ANDROID_KEYSTORE,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                generator.init(buildSpec(strongBox = true))
                return generator.generateKey()
            } catch (_: StrongBoxUnavailableException) {
                // Fall back to TEE when StrongBox hardware is absent or unavailable.
            } catch (_: ProviderException) {
                // Some OEMs throw ProviderException instead of StrongBoxUnavailableException.
            }
        }
        generator.init(buildSpec(strongBox = false))
        return generator.generateKey()
    }

    private fun encryptString(plainText: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateMasterKey())
        val iv = cipher.iv
        val cipherBytes = cipher.doFinal(plainText.toByteArray(StandardCharsets.UTF_8))
        val combined = ByteArray(iv.size + cipherBytes.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(cipherBytes, 0, combined, iv.size, cipherBytes.size)
        return Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun decryptString(encoded: String): String {
        val combined = Base64.decode(encoded, Base64.NO_WRAP)
        require(combined.size > GCM_IV_LENGTH_BYTES) { "Malformed encrypted payload." }
        val iv = combined.copyOfRange(0, GCM_IV_LENGTH_BYTES)
        val cipherBytes = combined.copyOfRange(GCM_IV_LENGTH_BYTES, combined.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        val spec = GCMParameterSpec(GCM_TAG_LENGTH_BITS, iv)
        cipher.init(Cipher.DECRYPT_MODE, getOrCreateMasterKey(), spec)
        val plainBytes = cipher.doFinal(cipherBytes)
        return String(plainBytes, StandardCharsets.UTF_8)
    }

    private fun isBiometricAvailable(): Boolean =
        BiometricProbe.forSdk(Build.VERSION.SDK_INT) == BiometricProbe.BIOMETRIC_STRONG &&
            BiometricManager.from(this)
                .canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG) ==
            BiometricManager.BIOMETRIC_SUCCESS

    private fun authenticateWithBiometrics(
        reason: String,
        result: MethodChannel.Result,
    ) {
        if (!isBiometricAvailable()) {
            result.success("notAvailable")
            return
        }
        val replied = AtomicBoolean(false)
        fun replyOnce(outcome: String) {
            if (replied.compareAndSet(false, true)) {
                runOnUiThread { result.success(outcome) }
            }
        }

        val executor = ContextCompat.getMainExecutor(this)
        val prompt = BiometricPrompt(
            this,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(
                    authResult: BiometricPrompt.AuthenticationResult,
                ) {
                    replyOnce("authenticated")
                }

                override fun onAuthenticationError(
                    errorCode: Int,
                    errString: CharSequence,
                ) {
                    val outcome = when (errorCode) {
                        BiometricPrompt.ERROR_CANCELED,
                        BiometricPrompt.ERROR_USER_CANCELED,
                        BiometricPrompt.ERROR_NEGATIVE_BUTTON -> "cancelled"
                        BiometricPrompt.ERROR_LOCKOUT,
                        BiometricPrompt.ERROR_LOCKOUT_PERMANENT -> "lockedOut"
                        BiometricPrompt.ERROR_NO_BIOMETRICS,
                        BiometricPrompt.ERROR_HW_NOT_PRESENT,
                        BiometricPrompt.ERROR_HW_UNAVAILABLE -> "notAvailable"
                        else -> "failed"
                    }
                    replyOnce(outcome)
                }
            },
        )
        val promptInfo = BiometricPrompt.PromptInfo.Builder()
            .setTitle("Unlock WellStrand")
            .setSubtitle(reason)
            .setNegativeButtonText("Use PIN")
            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            .build()
        prompt.authenticate(promptInfo)
    }

    private fun handleBackupFilesCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickFile" -> {
                if (pendingFilePickerResult != null) {
                    result.error("PICKER_BUSY", "A file picker request is already active.", null)
                    return
                }
                pendingFilePickerResult = result
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                }
                backupPickerLauncher.launch(intent)
            }
            "saveFile" -> {
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null) {
                    result.error("INVALID_ARGS", "Missing file bytes.", null)
                    return
                }
                if (pendingFileSaveResult != null) {
                    result.error("SAVE_BUSY", "A file save request is already active.", null)
                    return
                }
                val suggestedName = call.argument<String>("suggestedFileName")
                    ?.takeIf { it.isNotBlank() } ?: "phr-export"
                val mimeType = call.argument<String>("mimeType")
                    ?.takeIf { it.isNotBlank() } ?: "application/octet-stream"
                pendingFileSaveResult = result
                pendingSaveBytes = bytes
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = mimeType
                    putExtra(Intent.EXTRA_TITLE, suggestedName)
                }
                backupSaveLauncher.launch(intent)
            }
            else -> result.notImplemented()
        }
    }

    private fun handleShareCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "shareFile") {
            result.notImplemented()
            return
        }
        val bytes = call.argument<ByteArray>("bytes")
        val rawFileName = call.argument<String>("fileName")
        val mimeType = call.argument<String>("mimeType")
            ?.takeIf { it.isNotBlank() } ?: "application/octet-stream"
        val subject = call.argument<String>("subject")
        if (bytes == null || rawFileName.isNullOrBlank()) {
            result.error("INVALID_ARGS", "Missing fileName or bytes.", null)
            return
        }
        activityScope.launch {
            try {
                val (safeName, contentUri) = withContext(Dispatchers.IO) {
                    val name = File(rawFileName).name.replace("..", "_").ifBlank { "shared-file" }
                    val sharedDir = File(cacheDir, "shared").apply { mkdirs() }
                    val outFile = File(sharedDir, name)
                    outFile.writeBytes(bytes)
                    val uri = FileProvider.getUriForFile(
                        this@MainActivity,
                        "$packageName.fileprovider",
                        outFile,
                    )
                    name to uri
                }
                val shareIntent = Intent(Intent.ACTION_SEND).apply {
                    type = mimeType
                    putExtra(Intent.EXTRA_STREAM, contentUri)
                    if (!subject.isNullOrBlank()) {
                        putExtra(Intent.EXTRA_SUBJECT, subject)
                    }
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                val chooser = Intent.createChooser(shareIntent, subject ?: safeName).apply {
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                startActivity(chooser)
                result.success(true)
            } catch (error: Exception) {
                result.error(
                    "SHARE_ERROR",
                    error.message ?: "Unable to share file.",
                    null,
                )
            }
        }
    }

    private fun launchPdfPicker(result: MethodChannel.Result) {
        if (pendingPdfPickerResult != null) {
            result.error("PICKER_BUSY", "A PDF picker request is already active.", null)
            return
        }
        pendingPdfPickerResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/pdf"
        }
        pdfPickerLauncher.launch(intent)
    }

    private fun deliverPickedFile(
        resultCode: Int,
        data: Intent?,
        callback: MethodChannel.Result,
        errorCode: String,
        label: String,
    ) {
        val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            callback.success(null)
            return
        }
        activityScope.launch {
            try {
                val payload = withContext(Dispatchers.IO) {
                    val fileName = resolveDisplayName(uri)
                    val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                        ?: return@withContext null
                    mapOf("fileName" to fileName, "bytes" to bytes)
                }
                if (payload == null) {
                    callback.error(errorCode, "Unable to open selected $label.", null)
                } else {
                    callback.success(payload)
                }
            } catch (error: Exception) {
                callback.error(
                    errorCode,
                    error.message ?: "Failed to read selected $label.",
                    null,
                )
            }
        }
    }

    private fun deliverSavedFile(
        resultCode: Int,
        data: Intent?,
        bytes: ByteArray?,
        callback: MethodChannel.Result,
    ) {
        val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null || bytes == null) {
            callback.success(null)
            return
        }
        activityScope.launch {
            try {
                val savedName = withContext(Dispatchers.IO) {
                    val stream = contentResolver.openOutputStream(uri, "wt")
                        ?: contentResolver.openOutputStream(uri)
                        ?: return@withContext null
                    stream.use { it.write(bytes) }
                    resolveDisplayName(uri)
                }
                if (savedName == null) {
                    callback.error("FILE_SAVE_ERROR", "Unable to open destination file.", null)
                } else {
                    callback.success(savedName)
                }
            } catch (error: Exception) {
                callback.error(
                    "FILE_SAVE_ERROR",
                    error.message ?: "Failed to write destination file.",
                    null,
                )
            }
        }
    }

    private fun resolveDisplayName(uri: Uri): String {
        contentResolver.query(
            uri,
            arrayOf(OpenableColumns.DISPLAY_NAME),
            null,
            null,
            null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0) {
                    val value = cursor.getString(index)
                    if (!value.isNullOrBlank()) {
                        return value
                    }
                }
            }
        }
        return "report.pdf"
    }

    private fun readDeviceCapabilities(): Map<String, Any?> {
        val activityManager =
            getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val memoryInfo = ActivityManager.MemoryInfo()
        activityManager.getMemoryInfo(memoryInfo)

        val statFs = StatFs(filesDir.absolutePath)
        val freeStorageMb = (statFs.availableBytes / BYTES_PER_MIB).toInt()
        val totalRamMb = (memoryInfo.totalMem / BYTES_PER_MIB).toInt()
        val availableRamMb = (memoryInfo.availMem / BYTES_PER_MIB).toInt()

        val rawSocModel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            Build.SOC_MODEL
        } else {
            Build.HARDWARE
        }
        val socModel = if (
            rawSocModel.isNullOrBlank() ||
            rawSocModel.equals("unknown", ignoreCase = true)
        ) {
            Build.HARDWARE
        } else {
            rawSocModel
        }

        return mapOf(
            "totalRamMb" to totalRamMb,
            "availableRamMb" to availableRamMb,
            "freeStorageMb" to freeStorageMb,
            "isLowRamDevice" to activityManager.isLowRamDevice,
            "socModel" to socModel,
            "cpuCores" to Runtime.getRuntime().availableProcessors(),
            "platform" to "android",
        )
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        localLlmBridge.onTrimMemory(level)
    }

    override fun onDestroy() {
        activityScope.cancel()
        pendingNotificationPermissionResult?.success(false)
        pendingNotificationPermissionResult = null
        healthConnectBridge.close()
        localLlmBridge.close()
        super.onDestroy()
    }
}

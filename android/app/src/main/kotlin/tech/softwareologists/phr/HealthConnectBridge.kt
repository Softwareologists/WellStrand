package tech.softwareologists.phr

import android.app.AlertDialog
import android.os.Build
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.HealthConnectFeatures
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.changes.DeletionChange
import androidx.health.connect.client.changes.UpsertionChange
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.request.ChangesTokenRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.*
import org.json.JSONObject
import java.time.Instant
import java.util.Base64
import kotlin.reflect.KClass

internal class HealthConnectBridge(private val activity: FlutterFragmentActivity) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val client by lazy { HealthConnectClient.getOrCreate(activity) }
    private var pending: MethodChannel.Result? = null
    private var requestedRead = emptySet<String>()
    private var requestedWrite = emptySet<String>()
    private var rationale: AlertDialog? = null
    private val permissionLauncher = activity.registerForActivityResult(
        PermissionController.createRequestPermissionResultContract()
    ) { grants ->
        val result = pending
        pending = null
        result?.success(permissionPayload(grants, requestedRead, requestedWrite))
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "checkAvailability") {
            try { result.success(availability()) } catch (error: Exception) { fail(result, error) }
            return
        }
        if (call.method == "readClinical") {
            result.error("UNSUPPORTED", "Health Connect medical records are not supported.", null)
            return
        }
        if (call.method !in setOf("grantedPermissions", "requestPermissions", "read", "write", "delete")) {
            result.notImplemented()
            return
        }
        scope.launch {
            try {
                check(availability() == "available") { "Health Connect is unavailable; install or update the provider." }
                val args = call.arguments as? Map<*, *>
                    ?: throw IllegalArgumentException("Arguments must be a map.")
                when (call.method) {
                    "grantedPermissions", "requestPermissions" -> {
                        val read = keys(args["read"])
                        val write = keys(args["write"])
                        val dataPermissions = read.map { HealthRecordCodec.permission(it, false) }.toSet() +
                            write.map { HealthRecordCodec.permission(it, true) }
                        val permissions = if (
                            call.method == "requestPermissions" &&
                            read.isNotEmpty() &&
                            supportsHistory()
                        ) {
                            dataPermissions + HealthPermission.PERMISSION_READ_HEALTH_DATA_HISTORY
                        } else {
                            dataPermissions
                        }
                        val granted = client.permissionController.getGrantedPermissions()
                        if (call.method == "grantedPermissions" || granted.containsAll(permissions)) {
                            result.success(permissionPayload(granted, read, write))
                        } else if (pending != null) {
                            result.error("PERMISSION_BUSY", "A health permission request is already active.", null)
                        } else {
                            pending = result
                            requestedRead = read
                            requestedWrite = write
                            rationale = AlertDialog.Builder(activity, R.style.HealthDialogTheme)
                                .setTitle("Allow health sync?")
                                .setMessage(HealthConsentText.message(read, write))
                                .setPositiveButton("Choose permissions") { _, _ ->
                                    try { permissionLauncher.launch(permissions) } catch (error: Exception) {
                                        pending = null
                                        fail(result, error)
                                    }
                                }
                                .setNegativeButton("Cancel") { _, _ -> cancelPermissions(granted) }
                                .setOnCancelListener { cancelPermissions(granted) }
                                .show()
                        }
                    }
                    "read" -> {
                        val key = args["platformKey"] as? String
                            ?: throw IllegalArgumentException("Missing platformKey.")
                        requirePermission(key, false)
                        result.success(read(key, args))
                    }
                    "write" -> {
                        val key = args["platformKey"] as? String
                            ?: throw IllegalArgumentException("Missing platformKey.")
                        requirePermission(key, true)
                        val rows = args["records"] as? List<*>
                            ?: throw IllegalArgumentException("records must be a list.")
                        val batch = HealthRecordCodec.decode(key, rows.map {
                            it as? Map<*, *> ?: throw IllegalArgumentException("Record must be a map.")
                        })
                        // Validate the entire batch before performing any external write.
                        if (batch.records.isNotEmpty()) client.insertRecords(batch.records)
                        result.success(mapOf("writtenClientRecordIds" to batch.clientIds))
                    }
                    "delete" -> {
                        val key = args["platformKey"] as? String
                            ?: throw IllegalArgumentException("Missing platformKey.")
                        requirePermission(key, true)
                        val rows = (args["records"] as? List<*>
                            ?: throw IllegalArgumentException("records must be a list.")).map {
                            it as? Map<*, *> ?: throw IllegalArgumentException("Record must be a map.")
                        }
                        val targets = HealthRecordCodec.deleteTargets(key, rows)
                        if (targets.isNotEmpty()) {
                            client.deleteRecords(HealthRecordCodec.recordType(key), emptyList(), targets.keys.toList())
                        }
                        result.success(mapOf("deletedClientRecordIds" to targets.values.flatten()))
                    }
                }
            } catch (error: CancellationException) {
                result.error("CANCELLED", "Health operation cancelled because the activity closed.", null)
                throw error
            } catch (error: Exception) {
                if (pending === result) {
                    pending = null
                    rationale?.dismiss()
                    rationale = null
                }
                fail(result, error)
            }
        }
    }

    private fun availability(): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return "unsupported"
        return when (HealthConnectClient.getSdkStatus(activity)) {
            HealthConnectClient.SDK_AVAILABLE -> "available"
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> {
                val installed = try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        activity.packageManager.getPackageInfo(
                            "com.google.android.apps.healthdata",
                            android.content.pm.PackageManager.PackageInfoFlags.of(0),
                        )
                    } else {
                        @Suppress("DEPRECATION")
                        activity.packageManager.getPackageInfo(
                            "com.google.android.apps.healthdata",
                            0,
                        )
                    }
                    true
                } catch (_: android.content.pm.PackageManager.NameNotFoundException) { false }
                if (installed || Build.VERSION.SDK_INT >= 34) "update_required" else "not_installed"
            }
            else -> "unsupported"
        }
    }

    private fun keys(raw: Any?): Set<String> {
        val list = raw as? List<*> ?: throw IllegalArgumentException("Permission keys must be lists.")
        return list.map {
            val key = it as? String ?: throw IllegalArgumentException("Permission key must be a string.")
            HealthRecordCodec.recordType(key)
            key
        }.toSet()
    }

    private fun permissionPayload(grants: Set<String>, read: Set<String>, write: Set<String>) = mapOf(
        "read" to read.filter { HealthRecordCodec.permission(it, false) in grants },
        "write" to write.filter { HealthRecordCodec.permission(it, true) in grants },
    )

    private fun cancelPermissions(grants: Set<String>) {
        val result = pending
        pending = null
        result?.success(permissionPayload(grants, requestedRead, requestedWrite))
    }

    private fun supportsHistory(): Boolean =
        try {
            client.features.getFeatureStatus(
                HealthConnectFeatures.FEATURE_READ_HEALTH_DATA_HISTORY,
            ) == HealthConnectFeatures.FEATURE_STATUS_AVAILABLE
        } catch (_: Exception) {
            false
        }

    private suspend fun requirePermission(key: String, write: Boolean) {
        if (HealthRecordCodec.permission(key, write) !in client.permissionController.getGrantedPermissions()) {
            throw SecurityException("Health Connect ${if (write) "write" else "read"} permission is not granted for $key.")
        }
    }

    private suspend fun read(key: String, args: Map<*, *>): Map<String, Any?> {
        val rawCursor = args["checkpoint"]
        val hasHistory =
            HealthPermission.PERMISSION_READ_HEALTH_DATA_HISTORY in
                client.permissionController.getGrantedPermissions()
        val cursor = if (rawCursor == null) null else try {
            require(rawCursor is String)
            val json = JSONObject(String(Base64.getUrlDecoder().decode(rawCursor), Charsets.UTF_8))
            require(json.getInt("version") == 1 && json.getString("key") == key)
            val kind = json.getString("kind")
            require(kind in setOf("snapshot", "changes"))
            val token = json.getString("token")
            require(token.isNotBlank())
            val since = if (kind == "snapshot") json.getString("since") else null
            val until = if (kind == "snapshot") json.getString("until") else null
            val page = if (kind == "snapshot") json.getString("page") else null
            if (kind == "snapshot") {
                require(!page.isNullOrBlank())
                require(Instant.parse(since) < Instant.parse(until))
            }
            HealthConnectCursor.fromFields(
                version = 1,
                key = key,
                kind = kind,
                token = token,
                hasHistory = json.optBoolean("history", false),
                since = since,
                until = until,
                page = page,
            )
        } catch (_: Exception) { return mapOf("checkpointExpired" to true) }
        // Re-backfill once history access is granted so older records are imported.
        if (cursor != null && cursor.shouldExpireForHistory(hasHistory)) {
            return mapOf("checkpointExpired" to true)
        }
        if (cursor?.kind == "changes") {
            val changes = client.getChanges(cursor.token)
            if (changes.changesTokenExpired) return mapOf("checkpointExpired" to true)
            return mapOf(
                "records" to changes.changes.filterIsInstance<UpsertionChange>().flatMap {
                    HealthRecordCodec.encode(it.record)
                },
                "deletedPlatformRecordIds" to changes.changes.filterIsInstance<DeletionChange>().map { it.recordId },
                "hasMore" to changes.hasMore,
                "checkpointExpired" to false,
                "nextCheckpoint" to checkpoint(key, "changes", changes.nextChangesToken, hasHistory),
            )
        }
        val since = if (cursor == null) Instant.parse(args["since"] as? String
            ?: throw IllegalArgumentException("Missing since.")) else Instant.parse(cursor.since)
        val type = HealthRecordCodec.recordType(key)
        val changesToken = cursor?.token ?: client.getChangesToken(
            ChangesTokenRequest(recordTypes = setOf(type))
        )
        // Capture changes before the snapshot upper bound so concurrent inserts cannot fall into a gap.
        val until = if (cursor == null) Instant.now() else Instant.parse(cursor.until)
        require(since < until) { "since must precede now." }
        @Suppress("UNCHECKED_CAST")
        val page = client.readRecords(ReadRecordsRequest(
            recordType = type as KClass<Record>,
            timeRangeFilter = TimeRangeFilter.between(since, until),
            pageSize = 500,
            pageToken = cursor?.page,
        ))
        val next = if (page.pageToken == null) checkpoint(key, "changes", changesToken, hasHistory) else {
            encodeCursor(
                HealthConnectCursor.fromFields(
                    version = 1,
                    key = key,
                    kind = "snapshot",
                    token = changesToken,
                    hasHistory = hasHistory,
                    since = since.toString(),
                    until = until.toString(),
                    page = page.pageToken,
                ),
            )
        }
        return mapOf(
            "records" to page.records.flatMap { HealthRecordCodec.encode(it) },
            "deletedPlatformRecordIds" to emptyList<String>(),
            "nextCheckpoint" to next,
            "hasMore" to (page.pageToken != null),
            "checkpointExpired" to false,
        )
    }

    private fun checkpoint(key: String, kind: String, token: String, hasHistory: Boolean): String = encodeCursor(
        HealthConnectCursor.fromFields(
            version = 1,
            key = key,
            kind = kind,
            token = token,
            hasHistory = hasHistory,
        ),
    )

    private fun encodeCursor(cursor: HealthConnectCursor): String = Base64.getUrlEncoder().withoutPadding()
        .encodeToString(JSONObject(cursor.toJsonMap()).toString().toByteArray(Charsets.UTF_8))

    private fun fail(result: MethodChannel.Result, error: Exception) {
        val code = when (error) {
            is SecurityException -> "PERMISSION_DENIED"
            is IllegalArgumentException -> "INVALID_ARGUMENTS"
            is IllegalStateException -> "UNAVAILABLE"
            else -> "HEALTH_CONNECT_ERROR"
        }
        result.error(code, error.message ?: "Health Connect operation failed.", null)
    }

    fun close() {
        rationale?.dismiss()
        rationale = null
        pending?.error("CANCELLED", "Health permission request cancelled because the activity closed.", null)
        pending = null
        scope.cancel()
    }
}

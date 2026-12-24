package tech.softwareologists.phr

import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.*
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.units.BloodGlucose
import androidx.health.connect.client.units.Mass
import androidx.health.connect.client.units.Percentage
import androidx.health.connect.client.units.Pressure
import java.time.Duration
import java.time.Instant
import java.util.Base64
import kotlin.reflect.KClass

internal object HealthRecordCodec {
    val types: Map<String, KClass<out Record>> = linkedMapOf(
        "HeartRate" to HeartRateRecord::class,
        "BloodPressure" to BloodPressureRecord::class,
        "Weight" to WeightRecord::class,
        "Steps" to StepsRecord::class,
        "BloodGlucose" to BloodGlucoseRecord::class,
        "OxygenSaturation" to OxygenSaturationRecord::class,
        "RespiratoryRate" to RespiratoryRateRecord::class,
        "RestingHeartRate" to RestingHeartRateRecord::class,
        "HeartRateVariability" to HeartRateVariabilityRmssdRecord::class,
        "Sleep" to SleepSessionRecord::class,
        "Exercise" to ExerciseSessionRecord::class,
        "Height" to HeightRecord::class,
        "BodyFat" to BodyFatRecord::class,
        "Menstruation" to MenstruationPeriodRecord::class,
    )

    fun recordType(key: String): KClass<out Record> =
        requireNotNull(types[key]) { "Unsupported platformKey: $key" }

    fun permission(key: String, write: Boolean): String = if (write) {
        HealthPermission.getWritePermission(recordType(key))
    } else {
        HealthPermission.getReadPermission(recordType(key))
    }

    fun encode(record: Record): List<Map<String, Any?>> {
        fun entry(type: String, time: Instant, value: Number, unit: String, end: Instant? = null,
                  clientId: String? = record.metadata.clientRecordId): Map<String, Any?> = mapOf(
            "typeId" to type,
            "platformRecordId" to record.metadata.id,
            "time" to time.toString(),
            "endTime" to end?.toString(),
            "value" to value,
            "unit" to unit,
            "sourceApp" to record.metadata.dataOrigin.packageName,
            "clientRecordId" to clientId,
        )
        fun sessionEntry(type: String, start: Instant, end: Instant) =
            entry(type, start, Duration.between(start, end).toMinutes(), "min", end)
        return when (record) {
            is HeartRateRecord -> if (record.samples.isEmpty()) emptyList() else listOf(
                entry("heart_rate", record.startTime,
                    record.samples.map { it.beatsPerMinute.toDouble() }.average(), "/min", record.endTime)
            )
            is BloodPressureRecord -> {
                val ids = bloodPressureClientIds(record.metadata.clientRecordId)
                listOf(
                    entry("blood_pressure_systolic", record.time, record.systolic.inMillimetersOfMercury,
                        "mm[Hg]", clientId = ids?.get(0) ?: record.metadata.clientRecordId),
                    entry("blood_pressure_diastolic", record.time, record.diastolic.inMillimetersOfMercury,
                        "mm[Hg]", clientId = ids?.get(1) ?: record.metadata.clientRecordId),
                )
            }
            is WeightRecord -> listOf(entry("body_weight", record.time, record.weight.inKilograms, "kg"))
            is StepsRecord -> listOf(entry("steps", record.startTime, record.count, "steps", record.endTime))
            is BloodGlucoseRecord -> listOf(entry("blood_glucose", record.time,
                record.level.inMilligramsPerDeciliter, "mg/dL"))
            is OxygenSaturationRecord -> listOf(entry("oxygen_saturation", record.time,
                record.percentage.value, "%"))
            is RespiratoryRateRecord -> listOf(entry("respiratory_rate", record.time, record.rate, "/min"))
            is RestingHeartRateRecord -> listOf(entry("resting_heart_rate", record.time,
                record.beatsPerMinute, "/min"))
            is HeartRateVariabilityRmssdRecord -> listOf(entry("hrv_rmssd", record.time,
                record.heartRateVariabilityMillis, "ms"))
            is SleepSessionRecord -> listOf(sessionEntry("sleep_duration", record.startTime, record.endTime))
            is ExerciseSessionRecord -> listOf(sessionEntry("exercise_minutes", record.startTime, record.endTime))
            is HeightRecord -> listOf(entry("body_height", record.time, record.height.inMeters * 100.0, "cm"))
            is BodyFatRecord -> listOf(entry("body_fat", record.time, record.percentage.value, "%"))
            is MenstruationPeriodRecord -> listOf(entry("menstrual_period", record.startTime, 1, "1", record.endTime))
            else -> throw IllegalArgumentException("Unsupported Health Connect record.")
        }
    }

    data class WriteBatch(val records: List<Record>, val clientIds: List<String>)

    /** The single Health Connect client id of a systolic/diastolic pair written as one record. */
    private fun bloodPressureClientId(ids: List<String>): String = "phr-bp:" + ids.joinToString(":") {
        Base64.getUrlEncoder().withoutPadding().encodeToString(it.toByteArray(Charsets.UTF_8))
    }

    /**
     * Maps the Health Connect client id of each record [decode] wrote for [input] to the row ids it
     * holds: the pair id for blood pressure, each row's own id for every other key. A blood pressure
     * time without exactly one systolic and one diastolic value is left out, so it stays pending.
     */
    fun deleteTargets(key: String, input: List<Map<*, *>>): Map<String, List<String>> {
        recordType(key)
        fun id(row: Map<*, *>): String = requireNotNull((row["clientRecordId"] as? String)?.takeIf { it.isNotBlank() }) {
            "Every delete requires a clientRecordId."
        }
        if (key != "BloodPressure") return input.associate { id(it) to listOf(id(it)) }
        return input.groupBy { it["time"] }.values.mapNotNull { rows ->
            val systolic = rows.singleOrNull { it["typeId"] == "blood_pressure_systolic" }
            val diastolic = rows.singleOrNull { it["typeId"] == "blood_pressure_diastolic" }
            if (rows.size != 2 || systolic == null || diastolic == null) return@mapNotNull null
            val ids = listOf(id(systolic), id(diastolic))
            bloodPressureClientId(ids) to ids
        }.toMap()
    }

    fun decode(key: String, input: List<Map<*, *>>): WriteBatch {
        recordType(key)
        val clientIds = input.map { row ->
            requireNotNull((row["clientRecordId"] as? String)?.takeIf { it.isNotBlank() }) {
                "Every write requires a clientRecordId for idempotency."
            }
        }
        require(clientIds.distinct().size == clientIds.size) { "Duplicate clientRecordId in write batch." }
        fun time(row: Map<*, *>): Instant = Instant.parse(row["time"] as? String
            ?: throw IllegalArgumentException("Missing record time."))
        fun value(row: Map<*, *>, type: String, unit: String): Double {
            require(row["typeId"] == type && row["unit"] == unit) { "Record type or unit does not match $key." }
            val result = (row["value"] as? Number)?.toDouble()
                ?: throw IllegalArgumentException("Missing numeric value.")
            require(result.isFinite()) { "Value must be finite." }
            return result
        }
        fun metadata(row: Map<*, *>): Metadata = Metadata.manualEntry(
            clientRecordId = row["clientRecordId"] as String,
            clientRecordVersion = 1,
        )
        val records = if (key == "BloodPressure") {
            input.groupBy { time(it) }.map { (instant, rows) ->
                require(rows.size == 2) { "Blood pressure requires a systolic/diastolic pair at the same time." }
                val systolic = rows.singleOrNull { it["typeId"] == "blood_pressure_systolic" }
                    ?: throw IllegalArgumentException("Missing systolic blood pressure.")
                val diastolic = rows.singleOrNull { it["typeId"] == "blood_pressure_diastolic" }
                    ?: throw IllegalArgumentException("Missing diastolic blood pressure.")
                val ids = listOf(systolic["clientRecordId"] as String, diastolic["clientRecordId"] as String)
                BloodPressureRecord(
                    time = instant, zoneOffset = null,
                    systolic = Pressure.millimetersOfMercury(value(systolic, "blood_pressure_systolic", "mm[Hg]")),
                    diastolic = Pressure.millimetersOfMercury(value(diastolic, "blood_pressure_diastolic", "mm[Hg]")),
                    metadata = Metadata.manualEntry(clientRecordId = bloodPressureClientId(ids), clientRecordVersion = 1),
                )
            }
        } else input.map { row ->
            val instant = time(row)
            val meta = metadata(row)
            when (key) {
                "Weight" -> WeightRecord(instant, null, Mass.kilograms(value(row, "body_weight", "kg")), meta)
                "BloodGlucose" -> BloodGlucoseRecord(time = instant, zoneOffset = null,
                    level = BloodGlucose.milligramsPerDeciliter(value(row, "blood_glucose", "mg/dL")), metadata = meta)
                "OxygenSaturation" -> OxygenSaturationRecord(instant, null,
                    Percentage(value(row, "oxygen_saturation", "%")), meta)
                "RespiratoryRate" -> RespiratoryRateRecord(instant, null, value(row, "respiratory_rate", "/min"), meta)
                "HeartRate", "Steps" -> {
                    val end = Instant.parse(row["endTime"] as? String
                        ?: throw IllegalArgumentException("Interval records require endTime."))
                    require(end > instant) { "endTime must follow time." }
                    val number = if (key == "Steps") value(row, "steps", "steps") else value(row, "heart_rate", "/min")
                    require(number >= 0 && number < Long.MAX_VALUE.toDouble() && number % 1.0 == 0.0) {
                        "Steps and heart rate require nonnegative whole values."
                    }
                    val record: Record =
                        if (key == "Steps") StepsRecord(instant, null, end, null, number.toLong(), meta)
                        else HeartRateRecord(instant, null, end, null,
                            listOf(HeartRateRecord.Sample(instant, number.toLong())), meta)
                    record
                }
                else -> throw IllegalArgumentException("Unsupported platformKey: $key")
            }
        }
        return WriteBatch(records, clientIds)
    }

    private fun bloodPressureClientIds(id: String?): List<String>? {
        if (id?.startsWith("phr-bp:") != true) return null
        return try {
            id.removePrefix("phr-bp:").split(":").takeIf { it.size == 2 }?.map {
                String(Base64.getUrlDecoder().decode(it), Charsets.UTF_8)
            }
        } catch (_: IllegalArgumentException) { null }
    }
}

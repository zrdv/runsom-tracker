package ru.runsom.tracker

import android.content.Context
import android.os.SystemClock
import android.provider.Settings
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.max

object TrackingStore {
    const val maxDurationMs = 12L * 60L * 60L * 1000L
    private const val prefsName = "runsom_active_workout"

    private fun prefs(context: Context) = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)

    fun isActive(context: Context): Boolean = prefs(context).getBoolean("active", false)

    @Synchronized
    fun start(context: Context, id: String) {
        val nowWall = System.currentTimeMillis()
        val nowElapsed = SystemClock.elapsedRealtime()
        prefs(context).edit().clear()
            .putBoolean("active", true)
            .putString("id", id)
            .putLong("startedAtMs", nowWall)
            .putLong("startedElapsedMs", nowElapsed)
            .putLong("segmentStartedElapsedMs", nowElapsed)
            .putLong("activeAccumulatedMs", 0L)
            .putBoolean("paused", false)
            .putString("pauses", "[]")
            .putInt("steps", 0)
            .putInt("detectorSinceCounter", 0)
            .putInt("motionSeconds", 0)
            .putLong("heartbeatElapsedMs", nowElapsed)
            .putInt("bootCount", currentBootCount(context))
            .putLong("lastMotionSecond", -1L)
            .putBoolean("motionInBucket", false)
            .commit()
    }

    @Synchronized
    fun pause(context: Context) {
        if (!isActive(context)) return
        val p = prefs(context)
        if (p.getBoolean("paused", false)) return
        val nowElapsed = SystemClock.elapsedRealtime()
        val accumulated = activeMs(context, nowElapsed)
        p.edit()
            .putLong("activeAccumulatedMs", accumulated)
            .putBoolean("paused", true)
            .putLong("pauseStartedAtMs", System.currentTimeMillis())
            .putLong("pauseStartedElapsedMs", nowElapsed)
            .commit()
    }

    @Synchronized
    fun resume(context: Context) {
        if (!isActive(context)) return
        val p = prefs(context)
        if (!p.getBoolean("paused", false)) return
        appendPause(context, p.getLong("pauseStartedAtMs", System.currentTimeMillis()), System.currentTimeMillis())
        p.edit()
            .putBoolean("paused", false)
            .putLong("segmentStartedElapsedMs", SystemClock.elapsedRealtime())
            .remove("pauseStartedAtMs")
            .remove("pauseStartedElapsedMs")
            .commit()
    }

    @Synchronized
    fun finish(context: Context): Map<String, Any?>? {
        if (!isActive(context)) return null
        val result = snapshot(context)
        clear(context)
        return result
    }

    @Synchronized
    fun clear(context: Context) {
        prefs(context).edit().clear().commit()
    }

    @Synchronized
    fun snapshot(context: Context): Map<String, Any?>? {
        if (!isActive(context)) return null
        val p = prefs(context)
        val nowElapsed = SystemClock.elapsedRealtime()
        val startedElapsed = p.getLong("startedElapsedMs", nowElapsed)
        if (nowElapsed < startedElapsed) return null
        val totalMs = nowElapsed - startedElapsed
        val pauseArray = JSONArray(p.getString("pauses", "[]"))
        val pauses = mutableListOf<Map<String, String>>()
        for (index in 0 until pauseArray.length()) {
            val item = pauseArray.getJSONObject(index)
            pauses += mapOf(
                "startedAt" to item.getString("startedAt"),
                "endedAt" to item.getString("endedAt"),
            )
        }
        if (p.getBoolean("paused", false)) {
            pauses += mapOf(
                "startedAt" to isoDate(p.getLong("pauseStartedAtMs", System.currentTimeMillis())),
                "endedAt" to isoDate(System.currentTimeMillis()),
            )
        }
        return mapOf(
            "active" to true,
            "id" to (p.getString("id", "") ?: ""),
            "startedAtMs" to p.getLong("startedAtMs", System.currentTimeMillis()),
            "endedAtMs" to System.currentTimeMillis(),
            "activeSeconds" to (activeMs(context, nowElapsed) / 1000L).toInt(),
            "totalSeconds" to (totalMs / 1000L).toInt(),
            "isPaused" to p.getBoolean("paused", false),
            "steps" to p.getInt("steps", 0),
            "hasStepSensor" to p.getBoolean("hasStepSensor", false),
            "motionSeconds" to p.getInt("motionSeconds", 0),
            "trackingGapSeconds" to (p.getLong("trackingGapMs", 0L) / 1000L).toInt(),
            "timeChanged" to p.getBoolean("timeChanged", false),
            "pauses" to pauses,
            "deviceTimezone" to java.time.ZoneId.systemDefault().id,
        )
    }

    fun activeMs(context: Context, nowElapsed: Long = SystemClock.elapsedRealtime()): Long {
        val p = prefs(context)
        val accumulated = p.getLong("activeAccumulatedMs", 0L)
        if (p.getBoolean("paused", false)) return accumulated
        return accumulated + max(0L, nowElapsed - p.getLong("segmentStartedElapsedMs", nowElapsed))
    }

    fun totalMs(context: Context): Long {
        val started = prefs(context).getLong("startedElapsedMs", SystemClock.elapsedRealtime())
        return max(0L, SystemClock.elapsedRealtime() - started)
    }

    fun setStepSensorAvailable(context: Context, available: Boolean) {
        prefs(context).edit().putBoolean("hasStepSensor", available).apply()
    }

    @Synchronized
    fun onStepReading(context: Context, sensorValue: Float) {
        val p = prefs(context)
        val hasPrevious = p.getBoolean("stepBaselineSet", false)
        val previous = p.getFloat("lastStepValue", sensorValue)
        val detectorSteps = p.getInt("detectorSinceCounter", 0)
        val editor = p.edit()
            .putFloat("lastStepValue", sensorValue)
            .putBoolean("stepBaselineSet", true)
            .putInt("detectorSinceCounter", 0)
        if (hasPrevious && !p.getBoolean("paused", false) && sensorValue >= previous) {
            // TYPE_STEP_COUNTER is cumulative since boot. The detector has
            // already added its immediate events, so only add the remainder.
            // There is deliberately no small upper clamp: the delta is also
            // how a restarted service catches up after a listener gap.
            val counterDelta = (sensorValue - previous).toInt().coerceAtLeast(0)
            val missingFromDetector = (counterDelta - detectorSteps).coerceAtLeast(0)
            editor.putInt("steps", p.getInt("steps", 0) + missingFromDetector)
        }
        editor.apply()
    }

    @Synchronized
    fun onStepDetected(context: Context, count: Int = 1) {
        val p = prefs(context)
        if (!isActive(context)) return
        val safeCount = count.coerceAtLeast(0)
        val editor = p.edit()
            .putInt(
                "detectorSinceCounter",
                p.getInt("detectorSinceCounter", 0) + safeCount,
            )
        // Paused steps are used only to reconcile the cumulative counter.
        if (!p.getBoolean("paused", false)) {
            editor.putInt("steps", p.getInt("steps", 0) + safeCount)
        }
        editor.apply()
    }

    @Synchronized
    fun onAccelerometer(context: Context, moving: Boolean) {
        val p = prefs(context)
        if (!isActive(context) || p.getBoolean("paused", false)) return
        val second = SystemClock.elapsedRealtime() / 1000L
        val lastSecond = p.getLong("lastMotionSecond", -1L)
        val priorMoving = p.getBoolean("motionInBucket", false)
        val editor = p.edit()
        if (lastSecond >= 0 && second != lastSecond && priorMoving) {
            editor.putInt("motionSeconds", p.getInt("motionSeconds", 0) + 1)
        }
        editor.putLong("lastMotionSecond", second)
            .putBoolean("motionInBucket", if (second == lastSecond) priorMoving || moving else moving)
            .apply()
    }

    fun heartbeat(context: Context) {
        prefs(context).edit().putLong("heartbeatElapsedMs", SystemClock.elapsedRealtime()).apply()
    }

    /**
     * BOOT_COMPLETED alone is not sufficient proof of a physical reboot on
     * heavily customised Android builds. Compare the boot session captured at
     * workout start and fall back to the monotonic clock for records created by
     * older app versions.
     */
    fun wasDeviceRebooted(context: Context): Boolean {
        val p = prefs(context)
        val storedBootCount = p.getInt("bootCount", unknownBootCount)
        val bootCount = currentBootCount(context)
        if (storedBootCount != unknownBootCount && bootCount != unknownBootCount) {
            return storedBootCount != bootCount
        }

        val nowElapsed = SystemClock.elapsedRealtime()
        val startedElapsed = p.getLong("startedElapsedMs", nowElapsed)
        val heartbeatElapsed = p.getLong("heartbeatElapsedMs", startedElapsed)
        return nowElapsed < startedElapsed || nowElapsed < heartbeatElapsed
    }

    fun recordRestartGap(context: Context) {
        val p = prefs(context)
        val heartbeat = p.getLong("heartbeatElapsedMs", 0L)
        if (heartbeat == 0L) return
        val gap = SystemClock.elapsedRealtime() - heartbeat - 3000L
        if (gap > 0) p.edit().putLong("trackingGapMs", p.getLong("trackingGapMs", 0L) + gap).commit()
    }

    fun markTimeChanged(context: Context) {
        if (isActive(context)) prefs(context).edit().putBoolean("timeChanged", true).commit()
    }

    fun setStartupMessage(context: Context, message: String) {
        context.getSharedPreferences("runsom_messages", Context.MODE_PRIVATE).edit()
            .putString("startup", message).commit()
    }

    fun consumeStartupMessage(context: Context): String? {
        val p = context.getSharedPreferences("runsom_messages", Context.MODE_PRIVATE)
        val value = p.getString("startup", null)
        if (value != null) p.edit().remove("startup").commit()
        return value
    }

    private fun appendPause(context: Context, startedAt: Long, endedAt: Long) {
        val p = prefs(context)
        val array = JSONArray(p.getString("pauses", "[]"))
        array.put(JSONObject().apply {
            put("startedAt", isoDate(startedAt))
            put("endedAt", isoDate(endedAt))
        })
        p.edit().putString("pauses", array.toString()).commit()
    }

    private fun isoDate(milliseconds: Long): String =
        java.time.Instant.ofEpochMilli(milliseconds).atZone(java.time.ZoneId.systemDefault()).toOffsetDateTime().toString()

    private fun currentBootCount(context: Context): Int = try {
        Settings.Global.getInt(
            context.contentResolver,
            Settings.Global.BOOT_COUNT,
            unknownBootCount,
        )
    } catch (_: SecurityException) {
        unknownBootCount
    }

    private const val unknownBootCount = -1
}

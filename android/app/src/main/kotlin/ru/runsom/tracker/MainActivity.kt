package ru.runsom.tracker

import android.Manifest
import android.app.job.JobInfo
import android.app.job.JobScheduler
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingNotificationPermission: MethodChannel.Result? = null
    private var pendingActivityPermission: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler(::handleMethodCall)
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "loadEncryptedData" -> result.success(SecureStorage.load(this))
                "saveEncryptedData" -> {
                    RunsomApiSynchronizer.saveFromFlutter(
                        this,
                        call.argument<String>("json") ?: "{}",
                    )
                    result.success(null)
                }
                "getActiveWorkout" -> result.success(TrackingStore.snapshot(this))
                "startWorkout" -> {
                    val id = call.argument<String>("id") ?: error("Workout ID is required")
                    TrackingStore.start(this, id)
                    ContextCompat.startForegroundService(this, Intent(this, WorkoutService::class.java))
                    result.success(null)
                }
                "pauseWorkout" -> {
                    TrackingStore.pause(this)
                    result.success(null)
                }
                "resumeWorkout" -> {
                    TrackingStore.resume(this)
                    result.success(null)
                }
                "finishWorkout" -> {
                    val snapshot = TrackingStore.finish(this)
                    stopService(Intent(this, WorkoutService::class.java))
                    result.success(snapshot)
                }
                "cancelWorkout" -> {
                    TrackingStore.clear(this)
                    stopService(Intent(this, WorkoutService::class.java))
                    result.success(null)
                }
                "hasNotificationPermission" -> result.success(hasNotificationPermission())
                "requestNotificationPermission" -> requestNotificationPermission(result)
                "requestActivityPermission" -> requestActivityPermission(result)
                "isIgnoringBatteryOptimizations" -> {
                    val manager = getSystemService(PowerManager::class.java)
                    result.success(manager.isIgnoringBatteryOptimizations(packageName))
                }
                "openBatterySettings" -> {
                    val intent = Intent(
                        Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                        Uri.parse("package:$packageName"),
                    )
                    startActivity(intent)
                    result.success(null)
                }
                "consumeStartupMessage" -> result.success(TrackingStore.consumeStartupMessage(this))
                "scheduleUpload" -> {
                    scheduleUpload()
                    result.success(null)
                }
                "syncActivities" -> {
                    Thread {
                        RunsomApiSynchronizer.sync(this)
                        val updated = SecureStorage.load(this)
                        runOnUiThread { result.success(updated) }
                    }.start()
                }
                "retryActivity" -> {
                    val id = call.argument<String>("id") ?: error("Activity ID is required")
                    RunsomApiSynchronizer.retryActivity(this, id)
                    result.success(null)
                }
                "checkConnection" -> {
                    val serverUrl = call.argument<String>("serverUrl")?.trim().orEmpty()
                    val token = call.argument<String>("token")?.trim().orEmpty()
                    Thread {
                        val check = RunsomApiSynchronizer.checkConnection(serverUrl, token)
                        runOnUiThread { result.success(check) }
                    }.start()
                }
                "disconnectConnection" -> {
                    if (TrackingStore.isActive(this)) {
                        result.success(null)
                    } else {
                        Thread {
                            RunsomApiSynchronizer.disconnect(this)
                            getSystemService(JobScheduler::class.java).cancel(uploadJobId)
                            val updated = SecureStorage.load(this)
                            runOnUiThread { result.success(updated) }
                        }.start()
                    }
                }
                "fetchActivityHistory" -> {
                    val page = call.argument<Number>("page")?.toInt() ?: 1
                    val pageSize = call.argument<Number>("pageSize")?.toInt() ?: 20
                    Thread {
                        val response = RunsomApiSynchronizer.fetchActivityHistory(
                            this,
                            page,
                            pageSize,
                        )
                        runOnUiThread { result.success(response) }
                    }.start()
                }
                "fetchActivityDetail" -> {
                    val id = call.argument<String>("id")?.trim().orEmpty()
                    Thread {
                        val response = RunsomApiSynchronizer.fetchActivityDetail(this, id)
                        runOnUiThread { result.success(response) }
                    }.start()
                }
                "fetchWalletBalance" -> {
                    Thread {
                        val response = RunsomApiSynchronizer.fetchWalletBalance(this)
                        runOnUiThread { result.success(response) }
                    }.start()
                }
                else -> result.notImplemented()
            }
        } catch (exception: Exception) {
            result.error("RUNSOM_NATIVE_ERROR", exception.message, exception.stackTraceToString())
        }
    }

    private fun hasNotificationPermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (hasNotificationPermission()) {
            result.success(true)
            return
        }
        if (pendingNotificationPermission != null) {
            result.error("PERMISSION_PENDING", "Notification permission request is already open", null)
            return
        }
        pendingNotificationPermission = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), notificationPermissionCode)
    }

    private fun requestActivityPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            ContextCompat.checkSelfPermission(this, Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (pendingActivityPermission != null) {
            result.error("PERMISSION_PENDING", "Activity permission request is already open", null)
            return
        }
        pendingActivityPermission = result
        requestPermissions(arrayOf(Manifest.permission.ACTIVITY_RECOGNITION), activityPermissionCode)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        when (requestCode) {
            notificationPermissionCode -> {
                pendingNotificationPermission?.success(granted)
                pendingNotificationPermission = null
            }
            activityPermissionCode -> {
                pendingActivityPermission?.success(granted)
                pendingActivityPermission = null
            }
        }
    }

    private fun scheduleUpload() {
        val scheduler = getSystemService(JobScheduler::class.java)
        scheduler.schedule(
            JobInfo.Builder(uploadJobId, ComponentName(this, WorkoutUploadJobService::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPersisted(true)
                .setBackoffCriteria(30_000L, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
                .build(),
        )
    }

    companion object {
        private const val channelName = "ru.runsom.tracker/native"
        private const val notificationPermissionCode = 7811
        private const val activityPermissionCode = 7812
        private const val uploadJobId = 7814
    }
}

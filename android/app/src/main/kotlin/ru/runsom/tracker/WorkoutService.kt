package ru.runsom.tracker

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import kotlin.math.abs
import kotlin.math.sqrt

class WorkoutService : Service(), SensorEventListener {
    private lateinit var sensorManager: SensorManager
    private val handler = Handler(Looper.getMainLooper())
    private var stepSensor: Sensor? = null
    private var stepDetector: Sensor? = null
    private var accelerometer: Sensor? = null

    private val timeReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            TrackingStore.markTimeChanged(this@WorkoutService)
        }
    }

    private val ticker = object : Runnable {
        override fun run() {
            if (!TrackingStore.isActive(this@WorkoutService)) {
                stopSelf()
                return
            }
            if (TrackingStore.totalMs(this@WorkoutService) >= TrackingStore.maxDurationMs) {
                TrackingStore.clear(this@WorkoutService)
                TrackingStore.setStartupMessage(
                    this@WorkoutService,
                    "Тренировка автоматически отменена: превышен лимит 12 часов.",
                )
                stopSelf()
                return
            }
            TrackingStore.heartbeat(this@WorkoutService)
            updateNotification()
            handler.postDelayed(this, 1000L)
        }
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        sensorManager = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        stepSensor = sensorManager.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        stepDetector = sensorManager.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR)
        accelerometer = sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        TrackingStore.recordRestartGap(this)
        registerReceiver(
            timeReceiver,
            IntentFilter().apply {
                addAction(Intent.ACTION_TIME_CHANGED)
                addAction(Intent.ACTION_TIMEZONE_CHANGED)
            },
        )
        registerSensors()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!TrackingStore.isActive(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        ServiceCompat.startForeground(
            this,
            notificationId,
            buildNotification(),
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH else 0,
        )
        handler.removeCallbacks(ticker)
        handler.post(ticker)
        return START_STICKY
    }

    private fun registerSensors() {
        val activityGranted = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            ContextCompat.checkSelfPermission(this, Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED
        val counterRegistered = activityGranted &&
            (stepSensor?.let {
                sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_UI)
            } ?: false)
        val detectorRegistered = activityGranted &&
            (stepDetector?.let {
                sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_UI)
            } ?: false)
        TrackingStore.setStepSensorAvailable(this, counterRegistered || detectorRegistered)
        accelerometer?.let { sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_UI) }
    }

    override fun onSensorChanged(event: SensorEvent) {
        when (event.sensor.type) {
            Sensor.TYPE_STEP_COUNTER -> TrackingStore.onStepReading(this, event.values[0])
            Sensor.TYPE_STEP_DETECTOR -> {
                TrackingStore.onStepDetected(this, event.values.sum().toInt().coerceAtLeast(1))
            }
            Sensor.TYPE_ACCELEROMETER -> {
                val magnitude = sqrt(
                    event.values[0] * event.values[0] +
                        event.values[1] * event.values[1] +
                        event.values[2] * event.values[2],
                )
                TrackingStore.onAccelerometer(this, abs(magnitude - SensorManager.GRAVITY_EARTH) > 1.35f)
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    private fun updateNotification() {
        val manager = getSystemService(NotificationManager::class.java)
        manager.notify(notificationId, buildNotification())
    }

    private fun buildNotification(): android.app.Notification {
        val state = TrackingStore.snapshot(this)
        val activeSeconds = state?.get("activeSeconds") as? Int ?: 0
        val paused = state?.get("isPaused") as? Boolean ?: false
        val hours = activeSeconds / 3600
        val minutes = (activeSeconds % 3600) / 60
        val seconds = activeSeconds % 60
        val time = "%02d:%02d:%02d".format(hours, minutes, seconds)
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pending = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, channelId)
            .setSmallIcon(R.drawable.ic_stat_runsom)
            .setContentTitle(if (paused) "Runsom · пауза" else "Runsom · активность идёт")
            .setContentText("Активное время $time")
            .setContentIntent(pending)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_WORKOUT)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .build()
    }

    private fun createNotificationChannel() {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(channelId, "Активная тренировка", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Неубиваемый таймер Runsom Tracker"
                setShowBadge(false)
            },
        )
    }

    override fun onDestroy() {
        handler.removeCallbacks(ticker)
        sensorManager.unregisterListener(this)
        unregisterReceiver(timeReceiver)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        private const val channelId = "runsom_active_workout"
        private const val notificationId = 4401
    }
}

package ru.runsom.tracker

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action != Intent.ACTION_BOOT_COMPLETED || !TrackingStore.isActive(context)) {
            return
        }

        if (TrackingStore.wasDeviceRebooted(context)) {
            TrackingStore.clear(context)
            TrackingStore.setStartupMessage(
                context,
                "Тренировка отменена из-за перезагрузки устройства.",
            )
            return
        }

        // Some vendor Android builds may repeat BOOT_COMPLETED after a soft
        // framework recovery. The boot session is unchanged, so the workout is
        // still valid and its foreground service only needs to be restored.
        ContextCompat.startForegroundService(
            context,
            Intent(context, WorkoutService::class.java),
        )
    }
}

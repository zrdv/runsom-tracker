package ru.runsom.tracker

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action == Intent.ACTION_BOOT_COMPLETED && TrackingStore.isActive(context)) {
            TrackingStore.clear(context)
            TrackingStore.setStartupMessage(
                context,
                "Тренировка отменена из-за перезагрузки устройства.",
            )
        }
    }
}

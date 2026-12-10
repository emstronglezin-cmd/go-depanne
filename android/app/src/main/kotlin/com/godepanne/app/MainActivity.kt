package com.godepanne.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.os.Build
import io.flutter.embedding.android.FlutterActivity

/**
 * Crée le canal de notification "missions" avant tout affichage.
 *
 * L'identifiant doit rester identique à celui utilisé par la fonction Edge
 * `dispatch-push` et au manifeste (default_notification_channel_id).
 */
class MainActivity : FlutterActivity() {
    override fun onStart() {
        super.onStart()
        createMissionChannel()
    }

    private fun createMissionChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val channel = NotificationChannel(
            "missions",
            "Missions",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Demandes, acceptations et messages Go Dépanne"
            enableLights(true)
            enableVibration(true)
            setSound(
                android.provider.Settings.System.DEFAULT_NOTIFICATION_URI,
                attributes,
            )
        }
        val manager = getSystemService(NotificationManager::class.java)
        manager?.createNotificationChannel(channel)
    }
}

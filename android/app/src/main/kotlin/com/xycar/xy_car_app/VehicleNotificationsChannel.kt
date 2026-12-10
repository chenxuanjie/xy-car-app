package com.xycar.xy_car_app

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class VehicleNotificationsChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "xy_car/vehicle_notifications")
    private val manager = activity.getSystemService(NotificationManager::class.java)
    private var pendingPermission: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(::onMethodCall)
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAllowed" -> result.success(isAllowed())
            "requestPermission" -> requestPermission(result)
            "openSettings" -> openSettings(result)
            "showOnline" -> {
                val vehicleId = call.argument<String>("vehicleId")
                val channelName = call.argument<String>("channelName")
                val title = call.argument<String>("title")
                val body = call.argument<String>("body")
                if (vehicleId == null || channelName == null || title == null || body == null) {
                    result.error("invalid_notification", "Vehicle notification fields are missing", null)
                    return
                }
                showOnline(vehicleId, channelName, title, body)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun hasPermission() = Build.VERSION.SDK_INT < 33 ||
        activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
        PackageManager.PERMISSION_GRANTED

    private fun isAllowed() = hasPermission() && manager.areNotificationsEnabled() &&
        (Build.VERSION.SDK_INT < 26 ||
            manager.getNotificationChannel(CHANNEL_ID)?.importance != NotificationManager.IMPORTANCE_NONE)

    private fun requestPermission(result: MethodChannel.Result) {
        if (hasPermission() || Build.VERSION.SDK_INT < 33) {
            result.success(isAllowed())
            return
        }
        if (pendingPermission != null) {
            result.error("notification_permission_busy", "A permission request is already open", null)
            return
        }
        pendingPermission = result
        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_CODE)
    }

    fun completePermissionRequest(requestCode: Int) {
        if (requestCode != REQUEST_CODE) return
        val result = pendingPermission ?: return
        pendingPermission = null
        result.success(isAllowed())
    }

    private fun openSettings(result: MethodChannel.Result) {
        val intent = if (Build.VERSION.SDK_INT >= 26) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", activity.packageName, null))
        }
        try {
            activity.startActivity(intent)
            result.success(null)
        } catch (error: ActivityNotFoundException) {
            result.error("notification_settings_unavailable", error.message, null)
        }
    }

    @Suppress("DEPRECATION")
    private fun showOnline(vehicleId: String, channelName: String, title: String, body: String) {
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, channelName, NotificationManager.IMPORTANCE_DEFAULT),
            )
        }
        if (!isAllowed()) return
        val launch = activity.packageManager.getLaunchIntentForPackage(activity.packageName) ?: return
        launch.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val pending = PendingIntent.getActivity(
            activity, 0, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(activity, CHANNEL_ID)
            else Notification.Builder(activity)
        val notification = builder.setSmallIcon(R.drawable.ic_stat_vehicle_online)
            .setContentTitle(title)
            .setContentText(body)
            .setContentIntent(pending)
            .setAutoCancel(true)
            .build()
        try {
            manager.notify(vehicleId, NOTIFICATION_ID, notification)
        } catch (_: SecurityException) {
            // The system permission can be revoked between the check and post.
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        pendingPermission?.error("notification_unavailable", "Activity closed", null)
        pendingPermission = null
    }

    private companion object {
        const val CHANNEL_ID = "vehicle_online"
        const val REQUEST_CODE = 48173
        const val NOTIFICATION_ID = 1
    }
}

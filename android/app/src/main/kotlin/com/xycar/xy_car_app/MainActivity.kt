package com.xycar.xy_car_app

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var installPermissionChannel: MethodChannel? = null
    private var vehicleNotifications: VehicleNotificationsChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        vehicleNotifications = VehicleNotificationsChannel(
            this, flutterEngine.dartExecutor.binaryMessenger,
        )
        installPermissionChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "xy_car/install_permission",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "ensureInstallPermission") {
                    result.notImplemented()
                } else if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                    packageManager.canRequestPackageInstalls()
                ) {
                    result.success(true)
                } else {
                    try {
                        startActivity(
                            Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.fromParts("package", packageName, null),
                            )
                        )
                        result.success(false)
                    } catch (error: ActivityNotFoundException) {
                        result.error("SETTINGS_UNAVAILABLE", error.message, null)
                    }
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        vehicleNotifications?.close()
        vehicleNotifications = null
        installPermissionChannel?.setMethodCallHandler(null)
        installPermissionChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        vehicleNotifications?.completePermissionRequest(requestCode)
    }
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'vehicle_discovery.dart';

const vehicleOnlineNotificationPreference = 'station.notifyVehicleOnline';

abstract final class VehicleNotifications {
  static const _channel = MethodChannel('xy_car/vehicle_notifications');

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> isAllowed() async =>
      await _channel.invokeMethod<bool>('isAllowed') ?? false;

  static Future<bool> requestPermission() async =>
      await _channel.invokeMethod<bool>('requestPermission') ?? false;

  static Future<void> openSettings() =>
      _channel.invokeMethod<void>('openSettings');

  static Future<void> showOnline(String vehicleId, {required bool english}) =>
      _channel.invokeMethod<void>('showOnline', {
        'vehicleId': vehicleId,
        'channelName': english ? 'Vehicle online' : '小车上线',
        'title': english ? 'Vehicle online' : '小车上线',
        'body': english ? '$vehicleId is online' : '$vehicleId 已上线',
      });
}

final class VehicleOnlineMonitor {
  VehicleOnlineMonitor(this._notify);

  final Future<void> Function(String id) _notify;
  final _status = <String, bool>{};
  bool _baselineRecorded = false;

  void reset() {
    _status.clear();
    _baselineRecorded = false;
  }

  void observe(List<DiscoveredVehicle> vehicles) {
    for (final vehicle in vehicles) {
      final previous = _status[vehicle.id];
      _status[vehicle.id] = vehicle.online;
      if (_baselineRecorded && vehicle.online && previous != true) {
        unawaited(_post(vehicle.id));
      }
    }
    _baselineRecorded = true;
  }

  Future<void> _post(String vehicleId) async {
    try {
      await _notify(vehicleId);
    } on PlatformException catch (error) {
      debugPrint('Vehicle online notification failed: ${error.code}');
    } on MissingPluginException catch (error) {
      debugPrint('Vehicle online notification unavailable: $error');
    }
  }
}

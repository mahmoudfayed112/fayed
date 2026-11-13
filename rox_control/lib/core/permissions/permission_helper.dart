import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

/// Requests the runtime permissions BLE needs, handling the Android version
/// split (12+ uses bluetoothScan/bluetoothConnect; older uses location).
class PermissionHelper {
  /// Returns true if all required permissions are granted.
  static Future<bool> ensureBlePermissions() async {
    if (Platform.isIOS) {
      // iOS prompts via the Info.plist usage strings on first BLE use.
      final status = await Permission.bluetooth.request();
      return status.isGranted || status.isLimited;
    }

    if (Platform.isAndroid) {
      // Request the modern set; on <12 these resolve as granted/not-applicable
      // and we fall back to location.
      final results = await <Permission>[
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
      ].request();

      final scanOk = results[Permission.bluetoothScan]?.isGranted ?? false;
      final connectOk = results[Permission.bluetoothConnect]?.isGranted ?? false;
      final locationOk = results[Permission.locationWhenInUse]?.isGranted ?? false;

      // On Android 12+, scan + connect are what matter. On older devices the
      // scan/connect permissions don't exist, so location is the gate.
      return (scanOk && connectOk) || locationOk;
    }

    return true;
  }
}

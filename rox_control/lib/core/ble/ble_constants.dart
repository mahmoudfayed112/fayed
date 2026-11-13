/// Known / candidate BLE identifiers for the ROX01 car.
///
/// These are placeholders until the real protocol is discovered using the
/// Inspect screen. As you learn the device's actual service and
/// characteristic UUIDs, fill them in here so the control layer can target
/// them directly instead of relying on manual exploration.
class RoxBle {
  RoxBle._();

  /// Advertised name prefixes used to highlight the car in the scan list.
  /// Adjust once you see what the ROX01 actually advertises.
  static const List<String> nameHints = <String>[
    'ROX',
    'ROX01',
    'Rox',
  ];

  /// Primary service UUID (unknown — fill in after discovery).
  /// Example format: '0000ffe0-0000-1000-8000-00805f9b34fb'
  static const String? serviceUuid = null;

  /// Characteristic the car accepts commands on (write). Unknown for now.
  static const String? writeCharacteristicUuid = null;

  /// Characteristic the car pushes state/telemetry on (notify). Unknown.
  static const String? notifyCharacteristicUuid = null;

  /// Default MTU to request after connecting (larger = fewer fragmented writes).
  static const int preferredMtu = 185;
}

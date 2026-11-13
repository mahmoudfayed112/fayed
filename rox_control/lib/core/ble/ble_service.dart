import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ble_constants.dart';

/// Central BLE manager: scanning, connecting, service discovery, and
/// read/write/notify on characteristics. Exposes [ChangeNotifier] so the UI
/// can rebuild on state changes, plus raw streams for finer control.
class BleService extends ChangeNotifier {
  BleService() {
    _adapterSub = FlutterBluePlus.adapterState.listen((state) {
      _adapterState = state;
      notifyListeners();
    });
  }

  // ---- Adapter ----
  BluetoothAdapterState _adapterState = BluetoothAdapterState.unknown;
  BluetoothAdapterState get adapterState => _adapterState;
  bool get isBluetoothOn => _adapterState == BluetoothAdapterState.on;

  StreamSubscription<BluetoothAdapterState>? _adapterSub;

  // ---- Scanning ----
  final Map<DeviceIdentifier, ScanResult> _results = {};
  List<ScanResult> get scanResults {
    final list = _results.values.toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi));
    return list;
  }

  bool _isScanning = false;
  bool get isScanning => _isScanning;

  StreamSubscription<List<ScanResult>>? _scanSub;
  StreamSubscription<bool>? _isScanningSub;

  Future<void> startScan({Duration timeout = const Duration(seconds: 12)}) async {
    _results.clear();
    notifyListeners();

    _isScanningSub ??= FlutterBluePlus.isScanning.listen((scanning) {
      _isScanning = scanning;
      notifyListeners();
    });

    _scanSub ??= FlutterBluePlus.scanResults.listen((results) {
      for (final r in results) {
        _results[r.device.remoteId] = r;
      }
      notifyListeners();
    });

    // Scan broadly (no service filter) since the ROX01 service UUID is unknown.
    await FlutterBluePlus.startScan(timeout: timeout, androidUsesFineLocation: true);
  }

  Future<void> stopScan() async {
    await FlutterBluePlus.stopScan();
  }

  /// True when a scan result looks like the ROX01 based on advertised name.
  bool looksLikeRox(ScanResult r) {
    final name = r.advertisementData.advName.isNotEmpty
        ? r.advertisementData.advName
        : r.device.platformName;
    if (name.isEmpty) return false;
    return RoxBle.nameHints.any(
      (hint) => name.toLowerCase().contains(hint.toLowerCase()),
    );
  }

  // ---- Connection ----
  BluetoothDevice? _connected;
  BluetoothDevice? get connectedDevice => _connected;

  List<BluetoothService> _services = [];
  List<BluetoothService> get services => _services;

  BluetoothConnectionState _connectionState =
      BluetoothConnectionState.disconnected;
  BluetoothConnectionState get connectionState => _connectionState;
  bool get isConnected => _connectionState == BluetoothConnectionState.connected;

  StreamSubscription<BluetoothConnectionState>? _connStateSub;

  Future<void> connect(BluetoothDevice device) async {
    await stopScan();
    _connected = device;
    _services = [];
    notifyListeners();

    await _connStateSub?.cancel();
    _connStateSub = device.connectionState.listen((state) async {
      _connectionState = state;
      if (state == BluetoothConnectionState.connected) {
        await _afterConnect(device);
      } else if (state == BluetoothConnectionState.disconnected) {
        _services = [];
      }
      notifyListeners();
    });

    await device.connect(timeout: const Duration(seconds: 15));
  }

  Future<void> _afterConnect(BluetoothDevice device) async {
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await device.requestMtu(RoxBle.preferredMtu);
      }
      _services = await device.discoverServices();
    } catch (e) {
      debugPrint('Service discovery failed: $e');
    }
    notifyListeners();
  }

  Future<void> disconnect() async {
    final d = _connected;
    if (d != null) {
      await d.disconnect();
    }
    _connected = null;
    _services = [];
    _connectionState = BluetoothConnectionState.disconnected;
    notifyListeners();
  }

  // ---- Characteristic I/O ----
  Future<List<int>> readCharacteristic(BluetoothCharacteristic c) async {
    return c.read();
  }

  Future<void> writeCharacteristic(
    BluetoothCharacteristic c,
    List<int> value, {
    bool withoutResponse = false,
  }) async {
    final canNoResponse = c.properties.writeWithoutResponse;
    await c.write(
      value,
      withoutResponse: withoutResponse && canNoResponse,
    );
  }

  Future<StreamSubscription<List<int>>> subscribe(
    BluetoothCharacteristic c,
    void Function(List<int>) onData,
  ) async {
    await c.setNotifyValue(true);
    return c.lastValueStream.listen(onData);
  }

  @override
  void dispose() {
    _adapterSub?.cancel();
    _scanSub?.cancel();
    _isScanningSub?.cancel();
    _connStateSub?.cancel();
    super.dispose();
  }
}

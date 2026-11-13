import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:provider/provider.dart';

import '../../core/ble/ble_service.dart';
import '../../core/permissions/permission_helper.dart';
import '../inspect/inspect_screen.dart';

/// First screen: scan for nearby BLE devices and highlight likely ROX01 cars.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  String? _error;

  Future<void> _scan() async {
    setState(() => _error = null);
    final ble = context.read<BleService>();

    final granted = await PermissionHelper.ensureBlePermissions();
    if (!granted) {
      setState(() => _error = 'Bluetooth/location permission denied.');
      return;
    }
    if (!ble.isBluetoothOn) {
      setState(() => _error = 'Bluetooth is off. Turn it on and retry.');
      return;
    }
    try {
      await ble.startScan();
    } catch (e) {
      setState(() => _error = 'Scan failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ble = context.watch<BleService>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Rox Control — Scan'),
        actions: [
          if (ble.isScanning)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _scan,
            ),
        ],
      ),
      body: Column(
        children: [
          if (_error != null)
            Container(
              width: double.infinity,
              color: Colors.red.shade100,
              padding: const EdgeInsets.all(12),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          Expanded(
            child: ble.scanResults.isEmpty
                ? Center(
                    child: Text(
                      ble.isScanning
                          ? 'Scanning…'
                          : 'Tap Scan to search for the ROX01.',
                    ),
                  )
                : ListView.builder(
                    itemCount: ble.scanResults.length,
                    itemBuilder: (context, i) {
                      final r = ble.scanResults[i];
                      return _DeviceTile(
                        result: r,
                        highlight: ble.looksLikeRox(r),
                        onTap: () => _connectAndInspect(r.device),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: ble.isScanning ? () => ble.stopScan() : _scan,
        icon: Icon(ble.isScanning ? Icons.stop : Icons.bluetooth_searching),
        label: Text(ble.isScanning ? 'Stop' : 'Scan'),
      ),
    );
  }

  Future<void> _connectAndInspect(BluetoothDevice device) async {
    final ble = context.read<BleService>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await ble.connect(device);
      navigator.push(
        MaterialPageRoute(builder: (_) => const InspectScreen()),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Connect failed: $e')));
    }
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.result,
    required this.highlight,
    required this.onTap,
  });

  final ScanResult result;
  final bool highlight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = result.advertisementData.advName.isNotEmpty
        ? result.advertisementData.advName
        : (result.device.platformName.isNotEmpty
            ? result.device.platformName
            : '(unknown)');
    return ListTile(
      leading: Icon(
        highlight ? Icons.directions_car : Icons.bluetooth,
        color: highlight ? Theme.of(context).colorScheme.primary : null,
      ),
      title: Text(
        name,
        style: TextStyle(
          fontWeight: highlight ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      subtitle: Text('${result.device.remoteId}  •  ${result.rssi} dBm'),
      trailing: highlight ? const Chip(label: Text('ROX?')) : null,
      onTap: onTap,
    );
  }
}

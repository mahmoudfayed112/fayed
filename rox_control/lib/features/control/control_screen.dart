import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:provider/provider.dart';

import '../../core/ble/ble_constants.dart';
import '../../core/ble/ble_service.dart';
import 'rox_protocol.dart';

/// High-level car controls, mirroring what the official app offers.
///
/// Each button encodes a [RoxCommand] via [RoxProtocol] and writes it to the
/// car's write characteristic. Until the real service/characteristic UUIDs and
/// command bytes are known, this screen lets you pick the target characteristic
/// manually, and warns that commands are unconfirmed. Once [RoxBle] constants
/// are filled in, the target is selected automatically.
class ControlScreen extends StatefulWidget {
  const ControlScreen({super.key});

  @override
  State<ControlScreen> createState() => _ControlScreenState();
}

class _ControlScreenState extends State<ControlScreen> {
  BluetoothCharacteristic? _target;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoSelectTarget());
  }

  void _autoSelectTarget() {
    final ble = context.read<BleService>();
    final wantService = RoxBle.serviceUuid?.toLowerCase();
    final wantWrite = RoxBle.writeCharacteristicUuid?.toLowerCase();

    for (final s in ble.services) {
      if (wantService != null && s.uuid.str128.toLowerCase() != wantService) {
        continue;
      }
      for (final c in s.characteristics) {
        final isWritable =
            c.properties.write || c.properties.writeWithoutResponse;
        if (!isWritable) continue;
        if (wantWrite == null || c.uuid.str128.toLowerCase() == wantWrite) {
          setState(() => _target = c);
          return;
        }
      }
    }
  }

  List<BluetoothCharacteristic> _writableChars(BleService ble) {
    return [
      for (final s in ble.services)
        for (final c in s.characteristics)
          if (c.properties.write || c.properties.writeWithoutResponse) c,
    ];
  }

  Future<void> _send(RoxCommand cmd) async {
    final ble = context.read<BleService>();
    final messenger = ScaffoldMessenger.of(context);
    final target = _target;
    if (target == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Select a target characteristic first.')),
      );
      return;
    }
    try {
      await ble.writeCharacteristic(target, cmd.bytes,
          withoutResponse: target.properties.writeWithoutResponse);
      messenger.showSnackBar(
        SnackBar(content: Text('Sent ${cmd.label}: ${cmd.hex}')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Write failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ble = context.watch<BleService>();
    final writable = _writableChars(ble);

    return Scaffold(
      appBar: AppBar(title: const Text('ROX01 Controls')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: Colors.amber.shade100,
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Commands are UNCONFIRMED placeholders. Use the Inspect '
                'screen to discover the real command bytes, then update '
                'rox_protocol.dart. Sending unknown bytes may do nothing — '
                'or unexpected things.',
              ),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<BluetoothCharacteristic>(
            value: _target,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Target write characteristic',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final c in writable)
                DropdownMenuItem(
                  value: c,
                  child: Text(c.uuid.str,
                      style: const TextStyle(fontSize: 12)),
                ),
            ],
            onChanged: (c) => setState(() => _target = c),
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _ControlButton(
                  icon: Icons.lock, label: 'Lock', onTap: () => _send(RoxProtocol.lock())),
              _ControlButton(
                  icon: Icons.lock_open, label: 'Unlock', onTap: () => _send(RoxProtocol.unlock())),
              _ControlButton(
                  icon: Icons.lightbulb, label: 'Lights on', onTap: () => _send(RoxProtocol.lightsOn())),
              _ControlButton(
                  icon: Icons.lightbulb_outline, label: 'Lights off', onTap: () => _send(RoxProtocol.lightsOff())),
              _ControlButton(
                  icon: Icons.campaign, label: 'Horn', onTap: () => _send(RoxProtocol.horn())),
            ],
          ),
          const SizedBox(height: 24),
          Text('Drive', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          _DrivePad(onDrive: (t, s) => _send(RoxProtocol.drive(t, s))),
        ],
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      child: ElevatedButton.icon(
        onPressed: onTap,
        icon: Icon(icon),
        label: Text(label),
        style: ElevatedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 18),
        ),
      ),
    );
  }
}

/// Simple directional pad that emits throttle/steering drive commands.
class _DrivePad extends StatelessWidget {
  const _DrivePad({required this.onDrive});
  final void Function(int throttle, int steering) onDrive;

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, int t, int s) => Padding(
          padding: const EdgeInsets.all(4),
          child: GestureDetector(
            onTapDown: (_) => onDrive(t, s),
            onTapUp: (_) => onDrive(0, 0),
            onTapCancel: () => onDrive(0, 0),
            child: CircleAvatar(
              radius: 28,
              child: Icon(icon),
            ),
          ),
        );

    return Column(
      children: [
        btn(Icons.arrow_upward, 100, 0),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            btn(Icons.arrow_back, 0, -100),
            btn(Icons.stop, 0, 0),
            btn(Icons.arrow_forward, 0, 100),
          ],
        ),
        btn(Icons.arrow_downward, -100, 0),
      ],
    );
  }
}

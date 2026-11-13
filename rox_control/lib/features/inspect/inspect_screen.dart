import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:provider/provider.dart';

import '../../core/ble/ble_service.dart';
import '../control/control_screen.dart';

/// Lists the connected device's services and characteristics, and lets you
/// read / write / subscribe to each one. This is the workbench for reverse
/// engineering the ROX01 protocol: watch notifications while you operate the
/// official app, or try writes and observe what the car does.
class InspectScreen extends StatefulWidget {
  const InspectScreen({super.key});

  @override
  State<InspectScreen> createState() => _InspectScreenState();
}

class _InspectScreenState extends State<InspectScreen> {
  final Map<String, String> _lastValue = {};
  final Map<String, StreamSubscription<List<int>>> _subs = {};
  final List<String> _log = [];

  void _append(String line) {
    final ts = DateTime.now().toIso8601String().substring(11, 23);
    setState(() => _log.insert(0, '[$ts] $line'));
  }

  String _fmt(List<int> data) {
    final hex = data.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');
    String ascii;
    try {
      ascii = utf8.decode(data, allowMalformed: true).replaceAll('\n', '.');
    } catch (_) {
      ascii = '';
    }
    return '$hex   "$ascii"';
  }

  @override
  void dispose() {
    for (final s in _subs.values) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ble = context.watch<BleService>();
    final device = ble.connectedDevice;

    return Scaffold(
      appBar: AppBar(
        title: Text(device?.platformName.isNotEmpty == true
            ? device!.platformName
            : 'Inspect'),
        actions: [
          IconButton(
            tooltip: 'Open controls',
            icon: const Icon(Icons.gamepad),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ControlScreen()),
            ),
          ),
          IconButton(
            tooltip: 'Disconnect',
            icon: const Icon(Icons.link_off),
            onPressed: () async {
              await ble.disconnect();
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          _StatusBar(ble: ble),
          Expanded(
            child: ble.services.isEmpty
                ? const Center(child: Text('Discovering services…'))
                : ListView(
                    children: [
                      for (final s in ble.services)
                        _ServiceCard(
                          service: s,
                          lastValue: _lastValue,
                          onRead: _read,
                          onWrite: _write,
                          onToggleNotify: _toggleNotify,
                          isSubscribed: (c) =>
                              _subs.containsKey(c.uuid.str128),
                        ),
                    ],
                  ),
          ),
          _LogPanel(log: _log, onClear: () => setState(_log.clear)),
        ],
      ),
    );
  }

  Future<void> _read(BluetoothCharacteristic c) async {
    try {
      final v = await c.read();
      setState(() => _lastValue[c.uuid.str128] = _fmt(v));
      _append('READ  ${c.uuid.str}  ${_fmt(v)}');
    } catch (e) {
      _append('READ  ${c.uuid.str}  ERROR $e');
    }
  }

  Future<void> _toggleNotify(BluetoothCharacteristic c) async {
    final key = c.uuid.str128;
    if (_subs.containsKey(key)) {
      await _subs.remove(key)!.cancel();
      await c.setNotifyValue(false);
      _append('NOTIFY off  ${c.uuid.str}');
      setState(() {});
      return;
    }
    try {
      await c.setNotifyValue(true);
      _subs[key] = c.lastValueStream.listen((v) {
        setState(() => _lastValue[key] = _fmt(v));
        _append('NOTIFY ${c.uuid.str}  ${_fmt(v)}');
      });
      _append('NOTIFY on   ${c.uuid.str}');
      setState(() {});
    } catch (e) {
      _append('NOTIFY ${c.uuid.str}  ERROR $e');
    }
  }

  Future<void> _write(BluetoothCharacteristic c) async {
    final controller = TextEditingController();
    final bytes = await showDialog<List<int>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Write bytes (hex)'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'e.g. a5 01 01  or  A50101',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              final parsed = _parseHex(controller.text);
              Navigator.pop(ctx, parsed);
            },
            child: const Text('Send'),
          ),
        ],
      ),
    );
    if (bytes == null) return;
    if (bytes.isEmpty) {
      _append('WRITE skipped: could not parse hex');
      return;
    }
    try {
      final noResp = c.properties.writeWithoutResponse &&
          !c.properties.write;
      await c.write(bytes, withoutResponse: noResp);
      _append('WRITE ${c.uuid.str}  ${_fmt(bytes)}');
    } catch (e) {
      _append('WRITE ${c.uuid.str}  ERROR $e');
    }
  }

  List<int> _parseHex(String input) {
    final cleaned = input.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
    if (cleaned.isEmpty || cleaned.length.isOdd) return const [];
    final out = <int>[];
    for (var i = 0; i < cleaned.length; i += 2) {
      out.add(int.parse(cleaned.substring(i, i + 2), radix: 16));
    }
    return out;
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.ble});
  final BleService ble;

  @override
  Widget build(BuildContext context) {
    final connected = ble.isConnected;
    return Container(
      width: double.infinity,
      color: connected ? Colors.green.shade100 : Colors.orange.shade100,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Text(
        connected
            ? 'Connected • ${ble.services.length} services'
            : 'State: ${ble.connectionState.name}',
      ),
    );
  }
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({
    required this.service,
    required this.lastValue,
    required this.onRead,
    required this.onWrite,
    required this.onToggleNotify,
    required this.isSubscribed,
  });

  final BluetoothService service;
  final Map<String, String> lastValue;
  final void Function(BluetoothCharacteristic) onRead;
  final void Function(BluetoothCharacteristic) onWrite;
  final void Function(BluetoothCharacteristic) onToggleNotify;
  final bool Function(BluetoothCharacteristic) isSubscribed;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: ExpansionTile(
        title: Text('Service ${service.uuid.str}',
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
        subtitle: Text('${service.characteristics.length} characteristics'),
        initiallyExpanded: true,
        children: [
          for (final c in service.characteristics)
            _CharTile(
              c: c,
              value: lastValue[c.uuid.str128],
              subscribed: isSubscribed(c),
              onRead: () => onRead(c),
              onWrite: () => onWrite(c),
              onToggleNotify: () => onToggleNotify(c),
            ),
        ],
      ),
    );
  }
}

class _CharTile extends StatelessWidget {
  const _CharTile({
    required this.c,
    required this.value,
    required this.subscribed,
    required this.onRead,
    required this.onWrite,
    required this.onToggleNotify,
  });

  final BluetoothCharacteristic c;
  final String? value;
  final bool subscribed;
  final VoidCallback onRead;
  final VoidCallback onWrite;
  final VoidCallback onToggleNotify;

  @override
  Widget build(BuildContext context) {
    final p = c.properties;
    final props = <String>[
      if (p.read) 'R',
      if (p.write) 'W',
      if (p.writeWithoutResponse) 'Wnr',
      if (p.notify) 'N',
      if (p.indicate) 'I',
    ].join(' ');

    return ListTile(
      dense: true,
      title: Text(c.uuid.str,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('props: $props'),
          if (value != null)
            SelectableText(value!,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (p.read)
            IconButton(
              tooltip: 'Read',
              icon: const Icon(Icons.download, size: 20),
              onPressed: onRead,
            ),
          if (p.write || p.writeWithoutResponse)
            IconButton(
              tooltip: 'Write',
              icon: const Icon(Icons.upload, size: 20),
              onPressed: onWrite,
            ),
          if (p.notify || p.indicate)
            IconButton(
              tooltip: subscribed ? 'Unsubscribe' : 'Subscribe',
              icon: Icon(
                subscribed ? Icons.notifications_active : Icons.notifications_none,
                size: 20,
              ),
              onPressed: onToggleNotify,
            ),
          IconButton(
            tooltip: 'Copy UUID',
            icon: const Icon(Icons.copy, size: 18),
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: c.uuid.str128)),
          ),
        ],
      ),
    );
  }
}

class _LogPanel extends StatelessWidget {
  const _LogPanel({required this.log, required this.onClear});
  final List<String> log;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 160,
      decoration: BoxDecoration(
        color: Colors.black,
        border: Border(top: BorderSide(color: Colors.grey.shade700)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('LOG',
                    style: TextStyle(color: Colors.greenAccent, fontSize: 12)),
              ),
              const Spacer(),
              TextButton(onPressed: onClear, child: const Text('Clear')),
            ],
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              itemCount: log.length,
              itemBuilder: (_, i) => Text(
                log[i],
                style: const TextStyle(
                  color: Colors.greenAccent,
                  fontFamily: 'monospace',
                  fontSize: 11,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

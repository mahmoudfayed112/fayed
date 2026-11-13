import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/ble/ble_service.dart';
import 'features/scan/scan_screen.dart';

class RoxControlApp extends StatelessWidget {
  const RoxControlApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<BleService>(
      create: (_) => BleService(),
      child: MaterialApp(
        title: 'Rox Control',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
          useMaterial3: true,
        ),
        home: const ScanScreen(),
      ),
    );
  }
}

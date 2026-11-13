import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Quieter logs by default; raise to verbose while debugging the protocol.
  FlutterBluePlus.setLogLevel(LogLevel.warning, color: true);

  runApp(const RoxControlApp());
}

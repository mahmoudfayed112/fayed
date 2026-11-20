// Basic smoke test for Rox Control.
//
// Verifies the app builds and shows the scan screen's Scan action.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rox_control/app.dart';

void main() {
  testWidgets('App launches and shows the Scan action', (tester) async {
    await tester.pumpWidget(const RoxControlApp());
    await tester.pump();

    // The scan screen exposes a "Scan" labelled control.
    expect(find.text('Scan'), findsWidgets);
  });
}

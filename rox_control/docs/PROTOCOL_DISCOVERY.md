# Discovering the ROX01 BLE protocol

The app's control buttons stay placeholders until we know three things:

| Need | Goes into |
|---|---|
| Service UUID + **write** characteristic UUID | `lib/core/ble/ble_constants.dart` |
| **Notify** characteristic UUID | `lib/core/ble/ble_constants.dart` |
| Command byte layout (what "unlock", "lights" … send) | `lib/features/control/rox_protocol.dart` |

There are two independent ways to get them. Doing **both** cross-checks the result.

---

## Path 1 — Capture the official app (gives exact live commands)

This records the real bytes the official app sends to the car.

1. On the phone: **Settings → Developer options → Enable Bluetooth HCI snoop log → ON**, then toggle Bluetooth off and on.
2. Open the **official** Rox app, connect to the car, and operate it — press **each** control once (unlock, lock, lights, horn, a bit of driving). Do them deliberately and remember the order; that's how you'll label the bytes.
3. On your PC with the phone on adb, from this folder:
   ```bash
   bash tools/capture_protocol.sh
   ```
   It installs the test app, pulls the official APK, and extracts `btsnoop_hci.log`.
4. Decode it (no dependencies needed):
   ```bash
   python3 tools/parse_btsnoop.py rox_capture_*/btsnoop_hci.log --writes-only
   ```
   The **SUMMARY** lists each unique `WRITE_CMD` / `WRITE_REQ` with its handle and
   payload. Match them to the buttons you pressed — that's the command set.

Upload `btsnoop_hci.log` (and `official-app.apk`) to the Claude session and the
mapping + code changes get done there.

---

## Path 2 — Static analysis of the official APK (gives UUIDs + structure)

1. `tools/capture_protocol.sh` already pulled `official-app.apk`. (Or pull manually:
   `adb shell pm path com.roxmotor.stonefo` then `adb pull <path> official-app.apk`.)
2. Upload it to the Claude session. There it gets decompiled to find the
   hard-coded service/characteristic UUIDs and any command/opcode constants —
   often faster and more complete than reading a capture, and it reveals the
   checksum/framing logic directly.

---

## Path 3 — Explore on-device with the test app (no PC capture)

1. Install the app, connect to the ROX01, open **Inspect**.
2. **Subscribe** to every notify characteristic and watch the log while the car
   changes state.
3. The service/characteristic list shows UUIDs directly — copy them into
   `ble_constants.dart`. This finds the *where*; Path 1/2 find the *what*.

---

## Wiring it in

Once the write characteristic UUID and a few command payloads are known:

```dart
// ble_constants.dart
static const String serviceUuid = '0000ffe0-0000-1000-8000-00805f9b34fb';       // example
static const String writeCharacteristicUuid = '0000ffe1-0000-1000-8000-00805f9b34fb';
static const String notifyCharacteristicUuid = '0000ffe1-0000-1000-8000-00805f9b34fb';
```

```dart
// rox_protocol.dart — replace _frame() with the real layout and set confirmed: true
static RoxCommand unlock() => RoxCommand('Unlock',
    Uint8List.fromList([0xA5, 0x01, 0x00, 0xA4]), confirmed: true);  // example
```

The Controls screen then auto-targets the right characteristic and the buttons
drive the car.

> Safety: test with the car's wheels off the ground and people clear until each
> command is confirmed.

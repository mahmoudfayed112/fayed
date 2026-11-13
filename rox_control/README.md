# Rox Control

A Flutter app to control the **ROX01** car over Bluetooth Low Energy (BLE),
built to work like the official companion app — starting with the groundwork:
**scan → connect → inspect**, so the device's BLE protocol can be discovered,
plus a control layer ready to drive it once the commands are known.

## Status

The ROX01's BLE protocol (service/characteristic UUIDs and command bytes) is
**not yet known**. This first version is a discovery workbench:

- **Scan** — finds nearby BLE devices and highlights likely ROX01 units by
  advertised name.
- **Inspect** — lists every service and characteristic, and lets you
  **read**, **write (hex)**, and **subscribe to notifications** on each one,
  with a live log. This is how you learn the protocol.
- **Controls** — high-level buttons (lock, lights, horn, drive pad). The
  command bytes are **placeholders** until you discover the real ones.

## Project layout

```
lib/
  main.dart                     app entry
  app.dart                      MaterialApp + BleService provider
  core/
    ble/ble_service.dart        scan / connect / discover / read-write-notify
    ble/ble_constants.dart      ROX01 UUIDs & name hints (fill in as discovered)
    permissions/permission_helper.dart
  features/
    scan/scan_screen.dart       device list
    inspect/inspect_screen.dart service/characteristic workbench + log
    control/control_screen.dart high-level controls
    control/rox_protocol.dart   command byte encoding (ONE place to update)
```

## Build & run

Flutter is **not** set up in this cloud environment, so build on your own
machine:

1. Install Flutter: https://docs.flutter.dev/get-started/install
2. From the `rox_control/` directory, generate the platform folders (this adds
   the Gradle/Xcode projects without overwriting the files already here):
   ```bash
   flutter create .
   ```
   > After this, re-apply the two platform tweaks below — `flutter create` may
   > regenerate `AndroidManifest.xml` and `Info.plist`.
3. Get packages and run on a **real device** (BLE does not work on simulators):
   ```bash
   flutter pub get
   flutter run
   ```

### Platform permissions (must be present)

- **Android** — `android/app/src/main/AndroidManifest.xml` already in this repo
  declares `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`, and the legacy
  location/Bluetooth permissions for Android 11 and below. If `flutter create`
  overwrote it, merge those `<uses-permission>` lines back in. Also set
  `minSdkVersion` to at least 21 in `android/app/build.gradle`.
- **iOS** — add the keys from `ios/Runner/Info.plist.additions.xml` into
  `ios/Runner/Info.plist` (the `NSBluetooth…UsageDescription` strings).

## Discovering the ROX01 protocol

The goal is to find three things: the **service UUID**, the **write
characteristic** (where commands go), and the **notify characteristic** (where
the car reports state). Two complementary approaches:

**A. Observe the official app (most reliable).** On Android, enable
*Developer options → Enable Bluetooth HCI snoop log*, drive the car with the
official app, then pull `btsnoop_hci.log` and open it in Wireshark. Filter for
`btatt` (ATT writes/notifications). The handles being written, and the bytes,
are the commands you need. Match the handles to UUIDs using the service list
this app's Inspect screen shows.

**B. Probe directly with this app.** Connect, open Inspect, and:
- **Subscribe** to every notify characteristic, then operate the car another
  way (if possible) and watch what frames arrive.
- Try small **writes** to writable characteristics and observe the car. Go
  slowly and start with values you saw in the snoop log.

As you confirm each piece:

1. Put the real UUIDs in `lib/core/ble/ble_constants.dart`
   (`serviceUuid`, `writeCharacteristicUuid`, `notifyCharacteristicUuid`).
   The Controls screen will then auto-select the right characteristic.
2. Replace the placeholder byte layouts in `lib/features/control/rox_protocol.dart`
   with the real header/opcode/payload/checksum format, and flip each
   command's `confirmed` flag to `true` as you verify it.

Once those two files reflect the real protocol, the Controls screen works like
the official app's remote.

## Safety

This is a vehicle. Commands sent during discovery are unverified — test with
the car safely supported (wheels off the ground) and clear of people until you
trust each command. Only use this with a ROX01 you own or are authorized to
work on.

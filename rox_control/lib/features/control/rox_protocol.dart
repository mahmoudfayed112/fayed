import 'dart:typed_data';

/// Encodes high-level ROX01 commands into the raw bytes written over BLE.
///
/// The actual wire format is UNKNOWN until discovered with the Inspect screen
/// (observe what the official app sends, or probe characteristics). This class
/// centralizes that format so, once you know it, you change encoding in ONE
/// place and every control button works.
///
/// The methods below return [RoxCommand]s whose bytes are currently
/// placeholders. Replace the byte layouts with the real ones as you reverse
/// the protocol. Each command documents what still needs to be confirmed.
class RoxProtocol {
  RoxProtocol._();

  /// Many simple BLE car/toy protocols frame a command as:
  ///   [header][opcode][payload...][checksum]
  /// This helper builds that shape; tune header/checksum once known.
  static Uint8List _frame(int opcode, List<int> payload) {
    const header = 0xA5; // placeholder — confirm real header byte
    final body = <int>[header, opcode, ...payload];
    final checksum = body.fold<int>(0, (acc, b) => acc ^ b); // XOR placeholder
    return Uint8List.fromList(<int>[...body, checksum]);
  }

  // --- Command catalog (opcodes are guesses; confirm against the device) ---

  static RoxCommand lock() =>
      RoxCommand('Lock', _frame(0x01, const [0x01]), confirmed: false);

  static RoxCommand unlock() =>
      RoxCommand('Unlock', _frame(0x01, const [0x00]), confirmed: false);

  static RoxCommand lightsOn() =>
      RoxCommand('Lights on', _frame(0x02, const [0x01]), confirmed: false);

  static RoxCommand lightsOff() =>
      RoxCommand('Lights off', _frame(0x02, const [0x00]), confirmed: false);

  static RoxCommand horn() =>
      RoxCommand('Horn', _frame(0x03, const [0x01]), confirmed: false);

  /// Drive command with signed throttle (-100..100) and steering (-100..100).
  static RoxCommand drive(int throttle, int steering) {
    final t = throttle.clamp(-100, 100) & 0xFF;
    final s = steering.clamp(-100, 100) & 0xFF;
    return RoxCommand('Drive t=$throttle s=$steering',
        _frame(0x10, [t, s]), confirmed: false);
  }

  /// Decodes a telemetry/notification frame from the car into a map.
  /// Returns null until the format is known.
  static Map<String, dynamic>? decodeTelemetry(List<int> data) {
    // TODO: parse once the notify format is understood.
    return null;
  }
}

/// A named command plus the raw bytes to write. [confirmed] tracks whether the
/// byte layout has been verified against the real device yet.
class RoxCommand {
  const RoxCommand(this.label, this.bytes, {this.confirmed = false});

  final String label;
  final Uint8List bytes;
  final bool confirmed;

  String get hex =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');
}

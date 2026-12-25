import 'dart:typed_data';

const fpcKeys = <String, int>{
  'Freq': 0x0c, 'Span': 0x12, 'Ampt': 0x13, 'BW': 0x0d,
  'Sweep': 0x0e, 'Trace': 0x0f, 'Marker': 0x11, 'Mkr>': 0x33,
  'Meas': 0x10, 'Mode': 0x08, 'Setup': 0x07, 'Lines': 0x09,
  'Photo': 0x0b, 'SaveRecall': 0x0a, 'Preset': 0x06,
  'Up': 0x2a, 'Down': 0x2b, 'Left': 0x29, 'Right': 0x2c,
  'Enter': 0x27, 'Esc': 0x26, 'Back': 0x25,
  'Encoder press': 0x28, 'Encoder CW': 0x2f, 'Encoder CCW': 0x2e,
  '0': 0x1e, '1': 0x15, '2': 0x16, '3': 0x17, '4': 0x18,
  '5': 0x19, '6': 0x1a, '7': 0x1b, '8': 0x1c, '9': 0x1d,
  '.': 0x20, '-': 0x1f, 'GHz': 0x21, 'MHz': 0x22,
  'kHz': 0x23, 'Hz': 0x24,
};
const softKeys = [0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x31, 0x32];

/// Softkey strip of the FPC1500's observed 1366×768 framebuffer.
int? softKeyAtNormalized(double x, double y) {
  if (x >= 1184 / 1366 && x <= 1 && y >= 0 && y < 1) {
    return softKeys[(y * 8).floor()];
  }
  return null;
}

Uint8List keyMessage(int code) {
  if (code < 0 || code > 0xffff) throw RangeError.value(code);
  return (ByteData(4)..setUint16(0, 0x8000, Endian.little)
    ..setUint16(2, code, Endian.little)).buffer.asUint8List();
}

/// Experimental normalisation: captures suggest 0..1000, not independently verified.
Uint8List touchMessage(double x, double y) =>
    (ByteData(6)..setUint16(0, 4, Endian.little)
      ..setUint16(2, (1000 * x).round().clamp(0, 1000).toInt(), Endian.little)
      ..setUint16(4, (1000 * y).round().clamp(0, 1000).toInt(), Endian.little))
        .buffer.asUint8List();

import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpc_remote/protocol/framebuffer.dart';
import 'package:fpc_remote/protocol/keys.dart';

Uint8List words(List<int> data) {
  final result = ByteData(data.length * 4);
  for (var i = 0; i < data.length; i++) result.setUint32(i * 4, data[i], Endian.little);
  return result.buffer.asUint8List();
}

Uint8List header() {
  final b = Uint8List(304);
  final d = ByteData.sublistView(b);
  d.setUint32(0, 304, Endian.little);
  b.setRange(4, 8, '0mmj'.codeUnits);
  d.setUint32(8, 4, Endian.little); d.setUint32(12, 2, Endian.little);
  d.setUint32(16, 32, Endian.little);
  return b;
}

void main() {
  test('key and touch messages match captured little-endian fields', () {
    expect(keyMessage(fpcKeys['Freq']!), [0, 128, 12, 0]);
    expect(keyMessage(fpcKeys['Encoder CW']!), [0, 128, 47, 0]);
    expect(touchMessage(.102, .249), [4, 0, 102, 0, 249, 0]);
    expect({...fpcKeys.values, ...softKeys}.length, 49);
  });

  test('full + delta + empty update across every split size', () {
    final wire = Uint8List.fromList([
      ...header(),
      ...words([0, 4, 0, 0, 4, 2, 4, 0xff112233, 4, 0xff445566]),
      ...words([3, 1, 1, 2, 2, 0xffaabbcc, 0xffff]),
      ...words([3, 0xffff]),
    ]);
    for (final chunkSize in [1, 2, 3, 5, 7, 16, 127, wire.length]) {
      final frames = <FpcFrame>[];
      final updates = <bool>[];
      final p = FpcFramebuffer(onFrame: frames.add, onUpdate: updates.add);
      for (var i = 0; i < wire.length; i += chunkSize) {
        p.feed(Uint8List.sublistView(wire, i, (i + chunkSize).clamp(0, wire.length).toInt()));
      }
      expect(frames.length, 2);
      expect(updates, [true, true, false]);
      expect(frames[0].pixels, words([0xff112233,0xff112233,0xff112233,0xff112233,0xff445566,0xff445566,0xff445566,0xff445566]));
      expect(frames[1].pixels, words([0xff112233,0xff112233,0xff112233,0xff112233,0xff445566,0xffaabbcc,0xffaabbcc,0xff445566]));
    }
  });

  test('invalid run and unknown message fail instead of corrupting frame', () {
    final p = FpcFramebuffer(onFrame: (_) {});
    p.feed(header());
    expect(() => p.feed(words([0, 2, 0, 0, 4, 2, 9, 0xff112233])), throwsFormatException);
    final q = FpcFramebuffer(onFrame: (_) {});
    q.feed(header());
    expect(() => q.feed(words([99])), throwsFormatException);
  });
}

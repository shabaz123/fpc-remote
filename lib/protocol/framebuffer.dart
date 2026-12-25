import 'dart:typed_data';

/// A complete, immutable-for-the-consumer BGRA snapshot of the remote screen.
class FpcFrame {
  final int width, height;
  final Uint8List pixels;
  FpcFrame(this.width, this.height, this.pixels);
}

/// Incremental parser for the display stream. TCP packet boundaries are ignored.
/// All length fields are in little endian; RLE lengths are counts of 32-bit words.
class FpcFramebuffer {
  final void Function(FpcFrame) onFrame;
  final void Function(int width, int height)? onHeader;
  final void Function(bool changed)? onUpdate;
  FpcFramebuffer({required this.onFrame, this.onHeader, this.onUpdate});

  Uint8List _buffer = Uint8List(65536);
  int _start = 0, _end = 0;
  int width = 0, height = 0;
  Uint32List? _pixels;
  bool _hasFull = false;
  bool _changed = false;
  // 0 connection header, 1 message type, 2 full header,
  // 3 full payload, 4 delta row header, 5 delta row payload.
  int _state = 0, _headerLength = 0, _words = 0, _x = 0, _y = 0;
  int get _available => _end - _start;
  int _u32(int offset) => ByteData.sublistView(_buffer).getUint32(_start + offset, Endian.little);
  void _consume(int count) => _start += count;

  void feed(Uint8List data) {
    if (_end + data.length > _buffer.length) {
      final needed = _available + data.length;
      if (needed > 128 * 1024 * 1024) throw const FormatException('Excessive stream buffer');
      if (needed > _buffer.length) {
        var size = _buffer.length;
        while (size < needed) { size *= 2; }
        final next = Uint8List(size);
        next.setRange(0, _available, _buffer, _start);
        _buffer = next;
      } else {
        _buffer.setRange(0, _available, _buffer, _start);
      }
      _end = _available;
      _start = 0;
    }
    _buffer.setRange(_end, _end + data.length, data);
    _end += data.length;

    while (true) {
      switch (_state) {
        case 0:
          if (_available < 4) return;
          _headerLength = _u32(0);
          if (_headerLength < 24 || _headerLength > 4096) throw const FormatException('Invalid display header length');
          if (_available < _headerLength) return;
          if (String.fromCharCodes(_buffer.sublist(_start + 4, _start + 8)) != '0mmj') {
            throw const FormatException('Unrecognised display protocol');
          }
          width = _u32(8); height = _u32(12);
          if (width < 1 || height < 1 || width * height > 4096 * 2160 || _u32(16) != 32) {
            throw const FormatException('Unsupported framebuffer dimensions/format');
          }
          if (Endian.host != Endian.little) throw const FormatException('Little-endian host required');
          _pixels = Uint32List(width * height);
          _consume(_headerLength);
          _state = 1;
          onHeader?.call(width, height);
          break;
        case 1:
          if (_available < 4) return;
          final type = _u32(0); _consume(4);
          _changed = false;
          if (type == 0) {
            _state = 2;
          } else if (type == 3 && _hasFull) {
            _state = 4;
          } else {
            throw FormatException('Unsupported display message type: $type');
          }
          break;
        case 2:
          if (_available < 20) return;
          _words = _u32(0);
          if (_u32(4) != 0 || _u32(8) != 0 || _u32(12) != width || _u32(16) != height) {
            throw const FormatException('Unsupported full-frame rectangle');
          }
          _validateWords(width * height);
          _consume(20); _state = 3;
          break;
        case 3:
          if (_available < _words * 4) return;
          final end = _decodeRuns(0, width * height);
          if (end != width * height) throw const FormatException('Incomplete full frame');
          _hasFull = true; _changed = true; _complete();
          break;
        case 4:
          if (_available < 4) return;
          _y = _u32(0);
          if (_y == 0xffff) {
            _consume(4); _complete(); break;
          }
          if (_available < 12) return;
          _x = _u32(4); _words = _u32(8);
          if (_y >= height || _x >= width) throw const FormatException('Invalid patch coordinates');
          _validateWords(width - _x);
          _consume(12); _state = 5;
          break;
        case 5:
          if (_available < _words * 4) return;
          _decodeRuns(_y * width + _x, (_y + 1) * width);
          _changed = true; _state = 4;
          break;
      }
    }
  }

  void _validateWords(int maxPixels) {
    if (_words <= 0 || _words.isOdd || _words > maxPixels * 2) {
      throw const FormatException('Invalid RLE word count');
    }
  }

  int _decodeRuns(int pos, int limit) {
    // A single ByteData view and typed fill per run; no per-pixel allocation.
    final b = ByteData.sublistView(_buffer, _start, _start + _words * 4);
    for (var i = 0; i < _words * 4; i += 8) {
      final n = b.getUint32(i, Endian.little);
      if (n == 0 || n > limit - pos) throw const FormatException('Invalid RLE run');
      _pixels!.fillRange(pos, pos + n, b.getUint32(i + 4, Endian.little));
      pos += n;
    }
    _consume(_words * 4);
    return pos;
  }

  void _complete() {
    _state = 1;
    onUpdate?.call(_changed);
    if (_changed) {
      onFrame(FpcFrame(width, height, Uint8List.fromList(_pixels!.buffer.asUint8List())));
    }
  }
}

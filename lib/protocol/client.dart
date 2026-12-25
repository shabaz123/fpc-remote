import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'framebuffer.dart';
import 'keys.dart';

const _timeout = Duration(seconds: 5);

/// One line-oriented command connection; no binary SCPI responses supported here.
class ScpiConnection {
  final Socket _socket;
  final StreamIterator<String> _lines;
  bool _closed = false;
  ScpiConnection._(this._socket, this._lines);
  static Future<ScpiConnection> open(String host) async {
    final socket = await Socket.connect(host, 5555, timeout: _timeout);
    socket.setOption(SocketOption.tcpNoDelay, true);
    final lines = StreamIterator<String>(socket.cast<List<int>>()
        .transform(latin1.decoder).transform(const LineSplitter()));
    return ScpiConnection._(socket, lines);
  }
  Future<void> write(String command) async {
    if (command.contains('\n') || command.contains('\r')) throw ArgumentError('Use one SCPI command line');
    _socket.add(latin1.encode('$command\n'));
    await _socket.flush().timeout(_timeout);
  }
  Future<String> query(String command) async {
    await write(command);
    if (!await _lines.moveNext().timeout(_timeout)) throw const SocketException('SCPI socket closed');
    return _lines.current;
  }
  void close() {
    if (_closed) return;
    _closed = true;
    _socket.destroy();
    unawaited(_lines.cancel());
  }
}

/// One remote display session. Create a new instance on reconnection.
class FpcClient {
  final String host;
  final void Function(FpcFrame) onFrame;
  final void Function(String) onIdentity;
  final void Function(String) onDisconnected;
  final void Function(bool changed)? onUpdate;
  final void Function(int bytes)? onBytes;
  Socket? _display;
  ScpiConnection? _setup;
  StreamSubscription<Uint8List>? _subscription;
  bool _closed = false;

  FpcClient(this.host, {required this.onFrame, required this.onIdentity,
    required this.onDisconnected, this.onUpdate, this.onBytes});

  Future<void> connect() async {
    if (_closed) throw StateError('Session closed');
    try {
      final scpi = await ScpiConnection.open(host);
      if (_closed) { scpi.close(); return; }
      _setup = scpi;
      final id = await scpi.query('*IDN?');
      if (_closed) return;
      onIdentity(id);
      await scpi.write('SYSTem:REMote:DISPlay 6666');
      final error = await scpi.query('SYST:ERR:CODE?');
      if (error.trim() != '0') throw StateError('Remote display activation error: $error');
      // Firmware may acknowledge activation before its display listener is
      // fully ready. Allow a short settling interval before opening the stream.
      await Future<void>.delayed(const Duration(milliseconds: 180));
      if (_closed) return;
      final socket = await Socket.connect(host, 6666, timeout: _timeout);
      if (_closed) { socket.destroy(); return; }
      _display = socket;
      socket.setOption(SocketOption.tcpNoDelay, true);
      // Keep the activation socket alive until the valid identification header
      // arrives. This matches the observed MobileView order: TCP connect,
      // display header, then close the setup channel.
      final parser = FpcFramebuffer(onFrame: onFrame, onHeader: (_, __) {
        _setup?.close(); _setup = null;
      }, onUpdate: onUpdate);
      _subscription = socket.listen((bytes) {
        if (_closed) return;
        try { onBytes?.call(bytes.length); parser.feed(bytes); }
        catch (e) { _lost('Display protocol: $e'); }
      }, onError: (Object e) => _lost('Display connection: $e'),
      onDone: () => _lost('Display connection closed'), cancelOnError: true);
    } catch (e) {
      close();
      rethrow;
    }
  }

  void _lost(String reason) {
    if (_closed) return;
    close();
    onDisconnected(reason);
  }

  void sendKey(int key) => _send(keyMessage(key));
  void sendTouch(double x, double y) => _send(touchMessage(x, y));
  void _send(Uint8List bytes) {
    if (_closed || _display == null) return;
    try { _display!.add(bytes); }
    catch (e) { _lost('Sending input: $e'); }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _setup?.close(); _setup = null;
    final subscription = _subscription;
    if (subscription != null) unawaited(subscription.cancel());
    _display?.destroy(); _display = null;
  }
}

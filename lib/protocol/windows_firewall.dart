import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/services.dart';

const _powerShell = 'powershell.exe';
const _asset = 'network/firewall_session.ps1';

String _encodedCommand(String source) {
  // Compress to stay below Windows' command line length limit. Only the
  // bundled script and validated literals are used; no user-provided code.
  final compressed = base64Encode(gzip.encode(utf8.encode(source)));
  final bootstrap = '''
\$bytes=[Convert]::FromBase64String('$compressed')
\$stream=[IO.MemoryStream]::new(\$bytes)
\$zip=[IO.Compression.GZipStream]::new(\$stream,[IO.Compression.CompressionMode]::Decompress)
\$reader=[IO.StreamReader]::new(\$zip,[Text.Encoding]::UTF8)
\$code=\$reader.ReadToEnd()
\$reader.Dispose()
& ([ScriptBlock]::Create(\$code))
''';
  final bytes = <int>[];
  for (final unit in bootstrap.codeUnits) { bytes.add(unit & 255); bytes.add(unit >> 8); }
  return base64Encode(bytes);
}

String _checkedGuid(String value) {
  final plain = value.replaceAll(RegExp(r'[{}]'), '');
  if (!RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(plain)) {
    throw ArgumentError('Invalid Ethernet adapter identifier');
  }
  return plain;
}

String _nonce() {
  final random = Random.secure();
  return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

Future<List<String>> _arguments(String action, {String adapterId = '', String nonce = ''}) async {
  if (!Platform.isWindows) throw UnsupportedError('Windows firewall management is Windows-only');
  if (!['check','cleanup','configure','restore','guard'].contains(action)) throw ArgumentError('Unknown operation');
  final id = adapterId.isEmpty ? '' : _checkedGuid(adapterId);
  if (nonce.isNotEmpty && !RegExp(r'^[0-9a-f]{32}$').hasMatch(nonce)) throw ArgumentError('Invalid session');
  final script = await rootBundle.loadString(_asset);
  final source = "\$Action='$action'\n\$AdapterId='$id'\n\$ViewerPid=$pid\n\$Nonce='$nonce'\n$script";
  return ['-NoProfile','-NonInteractive','-WindowStyle','Hidden','-EncodedCommand',_encodedCommand(source)];
}

Future<String> _operation(String action, {String adapterId = ''}) async {
  final arguments = await _arguments(action, adapterId: adapterId);
  final process = await Process.start(_powerShell, arguments);
  final output = process.stdout.transform(const Utf8Decoder(allowMalformed: true)).join();
  final error = process.stderr.transform(const Utf8Decoder(allowMalformed: true)).join();
  try {
    final exitCode = await process.exitCode.timeout(const Duration(minutes: 3));
    final out = (await output).trim();
    final err = (await error).trim();
    if (exitCode != 0) throw StateError(err.isEmpty ? 'Windows operation failed ($exitCode)' : err);
    return out;
  } on TimeoutException {
    process.kill();
    rethrow;
  }
}

/// Read-only startup inspection. Elevate only if a matching stale or legacy
/// rule is detected. Returns normally with no administrator prompt otherwise.
Future<void> recoverFirewallRules() async {
  if (!Platform.isWindows) return;
  final result = await _operation('check');
  final match = RegExp(r'^STALE (\d+)$').firstMatch(result);
  if (match == null) throw StateError('Unexpected firewall check response: $result');
  if (int.parse(match.group(1)!) > 0) {
    final cleanup = await _operation('cleanup');
    if (cleanup != 'CLEAN') throw StateError('Firewall cleanup did not complete');
  }
}

Future<void> configureEthernetAdapter(String adapterId, {bool restore = false}) async {
  final result = await _operation(restore ? 'restore' : 'configure', adapterId: adapterId);
  if (result != 'CONFIGURED') throw StateError('Adapter configuration did not complete');
}

/// The unprivileged launcher is the lease. Its elevated guard removes its own
/// named rule when the launcher OR the viewer dies. No permanent elevated service.
class WindowsFirewallSession {
  final String adapterId;
  final void Function(String) onFailure;
  Process? _launcher;
  bool _stopped = false;
  WindowsFirewallSession(this.adapterId, {required this.onFailure});

  Future<void> start() async {
    final args = await _arguments('guard', adapterId: adapterId, nonce: _nonce());
    if (_stopped) return;
    final launcher = await Process.start(_powerShell, args);
    if (_stopped) { launcher.kill(); return; }
    _launcher = launcher;
    final ready = Completer<void>();
    var errors = '';
    launcher.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen((part) {
      errors += part;
      if (errors.length > 4000) errors = errors.substring(errors.length - 4000);
    });
    launcher.stdout.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()).listen((line) {
      if (line.trim() == 'READY' && !ready.isCompleted) ready.complete();
    });
    unawaited(launcher.exitCode.then((code) async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final reason = errors.trim().isEmpty ? 'exit code $code' : errors.trim();
      if (!ready.isCompleted) {
        ready.completeError(StateError('Firewall setup: $reason'));
      } else if (!_stopped) {
        onFailure('Temporary firewall guard stopped: $reason');
      }
    }));
    try {
      await ready.future.timeout(const Duration(minutes: 3));
    } catch (_) {
      stop();
      rethrow;
    }
  }

  void stop() {
    _stopped = true;
    _launcher?.kill();
    _launcher = null;
  }
}

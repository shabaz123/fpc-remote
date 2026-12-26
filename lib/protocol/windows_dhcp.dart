import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'windows_firewall.dart';

const usbHost = '172.16.10.10';
const directHost = '192.168.50.2';
const _powerShell = 'powershell.exe';

class EthernetAdapter {
  final String id, name, description, addresses;
  final int index;
  final bool ready;
  const EthernetAdapter({required this.id, required this.name, required this.description,
    required this.addresses, required this.index, required this.ready});
  factory EthernetAdapter.fromJson(Map<String, dynamic> value) => EthernetAdapter(
    id: value['id'] as String, name: value['name'] as String,
    description: value['description'] as String, addresses: value['addresses'] as String? ?? '',
    index: value['index'] as int, ready: value['ready'] == true,
  );
}

Future<List<EthernetAdapter>> listEthernetAdapters() async {
  if (!Platform.isWindows) return [];
  final script = await rootBundle.loadString('network/list_adapters.ps1');
  final result = await Process.run(_powerShell, ['-NoProfile', '-NonInteractive', '-Command', script],
    stdoutEncoding: const Utf8Codec(allowMalformed: true), stderrEncoding: const Utf8Codec(allowMalformed: true)).timeout(const Duration(seconds: 12));
  if (result.exitCode != 0) throw StateError('Adapter enumeration failed: ${result.stderr}');
  final decoded = jsonDecode((result.stdout as String).trim()) as List<dynamic>;
  return decoded.map((e) => EthernetAdapter.fromJson(e as Map<String, dynamic>)).toList();
}

/// Windows-only helper. It filters received packets by interface index and
/// explicitly selects that same interface for each broadcast reply.
class WindowsDhcp {
  final String adapterId;
  final void Function(String) onStatus;
  final void Function(String) onFailure;
  Process? _process;
  WindowsFirewallSession? _firewall;
  Directory? _directory;
  bool _stopped = false;
  WindowsDhcp(this.adapterId, {required this.onStatus, required this.onFailure});

  Future<void> start() async {
    if (!Platform.isWindows) throw UnsupportedError('Local DHCP is Windows-only');
    final adapters = await listEthernetAdapters();
    if (_stopped) return;
    if (!adapters.any((a) => a.id == adapterId && a.ready)) {
      throw StateError('Dedicated adapter is not ready. Check Settings: static 192.168.50.1/24, no gateway.');
    }
    final firewall = WindowsFirewallSession(adapterId, onFailure: (reason) {
      if (!_stopped) onFailure(reason);
    });
    _firewall = firewall;
    onStatus('Approve Windows firewall access for this session');
    try {
      await firewall.start();
    } catch (_) {
      stop();
      rethrow;
    }
    if (_stopped) return;
    final Directory directory;
    try {
      directory = await Directory.systemTemp.createTemp('fpc_dhcp_');
    } catch (_) {
      stop();
      rethrow;
    }
    _directory = directory;
    try {
      for (final name in ['run_dhcp.ps1', 'dhcp_server.cs']) {
        final contents = await rootBundle.loadString('network/$name');
        if (_stopped) return;
        await File('${directory.path}${Platform.pathSeparator}$name').writeAsString(contents);
      }
      if (_stopped) return;
      final process = await Process.start(_powerShell, ['-NoProfile', '-NonInteractive',
        '-ExecutionPolicy', 'Bypass', '-File', '${directory.path}${Platform.pathSeparator}run_dhcp.ps1',
        '-AdapterId', adapterId, '-ParentPid', '$pid']);
      if (_stopped) { process.kill(); await process.exitCode; return; }
      _process = process;
      final ready = Completer<void>();
      var errors = '';
      process.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen((s) {
        errors = (errors + s); if (errors.length > 4000) errors = errors.substring(errors.length - 4000);
      });
      process.stdout.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()).listen((line) {
        if (_stopped) return;
        if (line == 'READY' && !ready.isCompleted) ready.complete();
        if (line.startsWith('LEASE ')) onStatus('DHCP lease: $directHost');
        if (line == 'DHCP 2') onStatus('DHCP offer: $directHost');
        if (line == 'LINK_WAIT') onStatus('Waiting for Ethernet link to settle (up to 60 seconds)');
        if (line == 'LINK_READY') onStatus('Ethernet link ready — waiting for DHCP');
      });
      unawaited(process.exitCode.then((code) async {
        // Allow stderr to finish delivering its diagnostic.
        await Future<void>.delayed(const Duration(milliseconds: 100));
        final detail = errors.trim().isEmpty ? 'exit code $code' : errors.trim();
        if (!ready.isCompleted) ready.completeError(StateError('DHCP helper: $detail'));
        else if (!_stopped) onFailure('DHCP helper stopped: $detail');
        await _cleanup();
      }));
      await ready.future.timeout(const Duration(seconds: 20));
    } catch (_) {
      stop(); rethrow;
    } finally {
      if (_stopped && _process == null) await _cleanup();
    }
  }

  void stop() {
    _stopped = true;
    _process?.kill();
    _firewall?.stop();
    _firewall = null;
    if (_process == null) unawaited(_cleanup());
  }

  Future<void> _cleanup() async {
    final dir = _directory;
    _directory = null;
    if (dir != null) {
      try { await dir.delete(recursive: true); } on FileSystemException { /* temporary files only */ }
    }
  }
}

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'protocol/client.dart';
import 'protocol/connection_retry.dart';
import 'protocol/framebuffer.dart';
import 'protocol/keys.dart';
import 'protocol/windows_dhcp.dart';
import 'protocol/windows_firewall.dart';
import 'views/settings_page.dart';
import 'views/scpi_console_page.dart';
import 'views/navigation_cluster.dart';
import 'views/keyboard_mapping.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid || Platform.isIOS) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }
  final prefs = await SharedPreferences.getInstance();
  runApp(FpcApp(prefs: prefs));
}

class FpcApp extends StatelessWidget {
  final SharedPreferences prefs;
  const FpcApp({super.key, required this.prefs});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'FPC Remote',
    theme: ThemeData.dark(useMaterial3: true).copyWith(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff6dd5cd), brightness: Brightness.dark),
      scaffoldBackgroundColor: const Color(0xff090d11),
    ),
    home: Viewer(prefs: prefs),
  );
}

class Viewer extends StatefulWidget {
  final SharedPreferences prefs;
  const Viewer({super.key, required this.prefs});
  @override
  State<Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<Viewer> {
  late String _networkHost, _directAddress, _adapterId;
  late ConnectionMode _mode;
  late bool _useDhcp;
  WindowsDhcp? _dhcpServer;
  late final Future<void> _firewallStartup;
  ViewerSettings get _profile => ViewerSettings(host: _networkHost,
    directAddress: _directAddress, mode: _mode, dhcp: _useDhcp, adapterId: _adapterId,
    stretch: _stretch, touch: _touch, auto: _auto);
  String get _host => _profile.effectiveHost;
  bool get _needsDhcp => _mode == ConnectionMode.direct && _useDhcp && Platform.isWindows;
  void _stopDhcp() { _dhcpServer?.stop(); _dhcpServer = null; }
  late bool _stretch, _touch, _auto;
  late double _overlayOpacity;
  bool _overlay = false, _wanted = false, _ready = false, _connecting = false;
  String _status = 'Disconnected', _identity = '';
  FpcClient? _client;
  int _generation = 0;
  int _failedAttempts = 0;
  bool _hasConnected = false;
  Timer? _retry, _statistics, _firstFrame;
  int _messages = 0, _bytes = 0, _painted = 0;
  String _rate = '';
  final FocusNode _focus = FocusNode();
  final ValueNotifier<ui.Image?> _image = ValueNotifier(null);
  FpcFrame? _pending;
  int _pendingGeneration = 0;
  bool _decoding = false;
  double _handleDrag = 0;

  @override
  void initState() {
    super.initState();
    _networkHost = widget.prefs.getString('host') ?? '192.168.1.122';
    _directAddress = widget.prefs.getString('directAddress') ?? directHost;
    _adapterId = widget.prefs.getString('dhcpAdapterId') ?? '';
    _mode = ConnectionMode.values.firstWhere(
      (m) => m.name == widget.prefs.getString('connectionMode'), orElse: () => ConnectionMode.network);
    _useDhcp = Platform.isWindows && (widget.prefs.getBool('directDhcp') ?? false);
    _stretch = widget.prefs.getBool('stretch') ?? false;
    _touch = widget.prefs.getBool('touch') ?? false;
    _auto = widget.prefs.getBool('reconnect') ?? true;
    _firewallStartup = _checkFirewallOnStartup();
    _overlayOpacity = (widget.prefs.getDouble('overlayOpacity') ?? 0.90).clamp(0.45, 1.0).toDouble();
    _statistics = Timer.periodic(const Duration(seconds: 1), (_) {
      final rate = _ready ? '$_messages updates/s · $_painted rendered/s · ${(_bytes * 8 / 1e6).toStringAsFixed(2)} Mb/s' : '';
      _messages = 0; _bytes = 0; _painted = 0;
      if (mounted && rate != _rate) setState(() => _rate = rate);
    });
  }

  Future<void> _checkFirewallOnStartup() async {
    if (!Platform.isWindows) return;
    try {
      await recoverFirewallRules();
    } catch (e) {
      if (!mounted) return;
      // Do not block USB or ordinary LAN connections if firewall access is denied.
      final message = 'Could not verify or clean up old FPC DHCP firewall rules: $e';
      if (!_wanted) setState(() => _status = message);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _clearImage() {
    final old = _image.value;
    _image.value = null;
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  Future<void> _connect({bool retry = false}) async {
    if (!retry && _needsDhcp) {
      final proceed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Start local DHCP server?'),
        content: const Text('Confirm the selected Ethernet adapter is connected directly to the FPC and not to a switch, router or shared network.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Connect')),
        ],
      ));
      if (!mounted || proceed != true) return;
    }
    if (!retry) { _failedAttempts = 0; _hasConnected = false; _stopDhcp(); }
    _retry?.cancel(); _firstFrame?.cancel();
    _client?.close(); _pending = null;
    final generation = ++_generation;
    _wanted = true;
    _clearImage();
    setState(() {
      _ready = false; _connecting = true; _identity = '';
      _messages = 0; _bytes = 0; _painted = 0; _rate = '';
      _status = _hasConnected ? 'Reconnecting (attempt ${_failedAttempts + 1})…' : 'Connecting (attempt ${_failedAttempts + 1}/$initialConnectionAttempts)…';
    });
    if (_needsDhcp && _dhcpServer == null) {
      await _firewallStartup;
      if (!mounted || generation != _generation || !_wanted) return;
      late final WindowsDhcp server;
      server = WindowsDhcp(_adapterId, onStatus: (status) {
        if (mounted && identical(_dhcpServer, server) && _connecting) {
          setState(() => _status = '$status — connecting…');
        }
      }, onFailure: (reason) {
        if (mounted && identical(_dhcpServer, server)) {
          _wanted = false;
          _lost(reason);
        }
      });
      _dhcpServer = server;
      setState(() => _status = 'Starting local DHCP server…');
      try {
        await server.start();
      } catch (e) {
        if (mounted && generation == _generation) {
          _wanted = false; _lost('Local DHCP: $e');
        }
        return;
      }
      if (!mounted || generation != _generation || !_wanted) { server.stop(); return; }
      setState(() => _status = 'DHCP active — waiting for instrument at $_host…');
    }
    final client = FpcClient(_host, onFrame: (frame) {
      if (!mounted || generation != _generation) return;
      _firstFrame?.cancel();
      if (!_ready) setState(() { _ready = true; _hasConnected = true; _connecting = false; _failedAttempts = 0; _status = 'Connected'; });
      _pending = frame; _pendingGeneration = generation;
      unawaited(_render());
    }, onIdentity: (identity) {
      if (mounted && generation == _generation) setState(() => _identity = identity);
    }, onDisconnected: (reason) {
      if (mounted && generation == _generation) _lost(reason);
    }, onUpdate: (_) => _messages++, onBytes: (n) => _bytes += n);
    _client = client;
    try {
      await client.connect();
      if (!mounted || generation != _generation) return;
      if (!_ready) {
        _firstFrame = Timer(const Duration(seconds: 12), () {
          if (mounted && generation == _generation && !_ready) _lost('No complete display frame received');
        });
      }
    } catch (e) {
      if (mounted && generation == _generation) _lost(e.toString());
    }
  }

  void _lost(String reason) {
    debugPrint('FPC Remote connection: $reason');
    _client?.close(); _client = null; _firstFrame?.cancel(); _retry?.cancel();
    ++_generation; _pending = null;
    _clearImage();
    _failedAttempts++;
    final retry = shouldRetryConnection(wanted: _wanted, hasConnected: _hasConnected,
      autoReconnect: _auto, failures: _failedAttempts);
    if (!retry) _stopDhcp();
    final delay = connectionRetryDelay(_failedAttempts, waitingForDhcp: _needsDhcp && !_hasConnected);
    final nextAttempt = _hasConnected ? '${_failedAttempts + 1}' : '${_failedAttempts + 1}/$initialConnectionAttempts';
    setState(() {
      _ready = false; _connecting = retry;
      if (!retry) _wanted = false;
      _status = retry
        ? 'Retrying in ${delay.inMilliseconds / 1000}s (attempt $nextAttempt).\n$reason'
        : '$reason\nCheck the instrument connection and try again.';
    });
    if (retry) {
      final generation = _generation;
      _retry = Timer(delay, () {
        if (mounted && _wanted && generation == _generation) unawaited(_connect(retry: true));
      });
    }
  }

  void _disconnect() {
    _wanted = false; _stopDhcp(); _retry?.cancel(); _firstFrame?.cancel();
    ++_generation; _client?.close(); _client = null; _pending = null; _clearImage();
    setState(() { _ready = false; _connecting = false; _status = 'Disconnected'; });
  }

  // Apply every delta in the protocol layer, but coalesce obsolete render snapshots.
  Future<void> _render() async {
    if (_decoding) return;
    _decoding = true;
    int? renderingGeneration;
    try {
      while (mounted && _pending != null) {
        final frame = _pending!;
        final generation = _pendingGeneration;
        renderingGeneration = generation;
        _pending = null;
        final buffer = await ui.ImmutableBuffer.fromUint8List(frame.pixels);
        ui.ImageDescriptor? descriptor;
        ui.Codec? codec;
        try {
          descriptor = ui.ImageDescriptor.raw(buffer, width: frame.width,
            height: frame.height, rowBytes: frame.width * 4, pixelFormat: ui.PixelFormat.bgra8888);
          codec = await descriptor.instantiateCodec();
          final result = await codec.getNextFrame();
          if (!mounted || generation != _generation) {
            result.image.dispose();
          } else {
            final old = _image.value;
            _image.value = result.image;
            _painted++;
            if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
          }
        } finally { codec?.dispose(); descriptor?.dispose(); buffer.dispose(); }
      }
    } catch (e) {
      if (mounted && renderingGeneration == _generation) _lost('Image decoding failed: $e');
    } finally {
      _decoding = false;
      if (mounted && _pending != null) unawaited(_render());
    }
  }

  void _key(String label) {
    final code = fpcKeys[label];
    if (code == null || !_ready) return;
    if (label == 'Preset') {
      unawaited(_confirmPreset(code)); return;
    }
    _client?.sendKey(code);
  }

  Future<void> _confirmPreset(int code) async {
    final generation = _generation;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Preset instrument?'),
      content: const Text('This resets the current measurement configuration. Save your setup first if needed.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Preset')),
      ],
    ));
    if (confirmed == true && generation == _generation && _ready) _client?.sendKey(code);
    if (mounted) _focus.requestFocus();
  }

  void _toggleOverlay() {
    setState(() => _overlay = !_overlay);
    if (Platform.isWindows) _focus.requestFocus();
  }

  void _dismissOverlay() {
    if (_overlay) setState(() => _overlay = false);
  }

  KeyEventResult _keyboard(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (ModalRoute.of(context)?.isCurrent != true) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.f2 && event is KeyDownEvent) {
      _toggleOverlay(); return KeyEventResult.handled;
    }
    if (!_ready) {
      if (event.logicalKey == LogicalKeyboardKey.escape && _overlay) {
        _dismissOverlay(); return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed || keyboard.isAltPressed || keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final label = instrumentKeyFor(event.logicalKey, event.character);
    if (label == null) return KeyEventResult.ignored;
    _key(label); return KeyEventResult.handled;
  }

  Future<void> _settings() async {
    final saved = await Navigator.of(context).push<ViewerSettings>(
      MaterialPageRoute(builder: (_) => SettingsPage(initial: _profile, allowAdapterChanges: !_wanted)),
    );
    if (!mounted) return;
    if (Platform.isWindows) _focus.requestFocus();
    if (saved == null) return;
    final previous = _profile;
    final changedConnection = saved.mode != previous.mode ||
      saved.effectiveHost != previous.effectiveHost ||
      (saved.mode == ConnectionMode.direct &&
        (saved.dhcp != previous.dhcp || saved.adapterId != previous.adapterId));
    if (changedConnection) _disconnect();
    setState(() {
      _networkHost = saved.host; _directAddress = saved.directAddress;
      _mode = saved.mode; _useDhcp = saved.dhcp; _adapterId = saved.adapterId;
      _stretch = saved.stretch; _touch = saved.touch; _auto = saved.auto;
    });
    await Future.wait([
      widget.prefs.setString('host', _networkHost),
      widget.prefs.setString('directAddress', _directAddress),
      widget.prefs.setString('connectionMode', _mode.name),
      widget.prefs.setBool('directDhcp', _useDhcp),
      widget.prefs.setString('dhcpAdapterId', _adapterId),
      widget.prefs.setBool('stretch', _stretch),
      widget.prefs.setBool('touch', _touch),
      widget.prefs.setBool('reconnect', _auto),
    ]);
    if (!mounted) return;
    // DHCP must start only on an explicit Connect action.
    if (!changedConnection && _hasConnected && !_auto && !_ready && (_retry?.isActive ?? false)) _disconnect();
  }

  Future<void> _console() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ScpiConsolePage(host: _host)),
    );
    if (mounted && Platform.isWindows) _focus.requestFocus();
  }

  Widget _display() => ValueListenableBuilder<ui.Image?>(valueListenable: _image, builder: (context, image, _) {
    if (image == null) return const SizedBox.expand();
    return LayoutBuilder(builder: (context, c) {
      final scale = math.min(c.maxWidth / image.width, c.maxHeight / image.height);
      final w = _stretch ? c.maxWidth : image.width * scale;
      final h = _stretch ? c.maxHeight : image.height * scale;
      return Center(child: SizedBox(width: w, height: h,
        child: Listener(
          onPointerSignal: (event) {
            if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
              final amount = (event.scrollDelta.dy.abs() / 100).round().clamp(1, 10).toInt();
              for (var i = 0; i < amount; i++) {
                _key(event.scrollDelta.dy < 0 ? 'Encoder CW' : 'Encoder CCW');
              }
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              if (!_ready) return;
              final x = details.localPosition.dx / w, y = details.localPosition.dy / h;
              // FPC1500 layout: 1184 px graph + 182 px softkey strip, eight rows.
              final softKey = softKeyAtNormalized(x, y);
              if (softKey != null) {
                // Do not dismiss the controls or intercept the instrument softkey.
                _client?.sendKey(softKey);
              } else if (_overlay) {
                // Tapping the plot/background dismisses only; no accidental
                // instrument touch is generated by a dismissal gesture.
                _dismissOverlay();
              } else if (_touch && x >= 0 && x <= 1 && y >= 0 && y <= 1) {
                _client?.sendTouch(x, y);
              }
            },
            child: RawImage(image: image, fit: BoxFit.fill, filterQuality: FilterQuality.low),
          ),
        ),
      ));
    });
  });

  Widget _button(String label, {String? display}) {
    const secondary = {'GHz': '-dBm', 'MHz': 'dBm', 'kHz': 'dB', 'Hz': 'dB..'};
    final sub = secondary[label];
    return OutlinedButton(
      onPressed: _ready ? () => _key(label) : null,
      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
        minimumSize: const Size(0, 44), visualDensity: VisualDensity.compact,
        foregroundColor: const Color(0xffdef5f3), side: const BorderSide(color: Color(0xff55686e))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(display ?? (label == '-' ? '+/-' : label), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
        if (sub != null) Text(sub, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: Color(0xff9ac9c6))),
      ]),
    );
  }

  Widget _grid(List<String> labels, int columns) => LayoutBuilder(builder: (context, constraints) {
    final w = (constraints.maxWidth - (columns - 1) * 5) / columns;
    return Wrap(spacing: 5, runSpacing: 5, children: [
      for (final label in labels) SizedBox(width: w, child: _button(label)),
    ]);
  });

  Widget _controlPanel() => Material(
    color: Color.fromARGB((_overlayOpacity * 255).round(), 25, 37, 45), borderRadius: BorderRadius.circular(16),
    child: SingleChildScrollView(padding: const EdgeInsets.all(12), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: Text('CONTROLS', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 1.5))),
          IconButton(tooltip: 'Settings', onPressed: _settings, icon: const Icon(Icons.settings_outlined)),
          IconButton(tooltip: 'Close controls (F2)', onPressed: _toggleOverlay, icon: const Icon(Icons.close)),
        ]),
        Row(children: [
          const Text('Overlay opacity', style: TextStyle(fontSize: 11)),
          Expanded(child: Slider(
            min: 0.45, max: 1.0, divisions: 11, value: _overlayOpacity,
            label: '${(_overlayOpacity * 100).round()}%',
            onChanged: (value) => setState(() => _overlayOpacity = value),
            onChangeEnd: (value) { unawaited(widget.prefs.setDouble('overlayOpacity', value)); },
          )),
          Text('${(_overlayOpacity * 100).round()}%', style: const TextStyle(fontSize: 11)),
        ]),
        Text('$_host · $_status', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
        if (_identity.isNotEmpty) Text(_identity, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: Color(0xffa8b9c0))),
        if (_rate.isNotEmpty) Text(_rate, style: const TextStyle(fontSize: 11, color: Color(0xff8edbd3))),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: FilledButton.tonal(onPressed: _wanted ? _disconnect : _connect,
            child: _wanted ? const Text('Disconnect') : const Icon(Icons.check, semanticLabel: 'Connect using saved settings'))),
          const SizedBox(width: 5),
          Expanded(child: OutlinedButton(onPressed: _ready ? _console : null, child: const Text('SCPI'))),
        ]),
        const Divider(),
        _grid(['Freq','Span','Ampt','BW','Sweep','Trace','Marker','Mkr>','Meas','Mode','Setup','Lines','Photo','SaveRecall','Preset'], 3),
        const Divider(),
        NavigationCluster(enabled: _ready, onKey: _key),
        const SizedBox(height: 5),
        const Text('Numeric entry', style: TextStyle(fontSize: 11, color: Color(0xffa8b9c0))),
        _grid(['7','8','9','GHz','4','5','6','MHz','1','2','3','kHz','-','0','.','Hz'], 4),
        const Divider(),
        const Text('Softkeys: select on the screen or use these shortcuts.', style: TextStyle(fontSize: 11)),
        LayoutBuilder(builder: (_, c) => Wrap(spacing: 4, runSpacing: 4, children: [
          for (var i = 0; i < 8; i++) SizedBox(width: (c.maxWidth - 12)/4, child: OutlinedButton(
            onPressed: _ready ? () => _client?.sendKey(softKeys[i]) : null,
            style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
            child: Text('S${i+1}'))),
        ])),
      ],
    )),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: false,
    body: Focus(focusNode: _focus, autofocus: true, onKeyEvent: _keyboard,
      child: SafeArea(child: LayoutBuilder(builder: (context, constraints) {
        final panelWidth = math.min(310.0, constraints.maxWidth * 0.55);
        return Stack(fit: StackFit.expand, children: [
          GestureDetector(behavior: HitTestBehavior.opaque, onTap: _dismissOverlay,
            child: ColoredBox(color: const Color(0xff090d11), child: _display())),
          if (!_ready) Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 370), child: Padding(
            padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Image.asset('branding/icon.png', width: 64, height: 64),
              const SizedBox(height: 12),
              const Text('FPC Remote', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
              Text('${_profile.connectionLabel} · $_host', style: const TextStyle(color: Color(0xff9aadb4))),
              const SizedBox(height: 12),
              Text(_status, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis),
              if (_connecting) const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
              const SizedBox(height: 12),
              Wrap(spacing: 12, children: [
                OutlinedButton.icon(onPressed: _settings, icon: const Icon(Icons.settings), label: const Text('Settings')),
                if (_wanted)
                  FilledButton.icon(onPressed: _disconnect, icon: const Icon(Icons.stop), label: const Text('Cancel'))
                else
                  FilledButton(onPressed: _connect,
                    child: const Icon(Icons.check, semanticLabel: 'Connect using saved settings')),
              ]),
            ]),
          ))),
          // Inset from the left system gesture edge. Tap or swipe right.
          if (!_overlay) Positioned(top: 0, bottom: 0, left: 26, child: Center(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleOverlay,
              onHorizontalDragStart: (_) => _handleDrag = 0,
              onHorizontalDragUpdate: (d) => _handleDrag += d.primaryDelta ?? 0,
              onHorizontalDragEnd: (d) { if (_handleDrag > 20 || (d.primaryVelocity ?? 0) > 80) _toggleOverlay(); },
              child: Semantics(label: 'Controls (F2) — tap or swipe inward', button: true, child: Container(
                width: 18, height: 82, decoration: BoxDecoration(color: const Color(0x90313f49), borderRadius: BorderRadius.circular(10)),
                alignment: Alignment.center, child: const Icon(Icons.chevron_right, size: 17, color: Colors.white70),
              )),
            ),
          )),
          if (_overlay) Positioned(top: 8, bottom: 8, left: 12, width: panelWidth,
            child: Focus(
              canRequestFocus: false,
              descendantsAreFocusable: !Platform.isWindows,
              child: _controlPanel(),
            )), 
        ]);
      })),
    ),
  );

  @override
  void dispose() {
    _wanted = false; _stopDhcp(); ++_generation; _client?.close(); _retry?.cancel(); _firstFrame?.cancel();
    _statistics?.cancel(); _pending = null; _image.value?.dispose(); _image.dispose(); _focus.dispose();
    super.dispose();
  }
}

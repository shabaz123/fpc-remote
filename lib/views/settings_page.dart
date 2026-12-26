import 'dart:io';
import 'package:flutter/material.dart';
import '../protocol/windows_dhcp.dart';
import '../protocol/windows_firewall.dart';

enum ConnectionMode { network, usb, direct }

class ViewerSettings {
  final String host, directAddress, adapterId;
  final bool stretch, touch, auto, dhcp;
  final ConnectionMode mode;
  const ViewerSettings({required this.host, required this.stretch, required this.touch, required this.auto,
    this.mode = ConnectionMode.network, this.directAddress = directHost, this.dhcp = false, this.adapterId = ''});
  String get effectiveHost => switch (mode) {
    ConnectionMode.network => host,
    ConnectionMode.usb => usbHost,
    ConnectionMode.direct => dhcp ? directHost : directAddress,
  };
  String get connectionLabel => switch (mode) {
    ConnectionMode.network => 'LAN / Wi-Fi',
    ConnectionMode.usb => 'USB',
    ConnectionMode.direct => dhcp ? 'Direct Ethernet (DHCP)' : 'Direct Ethernet',
  };
}

/// Owns text controllers until the route's exit animation completes.
class SettingsPage extends StatefulWidget {
  final ViewerSettings initial;
  final bool allowAdapterChanges;
  const SettingsPage({super.key, required this.initial, this.allowAdapterChanges = true});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _host, _direct;
  late bool _stretch, _touch, _auto, _dhcp;
  late ConnectionMode _mode;
  late String _adapterId;
  List<EthernetAdapter> _adapters = [];
  bool _loading = false, _confirmed = false, _configuring = false;
  String? _adapterError;
  @override
  void initState() {
    super.initState();
    _host = TextEditingController(text: widget.initial.host);
    _direct = TextEditingController(text: widget.initial.directAddress);
    _stretch = widget.initial.stretch;
    _touch = widget.initial.touch;
    _auto = widget.initial.auto;
    _mode = widget.initial.mode;
    _dhcp = widget.initial.dhcp && Platform.isWindows;
    _adapterId = widget.initial.adapterId;
    if (_mode == ConnectionMode.direct && _dhcp) {
      _confirmed = _adapterId.isNotEmpty;
      _refreshAdapters();
    }
  }
  Future<void> _refreshAdapters() async {
    if (_loading || _configuring) return;
    setState(() { _loading = true; _adapterError = null; });
    try {
      final adapters = await listEthernetAdapters();
      if (!mounted) return;
      setState(() => _adapters = adapters);
    } catch (e) {
      if (mounted) setState(() { _adapters = []; _adapterError = '$e'; });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }
  EthernetAdapter? get _selected {
    for (final a in _adapters) { if (a.id == _adapterId) return a; }
    return null;
  }
  bool get _canSave => !_configuring && (switch (_mode) {
    ConnectionMode.network => _host.text.trim().isNotEmpty,
    ConnectionMode.usb => true,
    ConnectionMode.direct => _dhcp ? (!_loading && _selected?.ready == true && _confirmed) : _direct.text.trim().isNotEmpty,
  });
  void _save() {
    if (!_canSave) return;
    FocusScope.of(context).unfocus();
    Navigator.pop(context, ViewerSettings(host: _host.text.trim(), directAddress: _direct.text.trim(),
      mode: _mode, dhcp: _dhcp, adapterId: _adapterId, stretch: _stretch, touch: _touch, auto: _auto));
  }
  void _cancel() {
    FocusScope.of(context).unfocus();
    Navigator.pop(context);
  }
  void _selectMode(ConnectionMode mode) {
    setState(() => _mode = mode);
    if (mode == ConnectionMode.direct && _dhcp) _refreshAdapters();
  }
  Widget _address(TextEditingController controller, String label, String hint) => TextField(
    controller: controller, autocorrect: false, enableSuggestions: false,
    keyboardType: TextInputType.url, textInputAction: TextInputAction.done,
    onChanged: (_) => setState(() {}),
    decoration: InputDecoration(labelText: label, hintText: hint, border: const OutlineInputBorder()));
  Widget _modeChip(ConnectionMode mode, String label, IconData icon) => ChoiceChip(
    avatar: Icon(icon, size: 18), label: Text(label), selected: _mode == mode,
    onSelected: (_) => _selectMode(mode));
  Future<void> _configureAdapter({bool restore = false}) async {
    final selected = _selected;
    if (selected == null || _configuring || !widget.allowAdapterChanges) return;
    final confirm = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(restore ? 'Restore automatic IPv4?' : 'Configure dedicated Ethernet?'),
      content: Text(restore
        ? 'Return ${selected.name} (#${selected.index}) to automatic IPv4 addressing. This does not restore previous custom static settings.'
        : 'Replace IPv4 settings on ${selected.name} (#${selected.index}) with 192.168.50.1/24 and no gateway. Connect it directly to the FPC only. Existing custom IPv4 settings are not backed up.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(restore ? 'Restore' : 'Configure')),
      ],
    ));
    if (!mounted || confirm != true) return;
    setState(() { _configuring = true; _adapterError = null; _confirmed = false; });
    String? error;
    try {
      await configureEthernetAdapter(selected.id, restore: restore);
    } catch (e) { error = '$e'; }
    if (!mounted) return;
    setState(() => _configuring = false);
    await _refreshAdapters();
    if (mounted && error != null) setState(() => _adapterError = error);
  }

  List<Widget> _dhcpFields() => [
    const Text('PC: 192.168.50.1/24  ·  FPC: 192.168.50.2'),
    const SizedBox(height: 8),
    Row(children: [
      const Expanded(child: Text('Dedicated Ethernet adapter')),
      IconButton(tooltip: 'Refresh Ethernet adapters', onPressed: _loading || _configuring ? null : _refreshAdapters, icon: const Icon(Icons.refresh)),
    ]),
    if (_loading || _configuring) const LinearProgressIndicator(),
    if (_adapterError != null) Text(_adapterError!),
    DropdownButton<String>(isExpanded: true, value: _selected?.id,
      hint: const Text('Select adapter'),
      items: [for (final a in _adapters) DropdownMenuItem(value: a.id,
        child: Text('${a.name} (#${a.index}) — ${a.addresses.isEmpty ? 'No IPv4' : a.addresses}', overflow: TextOverflow.ellipsis))],
      onChanged: _configuring ? null : (v) => setState(() { _adapterId = v ?? ''; _confirmed = false; })),
    if (_selected != null) Text(_selected!.description, style: Theme.of(context).textTheme.bodySmall),
    if (_selected?.ready != true) ...[
      const Text('Configure the dedicated adapter once: IPv4 192.168.50.1, mask 255.255.255.0, no gateway.'),
      FilledButton.icon(onPressed: _selected != null && !_loading && !_configuring && widget.allowAdapterChanges
        ? () => _configureAdapter() : null,
        icon: const Icon(Icons.admin_panel_settings_outlined), label: const Text('Configure adapter (administrator)')),
      TextButton.icon(onPressed: () async {
        try { await Process.start('control.exe', ['ncpa.cpl'], mode: ProcessStartMode.detached); }
        catch (e) { if (mounted) setState(() => _adapterError = '$e'); }
      }, icon: const Icon(Icons.open_in_new), label: const Text('Open Windows network adapters')),
    ] else ...[
      const Text('Adapter ready. DHCP and its temporary firewall rule start only when connecting, and stop on disconnect.'),
      TextButton.icon(onPressed: !_loading && !_configuring && widget.allowAdapterChanges
        ? () => _configureAdapter(restore: true) : null,
        icon: const Icon(Icons.settings_backup_restore), label: const Text('Restore automatic IPv4 (administrator)')),
    ],
    if (!widget.allowAdapterChanges) const Text('Disconnect the current session before changing Windows adapter settings.'),
    CheckboxListTile(contentPadding: EdgeInsets.zero, value: _confirmed,
      onChanged: _selected?.ready == true && !_configuring ? (v) => setState(() => _confirmed = v ?? false) : null,
      title: const Text('This adapter is connected only to the FPC, not to a shared network.')),
  ];
  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: true,
    body: SafeArea(child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(children: [
            IconButton(tooltip: 'Cancel', onPressed: _cancel, icon: const Icon(Icons.arrow_back)),
            const Expanded(child: Text('Settings', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600))),
            TextButton(onPressed: _cancel, child: const Text('Cancel')),
            FilledButton(onPressed: _canSave ? _save : null, child: const Text('Save')),
          ]),
        ),
        Expanded(child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          children: [
            const Text('Connection', style: TextStyle(fontWeight: FontWeight.w600)),
            Wrap(spacing: 8, children: [
              _modeChip(ConnectionMode.usb, 'USB', Icons.usb),
              _modeChip(ConnectionMode.network, 'LAN / Wi-Fi', Icons.wifi),
              _modeChip(ConnectionMode.direct, 'Direct Ethernet', Icons.cable),
            ]),
            const SizedBox(height: 8),
            if (_mode == ConnectionMode.network) _address(_host, 'Instrument IP / hostname', '192.168.1.122'),
            if (_mode == ConnectionMode.usb) const ListTile(contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.usb), title: Text(usbHost), subtitle: Text('Fixed FPC address over USB virtual Ethernet.')),
            if (_mode == ConnectionMode.direct) ...[
              if (Platform.isWindows) SwitchListTile(contentPadding: EdgeInsets.zero,
                title: const Text('Enable local DHCP server'), value: _dhcp,
                onChanged: (v) { setState(() { _dhcp = v; _confirmed = false; }); if (v) _refreshAdapters(); }),
              if (_dhcp) ..._dhcpFields() else _address(_direct, 'Direct Ethernet instrument IP', directHost),
              if (!Platform.isWindows) const Text('Local DHCP is available on Windows only. Use manually configured IP addresses for direct Ethernet.'),
            ],
            const SizedBox(height: 16),
            const Text('Display scaling', style: TextStyle(fontWeight: FontWeight.w600)),
            ListTile(title: const Text('Fit — preserve aspect ratio'),
              leading: Icon(!_stretch ? Icons.radio_button_checked : Icons.radio_button_unchecked),
              selected: !_stretch, onTap: () => setState(() => _stretch = false)),
            ListTile(title: const Text('Stretch to fill — may distort'),
              leading: Icon(_stretch ? Icons.radio_button_checked : Icons.radio_button_unchecked),
              selected: _stretch, onTap: () => setState(() => _stretch = true)),
            SwitchListTile(title: const Text('Automatic reconnection'), value: _auto, onChanged: (v) => setState(() => _auto = v)),
            SwitchListTile(title: const Text('Experimental graph touch'), subtitle: const Text('Unverified 0–1000 coordinate scale; off by default.'), value: _touch, onChanged: (v) => setState(() => _touch = v)),
          ],
        )),
      ]),
    ))),
  );
  @override
  void dispose() { _host.dispose(); _direct.dispose(); super.dispose(); }
}

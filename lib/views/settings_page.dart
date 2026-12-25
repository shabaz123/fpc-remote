import 'package:flutter/material.dart';

class ViewerSettings {
  final String host;
  final bool stretch, touch, auto;
  const ViewerSettings({required this.host, required this.stretch, required this.touch, required this.auto});
}

/// Owns its text controller for the entire lifetime of the route, including
/// its exit animation. Cancel/back returns null without changing settings.
class SettingsPage extends StatefulWidget {
  final ViewerSettings initial;
  const SettingsPage({super.key, required this.initial});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _host;
  late bool _stretch, _touch, _auto;
  @override
  void initState() {
    super.initState();
    _host = TextEditingController(text: widget.initial.host);
    _stretch = widget.initial.stretch;
    _touch = widget.initial.touch;
    _auto = widget.initial.auto;
  }
  void _save() {
    final host = _host.text.trim();
    if (host.isEmpty) return;
    FocusScope.of(context).unfocus();
    Navigator.pop(context, ViewerSettings(host: host, stretch: _stretch, touch: _touch, auto: _auto));
  }
  void _cancel() {
    FocusScope.of(context).unfocus();
    Navigator.pop(context);
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: true,
    body: SafeArea(child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: ListView(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), children: [
        Row(children: [
          IconButton(tooltip: 'Cancel', onPressed: _cancel, icon: const Icon(Icons.arrow_back)),
          const Expanded(child: Text('Settings', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600))),
          TextButton(onPressed: _cancel, child: const Text('Cancel')),
          FilledButton(onPressed: _host.text.trim().isEmpty ? null : _save, child: const Text('Save')),
        ]),
        const SizedBox(height: 8),
        TextField(controller: _host, autocorrect: false, enableSuggestions: false,
          keyboardType: TextInputType.url, textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Instrument IP / hostname', hintText: '192.168.1.122', border: OutlineInputBorder())),
        const SizedBox(height: 16),
        const Text('Display scaling', style: TextStyle(fontWeight: FontWeight.w600)),
        ListTile(
          title: const Text('Fit — preserve aspect ratio'),
          leading: Icon(!_stretch ? Icons.radio_button_checked : Icons.radio_button_unchecked),
          selected: !_stretch, onTap: () => setState(() => _stretch = false),
        ),
        ListTile(
          title: const Text('Stretch to fill — may distort'),
          leading: Icon(_stretch ? Icons.radio_button_checked : Icons.radio_button_unchecked),
          selected: _stretch, onTap: () => setState(() => _stretch = true),
        ),
        SwitchListTile(title: const Text('Automatic reconnection'), value: _auto, onChanged: (v) => setState(() => _auto = v)),
        SwitchListTile(title: const Text('Experimental graph touch'), subtitle: const Text('Unverified 0–1000 coordinate scale; off by default.'), value: _touch, onChanged: (v) => setState(() => _touch = v)),
      ]),
    ))),
  );
  @override
  void dispose() {
    _host.dispose();
    super.dispose();
  }
}

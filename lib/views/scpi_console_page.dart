import 'package:flutter/material.dart';
import '../protocol/client.dart';

/// A full-screen route, not an AlertDialog: the scaffold shrinks for the IME.
/// Its controller and outstanding SCPI connection belong to this route.
class ScpiConsolePage extends StatefulWidget {
  final String host;
  const ScpiConsolePage({super.key, required this.host});
  @override
  State<ScpiConsolePage> createState() => _ScpiConsolePageState();
}

class _ScpiConsolePageState extends State<ScpiConsolePage> {
  final _command = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();
  String _output = 'Text SCPI only. Binary queries are not supported here.';
  bool _busy = false, _closing = false;
  ScpiConnection? _connection;

  void _append(String line) {
    if (!mounted || _closing) return;
    setState(() => _output += '\n$line');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_closing && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _execute() async {
    final command = _command.text.trim();
    if (_busy || _closing || command.isEmpty) return;
    setState(() => _busy = true);
    _append('> $command');
    ScpiConnection? connection;
    try {
      connection = await ScpiConnection.open(widget.host);
      if (!mounted || _closing) return;
      _connection = connection;
      final String response;
      if (command.contains('?')) {
        response = await connection.query(command);
      } else {
        await connection.write(command);
        response = 'Sent';
      }
      _append(response);
    } catch (e) {
      _append('Error: $e');
    } finally {
      connection?.close();
      if (identical(_connection, connection)) _connection = null;
      if (mounted && !_closing) setState(() => _busy = false);
    }
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    _focus.unfocus();
    _connection?.close();
    Navigator.pop(context);
  }

  Widget _header(bool compact) => Row(children: [
    IconButton(tooltip: 'Close SCPI', onPressed: _close, icon: const Icon(Icons.arrow_back)),
    const Expanded(child: Text('SCPI console', maxLines: 1, overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
    if (!compact) Text(widget.host, style: const TextStyle(color: Colors.white60)),
    IconButton(tooltip: 'Clear history', onPressed: () => setState(() => _output = ''), icon: const Icon(Icons.delete_outline)),
  ]);

  Widget _input() => Row(children: [
    Expanded(child: TextField(
      key: const Key('scpi-command'),
      controller: _command, focusNode: _focus, autocorrect: false, enableSuggestions: false,
      textInputAction: TextInputAction.send, onSubmitted: (_) => _execute(),
      style: const TextStyle(fontFamily: 'monospace'),
      decoration: const InputDecoration(hintText: '*IDN?', isDense: true,
        border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12)),
    )),
    const SizedBox(width: 8),
    IconButton.filled(tooltip: 'Send command', onPressed: _busy ? null : _execute,
      icon: _busy ? const SizedBox.square(dimension: 19, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send)),
    IconButton(tooltip: 'Hide keyboard', onPressed: _focus.unfocus, icon: const Icon(Icons.keyboard_hide)),
  ]);

  Widget _log() => DecoratedBox(
    decoration: BoxDecoration(color: const Color(0xff101920), borderRadius: BorderRadius.circular(8)),
    child: SingleChildScrollView(controller: _scroll, padding: const EdgeInsets.all(10),
      child: Align(alignment: Alignment.topLeft,
        child: SelectableText(_output, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)))),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: true,
    body: SafeArea(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
      child: LayoutBuilder(builder: (context, constraints) {
        // Maintain the same TextField element while the IME animates; a
        // layout branch that moves it into another parent loses focus.
        // The scrollable page always has enough content height for the input.
        final compact = constraints.maxHeight < 155;
        return SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
          child: SizedBox(
            height: compact ? null : constraints.maxHeight,
            child: Column(mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max, children: [
              _header(compact || constraints.maxWidth < 500),
              if (!compact) Expanded(child: _log()),
              if (!compact) const SizedBox(height: 6),
              // The key keeps the input row attached when the log is hidden.
              KeyedSubtree(key: const ValueKey('scpi-input-row'), child: _input()),
              const SizedBox(height: 6),
            ]),
          ),
        );
      }),
    )),
  );

  @override
  void dispose() {
    _closing = true;
    _connection?.close();
    _command.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }
}

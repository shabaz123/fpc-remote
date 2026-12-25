import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpc_remote/protocol/keys.dart';
import 'package:fpc_remote/views/keyboard_mapping.dart';
import 'package:fpc_remote/views/navigation_cluster.dart';

void main() {
  test('softkey strip remains distinct from plot and letterbox', () {
    expect(softKeyAtNormalized(.50, .5), isNull);
    expect(softKeyAtNormalized(1183 / 1366, .5), isNull);
    for (var row = 0; row < 8; row++) {
      expect(softKeyAtNormalized(.95, (row + .5) / 8), softKeys[row]);
    }
    expect(softKeyAtNormalized(1.01, .5), isNull);
    expect(softKeyAtNormalized(.95, 1), isNull);
  });

  test('keyboard maps upper or lower case unit keys, sign and physical Esc/Enter', () {
    for (final c in ['m', 'M']) {
      expect(instrumentKeyFor(LogicalKeyboardKey.keyM, c), 'MHz');
    }
    for (final c in ['g', 'G']) {
      expect(instrumentKeyFor(LogicalKeyboardKey.keyG, c), 'GHz');
    }
    expect(instrumentKeyFor(LogicalKeyboardKey.escape, null), 'Esc');
    expect(instrumentKeyFor(LogicalKeyboardKey.enter, null), 'Enter');
    expect(instrumentKeyFor(LogicalKeyboardKey.numpadEnter, null), 'Enter');
    expect(instrumentKeyFor(LogicalKeyboardKey.backspace, null), 'Back');
    expect(instrumentKeyFor(LogicalKeyboardKey.minus, '-'), '-');
    expect(instrumentKeyFor(LogicalKeyboardKey.numpadSubtract, '-'), '-');
    expect(instrumentKeyFor(LogicalKeyboardKey.numpad7, '7'), '7');
    expect(instrumentKeyFor(LogicalKeyboardKey.digit3, '3'), '3');
    expect(fpcKeys['-'], 0x1f);
  });

  test('navigation hit regions correspond to their actual key codes', () {
    expect(navigationKeyAt(const Offset(120, 120)), 'Encoder press');
    expect(navigationKeyAt(const Offset(120, 60)), 'Up');
    expect(navigationKeyAt(const Offset(120, 180)), 'Down');
    expect(navigationKeyAt(const Offset(60, 120)), 'Left');
    expect(navigationKeyAt(const Offset(180, 120)), 'Right');
    expect(navigationKeyAt(const Offset(46, 46)), 'Encoder CCW');
    expect(navigationKeyAt(const Offset(194, 46)), 'Encoder CW');
    expect(navigationKeyAt(const Offset(120, 16)), isNull);
    expect(navigationKeyAt(const Offset(2, 215)), isNull);
  });

  testWidgets('circular navigation cluster renders and sends OK and bottom Enter', (tester) async {
    final received = <String>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: SizedBox(width: 280, child: NavigationCluster(enabled: true, onKey: received.add)),
    ))));
    final canvas = find.descendant(of: find.byType(NavigationCluster), matching: find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter != null,
    )).first;
    final rect = tester.getRect(canvas);
    await tester.tapAt(Offset(rect.left + rect.width * .5, rect.top + rect.height * 120 / 220));
    await tester.tap(find.byTooltip('Enter'));
    expect(received, ['Encoder press', 'Enter']);
    expect(tester.takeException(), isNull);
  });
}

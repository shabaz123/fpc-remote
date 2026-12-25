import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpc_remote/views/settings_page.dart';
import 'package:fpc_remote/views/scpi_console_page.dart';

const initial = ViewerSettings(host: '192.168.1.122', stretch: false, touch: false, auto: true);

Widget harness(Widget Function() page) => MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
  TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page())), child: const Text('Open')),
)));

void smallLandscape(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(640, 360);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetViewInsets);
}

void main() {
  testWidgets('settings cancel with keyboard inset does not dispose controller early', (tester) async {
    smallLandscape(tester);
    await tester.pumpWidget(harness(() => const SettingsPage(initial: initial)));
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '192.168.1.99');
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('SCPI console handles restricted landscape keyboard height and closes', (tester) async {
    smallLandscape(tester);
    await tester.pumpWidget(harness(() => const ScpiConsolePage(host: '192.168.1.122')));
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('scpi-command')), '*IDN?');
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Close SCPI'));
      await tester.pumpAndSettle();
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}

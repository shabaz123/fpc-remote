import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpc_remote/views/settings_page.dart';

const settings = ViewerSettings(host: '192.168.1.122', stretch: false, touch: false, auto: true);

void main() {
  test('connection profiles resolve independently', () {
    expect(settings.effectiveHost, '192.168.1.122');
    const usb = ViewerSettings(host: '192.168.1.122', mode: ConnectionMode.usb,
      stretch: false, touch: false, auto: true);
    expect(usb.effectiveHost, '172.16.10.10');
    const direct = ViewerSettings(host: '192.168.1.122', mode: ConnectionMode.direct,
      directAddress: '10.1.2.3', stretch: false, touch: false, auto: true);
    expect(direct.effectiveHost, '10.1.2.3');
    const dhcp = ViewerSettings(host: '192.168.1.122', mode: ConnectionMode.direct,
      directAddress: '10.1.2.3', dhcp: true, stretch: false, touch: false, auto: true);
    expect(dhcp.effectiveHost, '192.168.50.2');
  });
  testWidgets('USB selection preserves previously entered LAN address', (tester) async {
    ViewerSettings? result;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () async {
        result = await Navigator.push<ViewerSettings>(context,
          MaterialPageRoute(builder: (_) => const SettingsPage(initial: settings)));
      }, child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '192.168.1.123');
    await tester.tap(find.text('USB'));
    await tester.pumpAndSettle();
    expect(find.text('172.16.10.10'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(result?.effectiveHost, '172.16.10.10');
    expect(result?.host, '192.168.1.123');
  });
}

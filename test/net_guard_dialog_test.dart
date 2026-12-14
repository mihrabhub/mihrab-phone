// The data plan dialogs open in the app's own setup (material_ui, Arabic). They once imported flutter/material,
// whose MaterialLocalizations the app does not provide, and failed with a null check on the phone.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mihrab_native/core/net_guard.dart';

void main() {
  testWidgets('usage notice opens in Arabic without Material localizations', (t) async {
    await t.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      home: Builder(builder: (ctx) => TextButton(onPressed: () => NetGuard.instance.previewUsageNotice(ctx), child: const Text('x'))),
    ));
    await t.tap(find.text('x'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
  });
}

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soru_takip_uygulamasi/widgets/hold_to_confirm_button.dart';

void main() {
  Future<void> pumpButton(WidgetTester tester, VoidCallback onConfirmed) {
    return tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: HoldToConfirmButton(
            label: 'Pes Et',
            icon: Icons.close,
            hint: 'Pes etmek için basılı tut',
            backgroundColor: Colors.red,
            foregroundColor: Colors.white,
            holdDuration: const Duration(milliseconds: 300),
            onConfirmed: onConfirmed,
          ),
        ),
      ),
    ));
  }

  testWidgets('yeterince basılı tutunca bir kez onaylar', (tester) async {
    var confirmed = 0;
    await pumpButton(tester, () => confirmed++);

    final gesture = await tester.startGesture(tester.getCenter(find.text('Pes Et')));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50)); // uzun basma tanınır
    await tester.pump(const Duration(milliseconds: 400)); // dolum tamamlanır
    await gesture.up();
    await tester.pumpAndSettle();

    expect(confirmed, 1);
  });

  testWidgets('dolmadan bırakılırsa onaylamaz', (tester) async {
    var confirmed = 0;
    await pumpButton(tester, () => confirmed++);

    final gesture = await tester.startGesture(tester.getCenter(find.text('Pes Et')));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 100)); // dolumun yalnızca bir kısmı
    await gesture.up();
    await tester.pumpAndSettle();

    expect(confirmed, 0);
  });

  testWidgets('kısa dokunuş onaylamaz, ipucu gösterir', (tester) async {
    var confirmed = 0;
    await pumpButton(tester, () => confirmed++);

    await tester.tap(find.text('Pes Et'));
    await tester.pump();

    expect(confirmed, 0);
    expect(find.text('Pes etmek için basılı tut'), findsOneWidget);
  });
}

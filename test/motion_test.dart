import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soru_takip_uygulamasi/core/motion.dart';

void main() {
  Future<(bool, Duration)> read(WidgetTester tester, {required bool disabled}) async {
    late (bool, Duration) result;
    await tester.pumpWidget(MediaQuery(
      data: MediaQueryData(disableAnimations: disabled),
      child: Builder(builder: (context) {
        result = (reduceMotion(context), motion(context, const Duration(milliseconds: 300)));
        return const SizedBox();
      }),
    ));
    return result;
  }

  testWidgets('"Animasyonları kaldır" açıksa süre sıfır, kapalıysa verilen süre', (tester) async {
    expect(await read(tester, disabled: true), (true, Duration.zero));
    expect(await read(tester, disabled: false), (false, const Duration(milliseconds: 300)));
  });

  testWidgets('MediaQuery yoksa animasyonlar açık sayılır', (tester) async {
    late Duration duration;
    await tester.pumpWidget(Builder(builder: (context) {
      duration = motion(context, const Duration(milliseconds: 200));
      return const SizedBox();
    }));
    expect(duration, const Duration(milliseconds: 200));
  });
}

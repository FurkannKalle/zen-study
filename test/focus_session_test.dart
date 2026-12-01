import 'package:flutter_test/flutter_test.dart';
import 'package:soru_takip_uygulamasi/services/focus_service.dart';

void main() {
  final start = DateTime(2026, 12, 2, 10, 0, 0);
  final end = start.add(const Duration(minutes: 25));

  FocusSnapshot session({DateTime? leftAt, bool isBreak = false}) =>
      FocusSnapshot(endsAt: end, minutes: 25, subject: 'Matematik', isBreak: isBreak, leftAt: leftAt);

  test('kalan süre bitiş anından hesaplanır ve yukarı yuvarlanır', () {
    expect(secondsLeft(end, start), 25 * 60);
    expect(secondsLeft(end, start.add(const Duration(milliseconds: 300))), 25 * 60); // 24:59.7 -> 25:00
    expect(secondsLeft(end, start.add(const Duration(seconds: 1))), 25 * 60 - 1);
    expect(secondsLeft(end, end), 0);
    expect(secondsLeft(end, end.add(const Duration(minutes: 3))), 0); // ekran kapalıyken bitti
  });

  test('kayıt biçimi geri okunur', () {
    final left = start.add(const Duration(minutes: 5));
    final back = FocusSnapshot.fromJson(session(leftAt: left).toJson());
    expect(back.endsAt, end);
    expect(back.minutes, 25);
    expect(back.subject, 'Matematik');
    expect(back.isBreak, isFalse);
    expect(back.leftAt, left);

    final noLeave = FocusSnapshot.fromJson(session().toJson());
    expect(noLeave.leftAt, isNull);
  });

  group('resolveFocus', () {
    test('süre dolmadıysa ve çıkış yoksa sürüyor (ör. ekran kilitliydi)', () {
      expect(resolveFocus(session(), start.add(const Duration(minutes: 20))), FocusOutcome.running);
    });

    test('ekran kilitliyken süre dolduysa seans tamamlanmış, mola bitmiş sayılır', () {
      final later = end.add(const Duration(minutes: 40));
      expect(resolveFocus(session(), later), FocusOutcome.completed);
      expect(resolveFocus(session(isBreak: true), later), FocusOutcome.breakOver);
    });

    test('başka uygulamada 10 sn ve üstü kalındıysa yarıda kalmış sayılır (zamanlayıcı uyusa bile)', () {
      final left = start.add(const Duration(minutes: 5));
      expect(session(leftAt: left).failsAt, left.add(focusLeaveTolerance));
      expect(resolveFocus(session(leftAt: left), left.add(const Duration(seconds: 10))), FocusOutcome.failed);
      // Saatler sonra dönülse de (süre dolmuş olsa da) sonuç değişmez
      expect(resolveFocus(session(leftAt: left), end.add(const Duration(hours: 2))), FocusOutcome.failed);
    });

    test('10 sn dolmadan dönülürse seans sürer', () {
      final left = start.add(const Duration(minutes: 5));
      expect(resolveFocus(session(leftAt: left), left.add(const Duration(seconds: 9))), FocusOutcome.running);
    });

    test('son 10 saniyede çıkıldıysa seans bitişe yetişir ve tamamlanır', () {
      final left = end.subtract(const Duration(seconds: 4));
      expect(session(leftAt: left).failsAt, isNull);
      expect(resolveFocus(session(leftAt: left), end.add(const Duration(minutes: 1))), FocusOutcome.completed);
    });

    test('molada çıkış cezası yoktur', () {
      final left = start.add(const Duration(minutes: 1));
      final breakSession = session(leftAt: left, isBreak: true);
      expect(breakSession.failsAt, isNull);
      expect(resolveFocus(breakSession, left.add(const Duration(minutes: 2))), FocusOutcome.running);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:soru_takip_uygulamasi/services/notification_service.dart';

void main() {
  group('firstReminderTime (hatırlatıcı saat 20:00)', () {
    test('saat gelmediyse ve bugün çalışılmadıysa bugün çalar', () {
      final now = DateTime(2026, 10, 23, 15, 0);
      expect(firstReminderTime(now, 20, 0, studiedToday: false), DateTime(2026, 10, 23, 20, 0));
    });

    test('bugün soru çözüldüyse yarına kayar ("henüz soru çözmedin" demesin)', () {
      final now = DateTime(2026, 10, 23, 15, 0);
      expect(firstReminderTime(now, 20, 0, studiedToday: true), DateTime(2026, 10, 24, 20, 0));
    });

    test('saat geçtiyse yarın çalar', () {
      final now = DateTime(2026, 10, 23, 21, 0);
      expect(firstReminderTime(now, 20, 0, studiedToday: false), DateTime(2026, 10, 24, 20, 0));
    });

    test('tam o dakikadaysa yarına kurulur (geçmişe zamanlama yok)', () {
      final now = DateTime(2026, 10, 23, 20, 0);
      expect(firstReminderTime(now, 20, 0, studiedToday: false), DateTime(2026, 10, 24, 20, 0));
    });

    test('ay ve yıl sonunda doğru güne geçer', () {
      expect(firstReminderTime(DateTime(2026, 10, 31, 22, 0), 20, 0, studiedToday: false), DateTime(2026, 11, 1, 20, 0));
      expect(firstReminderTime(DateTime(2026, 12, 31, 9, 0), 20, 0, studiedToday: true), DateTime(2027, 1, 1, 20, 0));
    });
  });
}

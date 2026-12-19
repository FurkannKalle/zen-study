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

  group('reminderSchedule (her gün için ayrı bildirim)', () {
    // flutter_local_notifications'ın haftalık tekrar kuralı: verilen tarih değil, o haftanın günü ve saatiyle
    // eşleşen en yakın an
    DateTime pluginFireTime(DateTime now, DateTime t) {
      var next = DateTime(now.year, now.month, now.day, t.hour, t.minute);
      while (next.isBefore(now) || next.weekday != t.weekday) {
        next = DateTime(next.year, next.month, next.day + 1, t.hour, t.minute);
      }
      return next;
    }

    List<DateTime> fireTimes(DateTime now, {required bool studiedToday}) => [
          for (final day in reminderSchedule(now, 20, 0, studiedToday: studiedToday))
            day.weekly ? pluginFireTime(now, day.time) : day.time,
        ];
    List<DateTime> sevenDaysFrom(int day) => [for (var i = 0; i < 7; i++) DateTime(2026, 12, day + i, 20, 0)];

    test('bugün soru çözüldüyse bugün çalmaz, yarından başlayarak 7 gün çalar', () {
      expect(fireTimes(DateTime(2026, 12, 20, 15, 0), studiedToday: true), sevenDaysFrom(21));
    });

    test('bugün çalışılmadıysa bugünden başlar', () {
      expect(fireTimes(DateTime(2026, 12, 20, 15, 0), studiedToday: false), sevenDaysFrom(20));
    });

    test('saat geçtiyse yarından başlar ve bütün günler haftalık tekrarlanır', () {
      for (final studied in [true, false]) {
        final now = DateTime(2026, 12, 20, 21, 0);
        expect(fireTimes(now, studiedToday: studied), sevenDaysFrom(21));
        expect(reminderSchedule(now, 20, 0, studiedToday: studied).every((day) => day.weekly), isTrue);
      }
    });
  });

  test('yurt dışındaki telefonların saat dilimleri bulunur (Türkiye saatine düşmez)', () {
    for (final name in ['Europe/Istanbul', 'Europe/Berlin', 'Europe/Amsterdam', 'Europe/Stockholm',
        'Europe/Copenhagen', 'Europe/Oslo', 'Europe/Skopje', 'Europe/Sarajevo', 'Asia/Kuwait', 'GMT']) {
      expect(timeZoneLocation(name).name, name);
    }
  });
}

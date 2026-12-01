import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// Yerel ay/gün adları: intl tarih verisi yüklenmeden de (testlerde) çalışsın
const List<String> _monthNames = [
  'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
  'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
];
const List<String> _weekdayShort = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];

/// Renk basamağı: 0 = çalışılmadı, 1: 1–29 dk, 2: 30–59 dk, 3: 60–119 dk, 4: 120 dk ve üstü
/// (tek pomodoro açık ton, dört pomodoro en koyu ton)
int focusLevel(int minutes) {
  if (minutes <= 0) return 0;
  if (minutes < 30) return 1;
  if (minutes < 60) return 2;
  if (minutes < 120) return 3;
  return 4;
}

/// "45 dk", "2 sa", "8 sa 30 dk"
String formatFocusDuration(int minutes) {
  if (minutes < 60) return '$minutes dk';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours sa' : '$hours sa $rest dk';
}

/// Aylık çalışma takvimi: her gün o günkü odak süresine göre koyulaşır.
/// Önceki aylara, en eski seansın ayına kadar geri gidilebilir.
class StudyCalendar extends StatefulWidget {
  final Map<DateTime, int> minutesByDay;
  final DateTime? now; // testler için sabit "bugün"

  const StudyCalendar({super.key, required this.minutesByDay, this.now});

  @override
  State<StudyCalendar> createState() => _StudyCalendarState();
}

class _StudyCalendarState extends State<StudyCalendar> {
  static const List<double> _levelAlpha = [0, 0.25, 0.45, 0.7, 1.0];

  late DateTime _month; // gösterilen ayın 1'i
  DateTime? _selected;

  DateTime get _now => widget.now ?? DateTime.now();
  DateTime get _currentMonth => DateTime(_now.year, _now.month);

  @override
  void initState() {
    super.initState();
    _month = _currentMonth;
  }

  DateTime get _firstMonth {
    var first = _currentMonth;
    for (final day in widget.minutesByDay.keys) {
      final month = DateTime(day.year, day.month);
      if (month.isBefore(first)) first = month;
    }
    return first;
  }

  void _shiftMonth(int delta) {
    HapticFeedback.selectionClick();
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
      _selected = null;
    });
  }

  Color _levelColor(BuildContext context, int level) {
    final colorScheme = Theme.of(context).colorScheme;
    if (level == 0) return colorScheme.onSurface.withValues(alpha: 0.06);
    return colorScheme.primary.withValues(alpha: _levelAlpha[level]);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final onSurface = colorScheme.onSurface;
    final today = DateTime(_now.year, _now.month, _now.day);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leadingBlanks = DateTime(_month.year, _month.month, 1).weekday - 1; // hafta pazartesi başlar
    final rowCount = ((leadingBlanks + daysInMonth) / 7).ceil();

    var activeDays = 0;
    var monthTotal = 0;
    for (var d = 1; d <= daysInMonth; d++) {
      final minutes = widget.minutesByDay[DateTime(_month.year, _month.month, d)] ?? 0;
      if (minutes > 0) {
        activeDays++;
        monthTotal += minutes;
      }
    }

    final String info;
    if (_selected != null) {
      final minutes = widget.minutesByDay[_selected] ?? 0;
      final dayLabel = '${_selected!.day} ${_monthNames[_selected!.month - 1]}';
      info = minutes > 0 ? '$dayLabel · ${formatFocusDuration(minutes)} odak' : '$dayLabel · odak yok';
    } else {
      info = activeDays > 0
          ? 'Bu ayda $activeDays gün çalıştın, toplam ${formatFocusDuration(monthTotal)}.'
          : 'Bu ayda kayıtlı odak seansı yok.';
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Çalışma Takvimi',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: onSurface),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(
                tooltip: 'Önceki ay',
                icon: const Icon(Icons.chevron_left),
                onPressed: _month.isAfter(_firstMonth) ? () => _shiftMonth(-1) : null,
              ),
              Expanded(
                child: Text(
                  '${_monthNames[_month.month - 1]} ${_month.year}',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: onSurface),
                ),
              ),
              IconButton(
                tooltip: 'Sonraki ay',
                icon: const Icon(Icons.chevron_right),
                onPressed: _month.isBefore(_currentMonth) ? () => _shiftMonth(1) : null,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              for (final name in _weekdayShort)
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      name,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: onSurface.withValues(alpha: 0.65)),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var row = 0; row < rowCount; row++)
            Row(
              children: [
                for (var col = 0; col < 7; col++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: _buildDay(context, row * 7 + col - leadingBlanks + 1, daysInMonth, today),
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 10),
          // Renk açıklaması
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text('Az', style: TextStyle(fontSize: 12, color: onSurface.withValues(alpha: 0.7))),
              const SizedBox(width: 6),
              for (var level = 0; level <= 4; level++)
                Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(color: _levelColor(context, level), borderRadius: BorderRadius.circular(3)),
                ),
              const SizedBox(width: 6),
              Text('Çok', style: TextStyle(fontSize: 12, color: onSurface.withValues(alpha: 0.7))),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            info,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: onSurface.withValues(alpha: 0.8),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDay(BuildContext context, int dayNumber, int daysInMonth, DateTime today) {
    if (dayNumber < 1 || dayNumber > daysInMonth) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    final day = DateTime(_month.year, _month.month, dayNumber);
    final minutes = widget.minutesByDay[day] ?? 0;
    final level = focusLevel(minutes);
    final isToday = day == today;
    final isFuture = day.isAfter(today);
    final isSelected = day == _selected;

    final Color textColor = level >= 3
        ? colorScheme.onPrimary
        : colorScheme.onSurface.withValues(alpha: isFuture ? 0.35 : 0.8);

    return Semantics(
      button: !isFuture,
      label: '$dayNumber ${_monthNames[day.month - 1]}, ${minutes > 0 ? '${formatFocusDuration(minutes)} odak' : 'odak yok'}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: isFuture
            ? null
            : () {
                HapticFeedback.selectionClick();
                setState(() => _selected = isSelected ? null : day);
              },
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _levelColor(context, level),
            borderRadius: BorderRadius.circular(8),
            border: isSelected
                ? Border.all(color: colorScheme.onSurface, width: 2)
                : (isToday ? Border.all(color: colorScheme.primary, width: 1.5) : null),
          ),
          child: Padding(
            padding: const EdgeInsets.all(2),
            // Büyük yazı boyutunda küçük kutuya sığsın
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$dayNumber',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isToday ? FontWeight.bold : FontWeight.w500,
                  color: textColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

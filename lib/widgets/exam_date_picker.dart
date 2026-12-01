import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/question_provider.dart';

/// "Diğer" sınavı için tarih seçtirir ve kaydeder (Ayarlar ve sınav seçimi).
/// Seçilirse true, vazgeçilirse false döner.
Future<bool> pickCustomExamDate(BuildContext context, {String cancelText = 'Vazgeç'}) async {
  final provider = context.read<QuestionProvider>();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final current = provider.customExamDate;
  final picked = await showDatePicker(
    context: context,
    initialDate: current != null && !current.isBefore(today) ? current : today.add(const Duration(days: 30)),
    firstDate: today,
    lastDate: DateTime(today.year + 3, 12, 31),
    // Varsayılan metinler "siz" diliyle; elle yazma modu da kapalı (onun metinleri de öyle)
    initialEntryMode: DatePickerEntryMode.calendarOnly,
    helpText: 'Sınav tarihini seç',
    cancelText: cancelText,
    confirmText: 'Kaydet',
  );
  if (picked == null) return false;
  await provider.saveCustomExamDate(picked);
  return true;
}

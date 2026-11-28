import 'package:kosher_dart/kosher_dart.dart';
import 'package:kol_hashiurim/utils/file_name_sanitizer.dart';

const _weekdayNames = <int, String>{
  1: 'ראשון',
  2: 'שני',
  3: 'שלישי',
  4: 'רביעי',
  5: 'חמישי',
  6: 'שישי',
  7: 'שבת',
};

/// Hebrew weekday name for [date] (e.g. "רביעי").
String hebrewWeekdayName(JewishDate date) =>
    _weekdayNames[date.getDayOfWeek()] ?? '';

/// Builds "NN - <hebrew date> - <weekday> - <topic>.<ext>".
/// The rabbi name is intentionally not part of the name: files are already
/// stored in the rabbi's folder. [number] may be null for previews ("XX").
String buildLessonFileName({
  required int? number,
  required JewishDate date,
  required String topic,
  required String extension,
}) {
  final formatter = HebrewDateFormatter()
    ..hebrewFormat = true
    ..useGershGershayim = false;
  final dateStr = formatter.format(date).replaceAll("'", "\u05f3");
  final numberStr = number == null ? 'XX' : number.toString().padLeft(2, '0');
  final cleanTopic = topic.trim().replaceAll(RegExp(r'[\\/*?:"><|]'), '');
  final parts = <String>[
    numberStr,
    dateStr,
    hebrewWeekdayName(date),
    if (cleanTopic.isNotEmpty) cleanTopic,
  ].where((s) => s.isNotEmpty).join(' - ');
  return sanitizeFileName('$parts$extension', fallback: '\u05e9\u05d9\u05e2\u05d5\u05e8$extension');
}

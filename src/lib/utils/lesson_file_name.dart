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

/// Builds the file name exactly as the forum post specifies: lesson number
/// followed by a hyphen, then Hebrew day, Hebrew month, weekday and the topic
/// with its part, separated by spaces. Example:
/// "33- טז סיון רביעי סוגית חקק חלק ד.mp3". No rabbi name, no year.
/// [number] may be null for previews ("XX").
String buildLessonFileName({
  required int? number,
  required JewishDate date,
  required String topic,
  required String extension,
}) {
  final formatter = HebrewDateFormatter()
    ..hebrewFormat = true
    ..useGershGershayim = false;
  final day = formatter.formatHebrewNumber(date.getJewishDayOfMonth());
  final month = formatter.formatMonth(date);
  final numberStr = number == null ? 'XX' : number.toString().padLeft(2, '0');
  final cleanTopic = topic.trim().replaceAll(RegExp(r'[\\/*?:"><|]'), '');
  final rest = <String>[
    day,
    month,
    hebrewWeekdayName(date),
    if (cleanTopic.isNotEmpty) cleanTopic,
  ].where((s) => s.isNotEmpty).join(' ');
  return sanitizeFileName(
    '$numberStr- $rest$extension',
    fallback: '\u05e9\u05d9\u05e2\u05d5\u05e8$extension',
  );
}

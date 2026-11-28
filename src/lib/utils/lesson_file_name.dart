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

const _hebrewUnits = ['', 'א', 'ב', 'ג', 'ד', 'ה', 'ו', 'ז', 'ח', 'ט'];

/// Hebrew numeral for a day of the month (1-30) without quote marks:
/// 15 is "טו", 16 is "טז", 30 is "ל".
String _hebrewDayNumber(int day) {
  if (day == 15) return 'טו';
  if (day == 16) return 'טז';
  final tens = day ~/ 10;
  final units = day % 10;
  final tensStr = tens == 3 ? 'ל' : (tens == 2 ? 'כ' : (tens == 1 ? 'י' : ''));
  return '$tensStr${_hebrewUnits[units]}';
}

/// Hebrew month name in the plain spelling used in the post ("סיון").
String _hebrewMonthName(JewishDate date) {
  final month = date.getJewishMonth();
  final leap = date.isJewishLeapYear();
  switch (month) {
    case JewishDate.NISSAN:
      return 'ניסן';
    case JewishDate.IYAR:
      return 'אייר';
    case JewishDate.SIVAN:
      return 'סיון';
    case JewishDate.TAMMUZ:
      return 'תמוז';
    case JewishDate.AV:
      return 'אב';
    case JewishDate.ELUL:
      return 'אלול';
    case JewishDate.TISHREI:
      return 'תשרי';
    case JewishDate.CHESHVAN:
      return 'חשון';
    case JewishDate.KISLEV:
      return 'כסלו';
    case JewishDate.TEVES:
      return 'טבת';
    case JewishDate.SHEVAT:
      return 'שבט';
    case JewishDate.ADAR:
      return leap ? 'אדר א' : 'אדר';
    case JewishDate.ADAR_II:
      return 'אדר ב';
    default:
      return '';
  }
}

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
  final day = _hebrewDayNumber(date.getJewishDayOfMonth());
  final month = _hebrewMonthName(date);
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

/// Hebrew day of the month as used in file names (e.g. "טז").
String hebrewDayText(JewishDate date) =>
    _hebrewDayNumber(date.getJewishDayOfMonth());

/// Hebrew month name as used in file names (e.g. "סיון").
String hebrewMonthText(JewishDate date) => _hebrewMonthName(date);

import 'package:flutter_test/flutter_test.dart';
import 'package:kosher_dart/kosher_dart.dart';
import 'package:kol_hashiurim/utils/lesson_file_name.dart';

void main() {
  test('matches the post example: number-, day month weekday topic', () {
    // 16 Sivan 5786 is a Tuesday or Wednesday depending on the year, so the
    // weekday word is taken from the same helper.
    final date = JewishDate()..setJewishDate(5786, JewishDate.SIVAN, 16);
    final name = buildLessonFileName(
      number: 33,
      date: date,
      topic: 'סוגית חקק חלק ד',
      extension: '.mp3',
    );
    expect(
      name,
      '33- טז סיון ${hebrewWeekdayName(date)} סוגית חקק חלק ד.mp3',
    );
  });

  test('preview uses XX and skips empty topic', () {
    final date = JewishDate()..setJewishDate(5786, JewishDate.SIVAN, 16);
    final name = buildLessonFileName(
      number: null,
      date: date,
      topic: '  ',
      extension: '.wav',
    );
    expect(name, 'XX- טז סיון ${hebrewWeekdayName(date)}.wav');
  });
}

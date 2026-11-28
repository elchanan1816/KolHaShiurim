import 'package:flutter_test/flutter_test.dart';
import 'package:kosher_dart/kosher_dart.dart';
import 'package:kol_hashiurim/utils/lesson_file_name.dart';

void main() {
  test('lesson file name has number, date, weekday and topic but no rabbi', () {
    final date = JewishDate()..setJewishDate(5786, JewishDate.SIVAN, 16);
    final name = buildLessonFileName(
      number: 33,
      date: date,
      topic: 'סוגית חקק חלק ד',
      extension: '.mp3',
    );
    expect(name.startsWith('33 - '), isTrue);
    expect(name.endsWith(' - סוגית חקק חלק ד.mp3'), isTrue);
    expect(name.contains(hebrewWeekdayName(date)), isTrue);
  });

  test('preview uses XX and skips empty topic', () {
    final date = JewishDate();
    final name = buildLessonFileName(
      number: null,
      date: date,
      topic: '  ',
      extension: '.wav',
    );
    expect(name.startsWith('XX - '), isTrue);
    expect(name.endsWith('.wav'), isTrue);
    expect(name.contains(' -  '), isFalse);
  });
}

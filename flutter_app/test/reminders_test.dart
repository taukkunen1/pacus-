import 'package:flutter_test/flutter_test.dart';
import 'package:pacus_flutter/screens/reminders.dart';

void main() {
  final start = DateTime(2026,12,22,8);
  test('One reminder per day with a five-minute window', () {
    final r = PersonalReminder('Mochila',480,calendarDay(start));
    expect(r.due(start), isTrue);
    expect(r.due(start.add(const Duration(minutes: 5))), isFalse);
    r.lastShown = calendarDay(start);
    expect(r.due(start), isFalse);
    expect(r.due(start.add(const Duration(days: 1))), isTrue);
  });

  test('Only explicit early reports on distinct days reduce frequency', () {
    final r = PersonalReminder('Mochila',480,calendarDay(start));
    expect(r.remember(start), isFalse);
    for (var n = 1; n <= 9; n++) {
      final day = start.add(Duration(days: n * 2));
      final early = day.subtract(const Duration(minutes: 5));
      expect(r.remember(early), isTrue);
      expect(r.remember(early), isFalse);
      expect(r.due(day), isFalse);
      expect(r.interval, n == 9 ? 0 : 1 + n ~/ 3);
      if (n == 3 || n == 6) {
        expect(r.due(day.add(const Duration(days: 1))), isFalse);
        expect(r.due(day.add(Duration(days: r.interval))), isTrue);
      }
    }
    expect(PersonalReminder.read(r.toJson()).interval, 0);
  });

  test('Fixed schedule stays daily', () {
    final r = PersonalReminder('Mochila',480,calendarDay(start))..adaptive = false;
    for (var i=0; i<12; i++) {
      r.remember(start.add(Duration(days: i)).subtract(const Duration(minutes: 2)));
    }
    expect(r.count, 0);
    expect(r.interval, 1);
  });
}

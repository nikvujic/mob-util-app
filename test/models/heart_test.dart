import 'package:flutter_test/flutter_test.dart';
import 'package:the_app/models/heart.dart';

/// Measurements (`docs/HEART_SPEC.md`): their bands, rounding, order and
/// averages.
void main() {
  test('blood pressure bands: AHA/ACC, the worse number decides', () {
    for (final (upper, lower, band) in [
      (89, 65, PressureBand.low),
      (100, 59, PressureBand.low),
      (90, 60, PressureBand.normal),
      (119, 79, PressureBand.normal),
      (120, 79, PressureBand.elevated),
      (129, 79, PressureBand.elevated),
      (119, 80, PressureBand.stage1),
      (130, 70, PressureBand.stage1),
      (139, 89, PressureBand.stage1),
      (140, 70, PressureBand.stage2),
      (110, 90, PressureBand.stage2),
      // One low, one above normal: the higher band.
      (125, 55, PressureBand.elevated),
      (150, 50, PressureBand.stage2),
      (88, 82, PressureBand.stage1),
    ]) {
      expect(PressureBand.of(upper, lower), band, reason: '$upper/$lower');
    }
    expect(HeartReading.veryHigh(180, 120), isFalse);
    expect(HeartReading.veryHigh(181, 80), isTrue);
    expect(HeartReading.veryHigh(150, 121), isTrue);
  });

  test('pulse bands', () {
    expect([
      for (final p in [49, 50, 100, 101, 120, 121]) PulseBand.of(p)
    ], [
      PulseBand.low,
      PulseBand.normal,
      PulseBand.normal,
      PulseBand.raised,
      PulseBand.raised,
      PulseBand.high,
    ]);
  });

  test('to the nearest half hour, halfway up, past midnight too', () {
    DateTime round(int h, int m) =>
        HeartReading.roundToHalfHour(DateTime(2026, 12, 31, h, m));
    expect(round(13, 13), DateTime(2026, 12, 31, 13));
    expect(round(13, 14), DateTime(2026, 12, 31, 13));
    expect(round(13, 15), DateTime(2026, 12, 31, 13, 30));
    expect(round(13, 20), DateTime(2026, 12, 31, 13, 30));
    expect(round(15, 36), DateTime(2026, 12, 31, 15, 30));
    expect(round(15, 45), DateTime(2026, 12, 31, 16));
    expect(round(23, 50), DateTime(2027));
    expect(round(9, 30), DateTime(2026, 12, 31, 9, 30));
  });

  HeartReading at(String id, DateTime at,
          {int? upper, int? lower, int? pulse, bool palpitations = false}) =>
      HeartReading(
          id: id,
          at: at,
          upper: upper,
          lower: lower,
          pulse: pulse,
          palpitations: palpitations);

  test('newest first, by day; the latest of each may differ', () {
    final book = HeartBook([
      at('a', DateTime(2026, 12, 20, 8), upper: 120, lower: 70),
      at('c', DateTime(2026, 12, 22, 9), pulse: 70),
      at('b', DateTime(2026, 12, 22, 7), pulse: 60),
    ]);
    expect(book.readings.map((r) => r.id), ['c', 'b', 'a']);
    expect(book.days.map((d) => (d.$1, d.$2.length)),
        [(DateTime(2026, 12, 22), 2), (DateTime(2026, 12, 20), 1)]);
    expect(book.latestPressure!.id, 'a');
    expect(book.latestPulse!.id, 'c');
  });

  test('the last 7 days: today and the six before, only what was measured', () {
    final book = HeartBook([
      at('old', DateTime(2026, 12, 17, 23, 59),
          upper: 200, lower: 100, pulse: 150, palpitations: true),
      at('a', DateTime(2026, 12, 18), upper: 120, lower: 80),
      at('b', DateTime(2026, 12, 24, 9),
          upper: 131, lower: 81, pulse: 70, palpitations: true),
      at('c', DateTime(2026, 12, 24, 10), pulse: 61),
    ]);
    final week = book.lastDays(7, DateTime(2026, 12, 24, 12));
    expect((week.count, week.upper, week.lower, week.pulse, week.palpitations),
        (3, 126, 81, 66, 1));
    final none = book.lastDays(7, DateTime(2027, 3, 1));
    expect((none.count, none.upper, none.pulse), (0, null, null));
  });
}

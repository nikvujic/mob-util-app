import 'package:flutter_test/flutter_test.dart';
import 'package:the_app/models/heart.dart';
import 'package:the_app/models/heart_stats.dart';

/// The Heart page's stats: what the graph and the numbers are made of.
void main() {
  final today = DateTime(2026, 12, 24, 13);
  var id = 0;
  HeartReading bp(DateTime at, int upper, int lower) =>
      HeartReading(id: '${id++}', at: at, upper: upper, lower: lower);
  HeartReading beat(DateTime at, int pulse) =>
      HeartReading(id: '${id++}', at: at, pulse: pulse);
  HeartStats of(List<HeartReading> readings, HeartRange range,
          [HeartKind kind = HeartKind.pulse]) =>
      HeartStats(HeartBook(readings), kind: kind, range: range, today: today);

  test('a time: its days, today the last, and only its kind', () {
    final stats = of([
      beat(DateTime(2026, 12, 17, 23, 59), 200),
      beat(DateTime(2026, 12, 18), 60),
      bp(DateTime(2026, 12, 20), 120, 80),
      beat(DateTime(2026, 12, 24, 12), 70),
    ], HeartRange.week);
    expect(stats.start, DateTime(2026, 12, 18));
    expect(stats.step, HeartStep.each);
    expect([for (final p in stats.points) (p.x, p.value.value)],
        [(0, 60), (6.5, 70)]);
  });

  test('one rounded into tomorrow stays on the graph', () {
    final p =
        of([beat(DateTime(2026, 12, 25), 60)], HeartRange.week).points.single;
    expect(p.x, 7);
  });

  test('all: since the first, a week at least', () {
    expect(of([beat(today, 60)], HeartRange.all).days, 7);
    expect(of([], HeartRange.all).days, 7);
    final stats = of([beat(DateTime(2026, 12, 1, 9), 60)], HeartRange.all);
    expect((stats.start, stats.days), (DateTime(2026, 12), 24));
  });

  test('longer times average by day, week, month', () {
    final readings = [
      beat(DateTime(2026, 12, 14, 9), 60), // Monday
      beat(DateTime(2026, 12, 14, 21), 70),
      beat(DateTime(2026, 12, 20, 9), 80), // that Sunday
      beat(DateTime(2026, 12, 21, 9), 90),
    ];
    List<(DateTime, int, int)> points(HeartStats s) =>
        [for (final p in s.points) (p.at, p.value.value, p.count)];
    expect(points(of(readings, HeartRange.quarter)), [
      (DateTime(2026, 12, 14), 65, 2),
      (DateTime(2026, 12, 20), 80, 1),
      (DateTime(2026, 12, 21), 90, 1),
    ]);
    expect(points(of(readings, HeartRange.year)), [
      (DateTime(2026, 12, 14), 70, 3),
      (DateTime(2026, 12, 21), 90, 1),
    ]);
    final long =
        of([beat(DateTime(2023, 5, 9), 50), ...readings], HeartRange.all);
    expect(long.step, HeartStep.month);
    expect(points(long), [
      (DateTime(2023, 5), 50, 1),
      (DateTime(2026, 12), 75, 4),
    ]);
    for (final p in long.points) {
      expect(p.x, inInclusiveRange(0, long.days));
    }
  });

  test('the numbers: average, extremes, morning and evening, shares', () {
    final stats = of([
      bp(DateTime(2026, 12, 24, 11, 59), 118, 76),
      bp(DateTime(2026, 12, 24, 12), 118, 70),
      bp(DateTime(2026, 12, 23, 17, 59), 134, 70),
      bp(DateTime(2026, 12, 23, 18), 142, 88),
    ], HeartRange.month, HeartKind.pressure);
    expect(stats.average, const HeartValue(128, 76));
    expect(stats.lowest, const HeartValue(118, 70));
    expect(stats.highest, const HeartValue(142, 88));
    expect(stats.morning, const HeartValue(118, 76));
    expect(stats.evening, const HeartValue(142, 88));
    expect([for (final s in stats.shares) s.count], [0, 2, 0, 1, 1]);
  });
}

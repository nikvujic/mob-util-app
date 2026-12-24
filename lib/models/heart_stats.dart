import 'package:the_app/models/heart.dart';

/// What the Heart page's stats show: blood pressure or pulse.
enum HeartKind {
  pressure('Blood pressure', 'mmHg'),
  pulse('Pulse', 'bpm');

  const HeartKind(this.label, this.unit);

  final String label;
  final String unit;

  bool isIn(HeartReading r) => switch (this) {
        pressure => r.hasPressure,
        pulse => r.pulse != null,
      };

  /// How [r] stands (null: not measured in it).
  HeartLevel? levelOf(HeartReading r) => switch (this) {
        pressure => r.pressureBand?.level,
        pulse => r.pulseBand?.level,
      };

  /// The worst of [readings] (null: not measured in any).
  HeartLevel? worstOf(Iterable<HeartReading> readings) {
    HeartLevel? worst;
    for (final r in readings) {
      final level = levelOf(r);
      if (level != null && (worst == null || level.index > worst.index)) {
        worst = level;
      }
    }
    return worst;
  }

  /// Its bands' names, from lowest to highest.
  List<({String label, HeartLevel level})> get bands => switch (this) {
        pressure => [
            for (final b in PressureBand.values)
              (label: b.label, level: b.level),
          ],
        pulse => [
            for (final b in PulseBand.values) (label: b.label, level: b.level),
          ],
      };
}

/// How far back the graph and the numbers go, today among the days.
enum HeartRange {
  week('7 days', 7),
  month('30 days', 30),
  quarter('3 months', 91),
  year('Year', 365),
  all('All', null);

  const HeartRange(this.label, this.days);

  final String label;

  /// Null: since the first measurement.
  final int? days;
}

/// What a point of the graph stands for: a measurement, or the average of
/// a day, a week (from Monday) or a month.
enum HeartStep { each, day, week, month }

/// A blood pressure ([lower] too) or a pulse ([value] only).
class HeartValue {
  /// The upper number, or the pulse.
  final int value;
  final int? lower;

  const HeartValue(this.value, [this.lower]);

  String get text => lower == null ? '$value' : '$value/$lower';

  ({String label, HeartLevel level}) get band {
    if (lower case final lower?) {
      final b = PressureBand.of(value, lower);
      return (label: b.label, level: b.level);
    }
    final b = PulseBand.of(value);
    return (label: b.label, level: b.level);
  }

  @override
  bool operator ==(Object other) =>
      other is HeartValue && other.value == value && other.lower == lower;

  @override
  int get hashCode => Object.hash(value, lower);

  @override
  String toString() => text;
}

/// A point of the graph: [value], [x] days from the graph's start.
typedef HeartPoint = ({
  double x,

  /// When it was measured, or the first day it averages.
  DateTime at,
  HeartValue value,

  /// How many measurements it averages.
  int count,
});

/// One [kind] of measurement over [range], up to [today]: what the graph
/// draws and the numbers under it.
class HeartStats {
  final HeartKind kind;

  /// The graph's first day, and how many it covers.
  final DateTime start;
  final int days;

  /// Those with this kind, newest first.
  final List<HeartReading> readings;

  const HeartStats._(this.kind, this.start, this.days, this.readings);

  factory HeartStats(
    HeartBook book, {
    required HeartKind kind,
    required HeartRange range,
    required DateTime today,
  }) {
    final own = [
      for (final r in book.readings)
        if (kind.isIn(r)) r,
    ];
    // All of them: a week at least, so one alone isn't a graph of a day.
    final since = own.isEmpty ? 0 : _dayNumber(today) - _dayNumber(own.last.at);
    final days = range.days ?? (since < 6 ? 7 : since + 1);
    final start = DateTime(today.year, today.month, today.day - days + 1);
    return HeartStats._(kind, start, days, [
      for (final r in own)
        if (!r.at.isBefore(start)) r,
    ]);
  }

  bool get isEmpty => readings.isEmpty;

  HeartStep get step => days <= 31
      ? HeartStep.each
      : days <= 100
          ? HeartStep.day
          : days <= 730
              ? HeartStep.week
              : HeartStep.month;

  /// Oldest first.
  List<HeartPoint> get points {
    final groups = <DateTime, List<HeartReading>>{};
    final points = <HeartPoint>[];
    for (final r in readings.reversed) {
      final at = r.at;
      if (step == HeartStep.each) {
        points.add((
          x: _within(_dayNumber(at) -
              _dayNumber(start) +
              (at.hour * 60 + at.minute) / (24 * 60)),
          at: at,
          value: _valueOf(r),
          count: 1,
        ));
        continue;
      }
      final first = switch (step) {
        HeartStep.week => DateTime(at.year, at.month, at.day - at.weekday + 1),
        HeartStep.month => DateTime(at.year, at.month),
        _ => DateTime(at.year, at.month, at.day),
      };
      (groups[first] ??= []).add(r);
    }
    for (final MapEntry(key: first, value: own) in groups.entries) {
      final length = switch (step) {
        HeartStep.week => 7,
        HeartStep.month => DateTime(first.year, first.month + 1, 0).day,
        _ => 1,
      };
      points.add((
        x: _within(_dayNumber(first) - _dayNumber(start) + length / 2),
        at: first,
        value: _average(own)!,
        count: own.length,
      ));
    }
    return points;
  }

  HeartValue? get average => _average(readings);

  /// By the upper number, then the lower (or by the pulse).
  HeartValue? get lowest => _pick(-1);
  HeartValue? get highest => _pick(1);

  /// Before 12:00, and from 18:00.
  HeartValue? get morning => _average(readings.where((r) => r.at.hour < 12));
  HeartValue? get evening => _average(readings.where((r) => r.at.hour >= 18));

  /// How many measurements are in each of the [kind]'s bands (those with
  /// none too), from lowest to highest.
  List<({String label, HeartLevel level, int count})> get shares => [
        for (final band in kind.bands)
          (
            label: band.label,
            level: band.level,
            count: readings.where((r) => kind.levelOf(r) == band.level).length,
          ),
      ];

  HeartValue _valueOf(HeartReading r) => switch (kind) {
        HeartKind.pressure => HeartValue(r.upper!, r.lower),
        HeartKind.pulse => HeartValue(r.pulse!),
      };

  HeartValue? _average(Iterable<HeartReading> own) {
    if (own.isEmpty) return null;
    final values = own.map(_valueOf).toList();
    int mean(int Function(HeartValue) of) =>
        (values.fold(0, (sum, v) => sum + of(v)) / values.length).round();
    return HeartValue(
      mean((v) => v.value),
      kind == HeartKind.pressure ? mean((v) => v.lower!) : null,
    );
  }

  HeartValue? _pick(int sign) => isEmpty
      ? null
      : readings.map(_valueOf).reduce((a, b) {
          final by = a.value != b.value
              ? a.value - b.value
              : (a.lower ?? 0) - (b.lower ?? 0);
          return by * sign >= 0 ? a : b;
        });

  double _within(double x) => x.clamp(0, days).toDouble();

  static int _dayNumber(DateTime d) =>
      DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;
}

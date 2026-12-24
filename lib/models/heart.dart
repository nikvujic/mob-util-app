/// How far a measurement is from good, whatever was measured, for its
/// colour: from best to worst.
enum HeartLevel {
  normal('Normal'),
  low('Low'),
  elevated('Elevated'),
  raised('Raised'),
  high('High');

  const HeartLevel(this.label);

  final String label;
}

/// How a blood pressure stands: the AHA/ACC bands, and low
/// (`docs/HEART_SPEC.md`). From lowest to highest.
enum PressureBand {
  low('Low', HeartLevel.low),
  normal('Normal', HeartLevel.normal),
  elevated('Elevated', HeartLevel.elevated),
  stage1('High, stage 1', HeartLevel.raised),
  stage2('High, stage 2', HeartLevel.high);

  const PressureBand(this.label, this.level);

  final String label;
  final HeartLevel level;

  /// The band of [upper] over [lower]: the worse of the two numbers
  /// decides; low only if neither is above normal.
  static PressureBand of(int upper, int lower) {
    if (upper >= 140 || lower >= 90) return stage2;
    if (upper >= 130 || lower >= 80) return stage1;
    if (upper >= 120) return elevated;
    if (upper < 90 || lower < 60) return low;
    return normal;
  }
}

/// How a pulse at rest stands.
enum PulseBand {
  low('Low', HeartLevel.low),
  normal('Normal', HeartLevel.normal),
  raised('Raised', HeartLevel.raised),
  high('High', HeartLevel.high);

  const PulseBand(this.label, this.level);

  final String label;
  final HeartLevel level;

  static PulseBand of(int pulse) => pulse < 50
      ? low
      : pulse <= 100
          ? normal
          : pulse <= 120
              ? raised
              : high;
}

/// One measurement: blood pressure (both numbers), pulse, or both, with
/// when it was taken, whether palpitations were felt, and a note.
class HeartReading {
  final String id;

  /// The local date and time, as read on the clock, to the minute.
  final DateTime at;

  /// mmHg; both or neither.
  final int? upper;
  final int? lower;

  /// Beats a minute.
  final int? pulse;
  final bool palpitations;
  final String note;

  /// What's accepted, inclusive.
  static const upperMin = 50, upperMax = 300;
  static const lowerMin = 20, lowerMax = 200;
  static const pulseMin = 20, pulseMax = 300;

  HeartReading({
    required this.id,
    required DateTime at,
    this.upper,
    this.lower,
    this.pulse,
    this.palpitations = false,
    this.note = '',
  })  : assert((upper == null) == (lower == null)),
        assert(upper != null || pulse != null),
        at = DateTime(at.year, at.month, at.day, at.hour, at.minute);

  bool get hasPressure => upper != null;

  /// Null without a blood pressure.
  PressureBand? get pressureBand =>
      hasPressure ? PressureBand.of(upper!, lower!) : null;

  /// Null without a pulse.
  PulseBand? get pulseBand => pulse == null ? null : PulseBand.of(pulse!);

  /// The worse of its blood pressure's and its pulse's.
  HeartLevel get level {
    final a = pressureBand?.level ?? HeartLevel.normal;
    final b = pulseBand?.level ?? HeartLevel.normal;
    return a.index >= b.index ? a : b;
  }

  /// Over 180 or over 120: to be measured again, and acted on if it stays.
  bool get isVeryHigh => hasPressure && veryHigh(upper!, lower!);

  static bool veryHigh(int upper, int lower) => upper > 180 || lower > 120;

  /// [time] to the nearest half hour, halfway up (into the next day late
  /// at night).
  static DateTime roundToHalfHour(DateTime time) {
    final minutes = time.hour * 60 + time.minute;
    return DateTime(
        time.year, time.month, time.day, 0, (minutes + 15) ~/ 30 * 30);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'at': at.toIso8601String(),
        if (upper != null) 'systolic': upper,
        if (lower != null) 'diastolic': lower,
        if (pulse != null) 'pulse': pulse,
        if (palpitations) 'palpitations': true,
        if (note.isNotEmpty) 'note': note,
      };

  /// Throws [FormatException] for one with no numbers.
  factory HeartReading.fromJson(Map<String, dynamic> json) {
    final upper = (json['systolic'] as num?)?.toInt();
    final lower = (json['diastolic'] as num?)?.toInt();
    final pulse = (json['pulse'] as num?)?.toInt();
    if ((upper == null) != (lower == null) ||
        (upper == null && pulse == null)) {
      throw const FormatException('A measurement without its numbers');
    }
    return HeartReading(
      id: json['id'] as String,
      at: DateTime.parse(json['at'] as String),
      upper: upper,
      lower: lower,
      pulse: pulse,
      palpitations: json['palpitations'] as bool? ?? false,
      note: json['note'] as String? ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HeartReading &&
      other.id == id &&
      other.at == at &&
      other.upper == upper &&
      other.lower == lower &&
      other.pulse == pulse &&
      other.palpitations == palpitations &&
      other.note == note;

  @override
  int get hashCode =>
      Object.hash(id, at, upper, lower, pulse, palpitations, note);
}

/// The readings of some days, summed up: the averages of what was
/// measured (null: not at all) and how often palpitations were felt.
typedef HeartSummary = ({
  int count,
  int? upper,
  int? lower,
  int? pulse,
  int palpitations,
});

/// Every measurement, newest first.
class HeartBook {
  final List<HeartReading> readings;

  HeartBook(Iterable<HeartReading> readings)
      : readings = List.unmodifiable([...readings]..sort((a, b) {
            final byTime = b.at.compareTo(a.at);
            return byTime != 0 ? byTime : b.id.compareTo(a.id);
          }));

  static final empty = HeartBook(const []);

  bool get isEmpty => readings.isEmpty;

  HeartReading? byId(String id) =>
      readings.where((r) => r.id == id).firstOrNull;

  HeartReading? get latestPressure =>
      readings.where((r) => r.hasPressure).firstOrNull;

  HeartReading? get latestPulse =>
      readings.where((r) => r.pulse != null).firstOrNull;

  /// The days with measurements, newest first, each with its own (newest
  /// first).
  List<(DateTime, List<HeartReading>)> get days {
    final days = <(DateTime, List<HeartReading>)>[];
    for (final r in readings) {
      final day = DateTime(r.at.year, r.at.month, r.at.day);
      if (days.isEmpty || days.last.$1 != day) days.add((day, []));
      days.last.$2.add(r);
    }
    return days;
  }

  /// The measurements of [day].
  List<HeartReading> on(DateTime day) => _between(
      DateTime(day.year, day.month, day.day),
      DateTime(day.year, day.month, day.day + 1));

  List<HeartReading> _between(DateTime from, DateTime? until) => [
        for (final r in readings)
          if (!r.at.isBefore(from) && (until == null || r.at.isBefore(until)))
            r,
      ];

  /// The last [days] days, [today] among them (and one rounded a little
  /// into tomorrow).
  HeartSummary lastDays(int days, DateTime today) => _summary(
      _between(DateTime(today.year, today.month, today.day - days + 1), null));

  /// The [days] days before [lastDays]'.
  HeartSummary daysBefore(int days, DateTime today) => _summary(_between(
      DateTime(today.year, today.month, today.day - 2 * days + 1),
      DateTime(today.year, today.month, today.day - days + 1)));

  static HeartSummary _summary(List<HeartReading> own) {
    int? average(int? Function(HeartReading) of) {
      final values = [
        for (final r in own)
          if (of(r) case final v?) v,
      ];
      return values.isEmpty
          ? null
          : (values.fold(0, (a, b) => a + b) / values.length).round();
    }

    return (
      count: own.length,
      upper: average((r) => r.upper),
      lower: average((r) => r.lower),
      pulse: average((r) => r.pulse),
      palpitations: own.where((r) => r.palpitations).length,
    );
  }

  Map<String, dynamic> toJson() => {
        'readings': [for (final r in readings) r.toJson()],
      };

  factory HeartBook.fromJson(Map<String, dynamic> json) => HeartBook([
        for (final r in (json['readings'] as List? ?? const []))
          HeartReading.fromJson(r as Map<String, dynamic>),
      ]);
}

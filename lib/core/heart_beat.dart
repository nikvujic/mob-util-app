import 'dart:math' as math;

/// How swollen a beating heart is, 0 to 1, at [phase] of its beat (0 to
/// 1): a strong beat, a weaker one right after, then rest.
double beatAt(double phase) {
  double bump(double at, double width) {
    final d = (phase - at) / width;
    return math.exp(-d * d);
  }

  return (bump(0.12, 0.06) + 0.55 * bump(0.34, 0.07)).clamp(0.0, 1.0);
}

/// A cuff gauge taking a reading: pumped up past the upper number, let
/// down to it, sinking to the lower one with a tick at every heartbeat,
/// then let out.
class CuffReading {
  final int upper;
  final int lower;

  /// Beats a minute (a usual one if not measured).
  final int pulse;

  const CuffReading({
    required this.upper,
    required this.lower,
    int? pulse,
  }) : pulse = pulse ?? 70;

  // When each part ends, in ms.
  static const _pumped = 1200, _toUpper = 1900, _toLower = 4900, _out = 5500;
  static const duration = Duration(milliseconds: _out);

  /// The dial's end: 200, or more for one that wouldn't fit.
  int get dial => math.max(200, ((upper + 30) / 20).ceil() * 20);

  /// Where the needle is, and the stretch lit so far (from [lit] up to
  /// the upper number; null: none yet), at [t] of the whole (0 to 1).
  ({double needle, double? lit}) at(double t) {
    final ms = t.clamp(0.0, 1.0) * _out;
    final peak = upper + 30.0;
    if (ms < _pumped) {
      // Four squeezes.
      final p = ms / _pumped;
      const turns = 4 * 2 * math.pi;
      return (needle: peak * (p - math.sin(turns * p) / turns), lit: null);
    }
    if (ms < _toUpper) {
      final p = (ms - _pumped) / (_toUpper - _pumped);
      return (needle: peak + (upper - peak) * p, lit: null);
    }
    if (ms < _toLower) {
      final since = ms - _toUpper;
      final sunk = upper + (lower - upper) * since / (_toLower - _toUpper);
      final phase = since * pulse / 60000 % 1.0;
      return (needle: sunk + 5 * beatAt(phase), lit: sunk);
    }
    final p = (ms - _toLower) / (_out - _toLower);
    return (needle: lower * (1 - p), lit: lower.toDouble());
  }
}

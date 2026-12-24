import 'package:flutter_test/flutter_test.dart';
import 'package:the_app/core/heart_beat.dart';

/// The Heart page's visuals, by their numbers: a heart's beat, a cuff
/// gauge's reading.
void main() {
  test('a beat: strong, weaker, then rest; the next joins on', () {
    expect(beatAt(0.12), closeTo(1, 0.01));
    expect(beatAt(0.34), closeTo(0.55, 0.02));
    for (final p in [0.0, 0.7, 1.0]) {
      expect(beatAt(p), lessThan(0.03));
    }
  });

  test('the needle: up past the upper, down to the lower, then out', () {
    const r = CuffReading(upper: 128, lower: 78, pulse: 72);
    expect(r.at(0).needle, closeTo(0, 0.01));
    final all = [for (var i = 0; i <= 1000; i++) r.at(i / 1000)];
    final top = all.map((s) => s.needle).reduce((a, b) => a > b ? a : b);
    expect(top, closeTo(158, 1));
    // Pumping never lets it back.
    for (var i = 1; i < 215; i++) {
      expect(all[i].needle, greaterThanOrEqualTo(all[i - 1].needle));
    }
    final lit = [
      for (final s in all)
        if (s.lit != null) s.lit!
    ];
    expect(lit.first, closeTo(128, 0.5));
    expect(lit.last, 78);
    expect(all.last.needle, closeTo(0, 0.01));
    for (final s in all) {
      expect(s.needle, inInclusiveRange(0, r.dial));
    }
  });

  test('the dial fits the highest accepted', () {
    expect(const CuffReading(upper: 120, lower: 80).dial, 200);
    expect(const CuffReading(upper: 184, lower: 96).dial, 220);
    expect(const CuffReading(upper: 300, lower: 200).dial, 340);
  });
}

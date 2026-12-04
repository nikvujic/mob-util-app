import 'package:flutter_test/flutter_test.dart';
import 'package:the_app/widgets/pip_sprites.dart';

/// Bare trees in winter: the trunk narrows at most a pixel a side a row
/// from the ground to where it divides (the oak's went from four pixels wide to
/// one, then its branches).
void main() {
  /// The runs of wood in [row]: (first, last) columns.
  List<(int, int)> runs(String row) {
    final found = <(int, int)>[];
    int? from;
    for (var x = 0; x <= row.length; x++) {
      final wood = x < row.length && row[x] != '.';
      if (wood && from == null) from = x;
      if (!wood && from != null) {
        found.add((from, x - 1));
        from = null;
      }
    }
    return found;
  }

  for (final (name, art) in [
    ('oak', PipSprites.bareTree),
    ('birch', PipSprites.bareBirch),
    ('great tree', PipSprites.bareGreatTree),
  ]) {
    test('the bare $name narrows gradually till it divides', () {
      var (from, to) = runs(art.last).single;
      for (var y = art.length - 2; y >= 0; y--) {
        // What touches the trunk below.
        final here = runs(art[y])
            .where((r) => r.$1 <= to + 1 && r.$2 >= from - 1)
            .toList();
        // Divided (or ended): the limbs go their own ways.
        if (here.length != 1) break;
        final (a, b) = here.single;
        expect(b - a + 1, greaterThanOrEqualTo(to - from + 1 - 2),
            reason: 'row $y: ${b - a + 1} wide over one '
                '${to - from + 1} wide');
        (from, to) = (a, b);
      }
    });
  }
}

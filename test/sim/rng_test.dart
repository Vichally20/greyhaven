import 'package:flutter_test/flutter_test.dart';
import 'package:grayhaven/sim/core/rng.dart';

void main() {
  test('same sequence as JavaScript mulberry32 for seed 12345', () {
    final r = Rng(12345);
    const expected = [0.9797282677609473, 0.3067522644996643, 0.484205421525985, 0.817934412509203, 0.5094283693470061];
    for (final e in expected) {
      expect(r.next(), closeTo(e, 1e-15));
    }
  });

  test('same seed, same numbers; values stay in [0, 1)', () {
    final a = Rng(7), b = Rng(7);
    for (var i = 0; i < 1000; i++) {
      final v = a.next();
      expect(v, b.next());
      expect(v, greaterThanOrEqualTo(0));
      expect(v, lessThan(1));
    }
  });

  test('range and pick stay inside their bounds', () {
    final r = Rng(3);
    for (var i = 0; i < 200; i++) {
      final v = r.range(2, 5);
      expect(v, inInclusiveRange(2, 5));
      expect(['a', 'b', 'c'], contains(r.pick(['a', 'b', 'c'])));
    }
  });
}

import 'package:anki_gate/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ratings map to AnkiDroid eases 1-4', () {
    expect(Rating.values.map((r) => r.ease), [1, 2, 3, 4]);
    expect(Rating.fromEase(3), Rating.good);
    expect(Rating.fromEase(99), Rating.easy);
  });
}

import 'package:anki_gate/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('count rule names match the Kotlin enum', () {
    expect(CountRule.values.map((r) => r.nativeName), ['EASY', 'GOOD_OR_EASY', 'ANY']);
  });
}

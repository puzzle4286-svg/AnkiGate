import 'package:anki_gate/linux/updater.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('versions compare by number, not text', () {
    expect(Updater.isNewer('0.10.0', '0.9.9'), isTrue);
    expect(Updater.isNewer('0.6.1', '0.6.0'), isTrue);
    expect(Updater.isNewer('1.0', '0.99.99'), isTrue);
    expect(Updater.isNewer('0.6.0', '0.6.0'), isFalse);
    expect(Updater.isNewer('0.5.9', '0.6.0'), isFalse);
  });

  Map<String, Object> release(String tag, List<String> assets) => {
    'tag_name': tag,
    'assets': [
      for (final a in assets) {'name': a},
    ],
  };

  test('only a newer release with the Linux build is offered', () {
    const linux = Updater.asset;
    expect(Updater.latestIfNewer(release('v0.7.0', ['x.apk', linux]), '0.6.0'), '0.7.0');
    // An Android-only release (the Linux build not attached yet).
    expect(Updater.latestIfNewer(release('v0.7.0', ['x.apk']), '0.6.0'), isNull);
    expect(Updater.latestIfNewer(release('v0.6.0', [linux]), '0.6.0'), isNull);
    expect(Updater.latestIfNewer(const {'message': 'Not Found'}, '0.6.0'), isNull);
  });
}

import 'package:anki_gate/linux/release_check.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('versions compare by number, not text', () {
    expect(ReleaseCheck.isNewer('0.10.0', '0.9.9'), isTrue);
    expect(ReleaseCheck.isNewer('0.6.1', '0.6.0'), isTrue);
    expect(ReleaseCheck.isNewer('1.0', '0.99.99'), isTrue);
    expect(ReleaseCheck.isNewer('0.6.0', '0.6.0'), isFalse);
    expect(ReleaseCheck.isNewer('0.5.9', '0.6.0'), isFalse);
  });

  Map<String, Object> release(String tag, List<String> assets) => {
    'tag_name': tag,
    'assets': [
      for (final a in assets) {'name': a},
    ],
  };

  test('only a newer release with the Linux build is offered', () {
    const linux = ReleaseCheck.asset;
    expect(ReleaseCheck.latestIfNewer(release('v0.7.0', ['x.apk', linux]), '0.6.0'), '0.7.0');
    // An Android-only release (the Linux build not attached yet).
    expect(ReleaseCheck.latestIfNewer(release('v0.7.0', ['x.apk']), '0.6.0'), isNull);
    expect(ReleaseCheck.latestIfNewer(release('v0.6.0', [linux]), '0.6.0'), isNull);
    expect(ReleaseCheck.latestIfNewer(const {'message': 'Not Found'}, '0.6.0'), isNull);
  });
}

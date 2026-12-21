import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/broadcast_repository.dart';

void main() {
  test('canonicalises allowed links and rejects other content', () {
    const canonical = 'https://www.youtube.com/watch?v=abcdefghijk';
    expect(canonicalBroadcastUrl(canonical), canonical);
    expect(canonicalBroadcastUrl('https://youtu.be/abcdefghijk'), canonical);
    expect(
      canonicalBroadcastUrl('https://www.youtube.com/live/abcdefghijk'),
      canonical,
    );
    for (final bad in [
      'javascript:alert(1)',
      'https://youtube.com.evil.test/watch?v=abcdefghijk',
      'https://www.youtube.com/watch?v=abcdefghijk&token=x',
      'http://www.youtube.com/watch?v=abcdefghijk',
      'https://youtu.be/short',
    ]) {
      expect(canonicalBroadcastUrl(bad), isNull);
    }
  });
}

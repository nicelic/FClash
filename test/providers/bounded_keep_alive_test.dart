import 'package:fl_clash/providers/bounded_keep_alive.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('evicts the least recently retained entry past maxEntries', () {
    final closed = <String>[];
    final cache = BoundedKeepAliveCache<String>(2);

    void c1() => closed.add('a');
    void c2() => closed.add('b');
    void c3() => closed.add('c');

    cache.retain('a', c1);
    cache.retain('b', c2);
    cache.retain('a', c1);
    cache.retain('c', c3);

    expect(closed, ['b']);

    cache.release('a', c1);
    cache.release('c', c3);
    expect(closed, ['b']);
  });
}

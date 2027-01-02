import 'dart:collection' show UnmodifiableListView;
import 'dart:math' as math;

class _RingBuffer<T> {
  _RingBuffer(this.capacity, [Iterable<T>? initial])
    : _slots = List<T?>.filled(capacity, null) {
    if (initial != null) {
      for (final item in initial) {
        add(item);
      }
    }
  }

  final int capacity;
  final List<T?> _slots;
  int _head = 0;
  int _length = 0;

  int get length => _length;

  void add(T item) {
    if (_length < capacity) {
      _slots[(_head + _length) % capacity] = item;
      _length++;
      return;
    }
    _slots[_head] = item;
    _head = (_head + 1) % capacity;
  }

  void clear() {
    _slots.fillRange(0, capacity, null);
    _head = 0;
    _length = 0;
  }

  T operator [](int index) {
    if (index < 0 || index >= _length) {
      throw RangeError.index(index, this, 'index', null, _length);
    }
    return _slots[(_head + index) % capacity] as T;
  }

  List<T> toUnmodifiableList() {
    if (_length == 0) {
      return const [];
    }
    return UnmodifiableListView<T>(
      List<T>.generate(
        _length,
        (i) => _slots[(_head + i) % capacity] as T,
        growable: false,
      ),
    );
  }

  _RingBuffer<T> copy() {
    final next = _RingBuffer<T>(capacity);
    for (var i = 0; i < _length; i++) {
      next.add(this[i]);
    }
    return next;
  }
}

class FixedList<T> {
  final int maxLength;
  final _RingBuffer<T> _buffer;

  final int _revision;
  List<T>? _snapshot;

  FixedList(this.maxLength, {List<T>? list})
    : assert(maxLength > 0, 'FixedList without a cap grows without bound'),
      _buffer = _RingBuffer<T>(maxLength, list),
      _revision = 0;

  FixedList._(this.maxLength, this._buffer, this._revision);

  int get revision => _revision;

  int get bufferId => identityHashCode(_buffer);

  void add(T item) {
    _buffer.add(item);
    _snapshot = null;
  }

  void clear() {
    _buffer.clear();
    _snapshot = null;
  }

  FixedList<T> append(T item) {
    add(item);
    return FixedList._(maxLength, _buffer, _revision + 1);
  }

  FixedList<T> appendAll(Iterable<T> items) {
    var added = false;
    for (final item in items) {
      _buffer.add(item);
      added = true;
    }
    if (!added) {
      return this;
    }
    _snapshot = null;
    return FixedList._(maxLength, _buffer, _revision + 1);
  }

  List<T> get list => _snapshot ??= _buffer.toUnmodifiableList();

  int get length => _buffer.length;

  bool get isEmpty => _buffer.length == 0;

  bool get isNotEmpty => _buffer.length != 0;

  T lastOr(T fallback) =>
      _buffer.length == 0 ? fallback : _buffer[_buffer.length - 1];

  T operator [](int index) => _buffer[index];

  FixedList<T> copyWith() {
    return FixedList._(maxLength, _buffer.copy(), 0);
  }

  FixedList<T> retainLast(int count) {
    if (_buffer.length <= count) {
      return this;
    }
    final keep = math.max(0, count);
    final start = _buffer.length - keep;
    final next = _RingBuffer<T>(maxLength);
    for (var i = start; i < _buffer.length; i++) {
      next.add(_buffer[i]);
    }
    return FixedList._(maxLength, next, _revision + 1);
  }

  @override
  bool operator ==(Object other) =>
      other is FixedList<T> &&
      identical(other._buffer, _buffer) &&
      other._revision == _revision;

  @override
  int get hashCode => Object.hash(identityHashCode(_buffer), _revision);
}

/// Restores the head that [latest] trimmed off [current] so a paused view
/// stays anchored; the result is capped at [limit] from the tail.
List<T> retainTrimmedHead<T>(List<T> current, List<T> latest, int limit) {
  if (current.isEmpty || latest.isEmpty) {
    return latest;
  }
  final index = current.indexWhere((item) => identical(item, latest.first));
  if (index == 0) {
    return latest;
  }
  final headLength = index > 0 ? index : current.length;
  final totalLength = math.min(headLength + latest.length, limit);
  return List.unmodifiable(
    List<T>.generate(
      totalLength,
      (i) => i < headLength ? current[i] : latest[i - headLength],
      growable: false,
    ),
  );
}

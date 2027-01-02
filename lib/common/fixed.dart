import 'dart:collection' show ListBase;
import 'dart:math' as math;

const _chunkSize = 64;
const _chunkMask = _chunkSize - 1;
const _chunkShift = 6;

final class _ChunkedListView<T> extends ListBase<T> {
  _ChunkedListView(this._chunks, this._headOffset, this._length);

  final List<List<T?>> _chunks;
  final int _headOffset;
  final int _length;

  @override
  int get length => _length;

  @override
  set length(int newLength) {
    throw UnsupportedError('Cannot change the length of an unmodifiable list');
  }

  @override
  T operator [](int index) {
    if (index < 0 || index >= _length) {
      throw RangeError.index(index, this, 'index', null, _length);
    }
    final pos = _headOffset + index;
    return _chunks[pos >> _chunkShift][pos & _chunkMask] as T;
  }

  @override
  void operator []=(int index, T value) {
    throw UnsupportedError('Cannot modify an unmodifiable list');
  }
}

class _RingBuffer<T> {
  _RingBuffer(this.capacity, [Iterable<T>? initial]) {
    if (initial != null) {
      for (final item in initial) {
        add(item);
      }
    }
  }

  final int capacity;
  final List<List<T?>> _chunks = [];
  int _headOffset = 0;
  int _length = 0;
  bool _tailShared = false;

  int get length => _length;

  void add(T item) {
    if (_length == capacity) {
      _headOffset++;
      _length--;
      if (_headOffset == _chunkSize) {
        _chunks.removeAt(0);
        _headOffset = 0;
      }
    }
    final writePos = _headOffset + _length;
    final chunkIdx = writePos >> _chunkShift;
    final slot = writePos & _chunkMask;
    if (chunkIdx >= _chunks.length) {
      _chunks.add(List<T?>.filled(_chunkSize, null));
      _tailShared = false;
    } else if (_tailShared) {
      _chunks[chunkIdx] = List<T?>.of(_chunks[chunkIdx], growable: false);
      _tailShared = false;
    }
    _chunks[chunkIdx][slot] = item;
    _length++;
  }

  void clear() {
    _chunks.clear();
    _headOffset = 0;
    _length = 0;
    _tailShared = false;
  }

  T operator [](int index) {
    if (index < 0 || index >= _length) {
      throw RangeError.index(index, this, 'index', null, _length);
    }
    final pos = _headOffset + index;
    return _chunks[pos >> _chunkShift][pos & _chunkMask] as T;
  }

  List<T> toUnmodifiableList() {
    if (_length == 0) {
      return const [];
    }
    _tailShared = true;
    return _ChunkedListView<T>(
      List<List<T?>>.of(_chunks, growable: false),
      _headOffset,
      _length,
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
